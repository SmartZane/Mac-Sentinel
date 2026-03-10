import AppKit
import Combine
import Foundation

@MainActor
final class AppCoordinator: ObservableObject {
    @Published private(set) var securityState: AppSecurityState = .disarmed
    @Published private(set) var isLocked = false
    @Published private(set) var permissionState: CameraPermissionState = .notDetermined
    @Published private(set) var microphonePermissionState: CameraPermissionState = .notDetermined
    @Published private(set) var lastEvent: RuntimeEvent = .idle
    @Published private(set) var recordingFolderPath: String = ""
    @Published private(set) var isPreviewOpen = false
    @Published private(set) var launchAtLoginStatus: LaunchAtLoginStatus = .notRegistered

    private let logManager: LogManaging
    private let powerEventManager: PowerEventManaging
    private let launchAtLoginManager: LaunchAtLoginManaging
    private let permissionManager: PermissionManaging
    private let armingController: ArmingControlling
    private let captureController: CaptureControlling
    private let motionDetector: MotionDetecting
    private let recordingManager: RecordingManaging
    private let recordingFolderManager: RecordingFolderManaging
    private let clock: Clock

    private var started = false
    private var ticker: Timer?
    private var previewWindowController: CameraPreviewWindowController?

    init(environment: AppEnvironment) {
        self.logManager = environment.logManager
        self.powerEventManager = environment.powerEventManager
        self.launchAtLoginManager = environment.launchAtLoginManager
        self.permissionManager = environment.permissionManager
        self.armingController = environment.armingController
        self.captureController = environment.captureController
        self.motionDetector = environment.motionDetector
        self.recordingManager = environment.recordingManager
        self.recordingFolderManager = environment.recordingFolderManager
        self.clock = environment.clock

        captureController.delegate = self
        armingController.onLockStateChanged = { [weak self] locked in
            self?.handleLockStateChanged(locked)
        }
        powerEventManager.observeWillSleep { [weak self] in
            self?.handleSystemWillSleep()
        }
        powerEventManager.observeDidWake { [weak self] in
            self?.handleSystemDidWake()
        }
        recordingFolderPath = recordingManager.currentRootDirectory.path
    }

    convenience init() {
        self.init(environment: .live())
    }

    var lastEventText: String {
        lastEvent.displayText
    }

    var statusText: String {
        securityState.displayName
    }

    var menuBarIconName: String {
        securityState.menuBarSymbolName
    }

    var launchesAtLoginEnabled: Bool {
        launchAtLoginStatus.isToggleOn
    }

    var launchAtLoginStatusText: String {
        launchAtLoginStatus.displayText
    }

    var recordingFolderStatusText: String {
        if recordingFolderPath == RecordingManager.defaultRootDirectory().path {
            return "默认目录"
        }
        return "自定义目录"
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        captureController.setFrameAnalysisEnabled(false)
        restoreRecordingFolderIfNeeded()
        refreshPermissionState()
        refreshLaunchAtLoginState()
        Task {
            await requestMediaPermissionsIfNeeded()
        }
        armingController.start()
        logManager.info("应用已启动")
    }

    func quitApp() {
        stopAllActivity(reason: .appTermination, clearLockState: true, closePreview: true)
        NSApp.terminate(nil)
    }

    func openRecordingsFolder() {
        var scopedURL: URL?
        let root: URL

        do {
            if let resolved = try recordingFolderManager.restoreSavedFolder() {
                root = resolved.url
                guard root.startAccessingSecurityScopedResource() else {
                    throw NSError(
                        domain: "AppCoordinator",
                        code: 3001,
                        userInfo: [NSLocalizedDescriptionKey: "Cannot access selected recording directory."]
                    )
                }
                scopedURL = root
            } else {
                root = recordingManager.currentRootDirectory
            }

            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            recordingFolderPath = root.path
            NSWorkspace.shared.open(root)
        } catch {
            setEvent(.recordingFolderUpdateFailed)
            logManager.error("Failed to create recording directory: \(error.localizedDescription)")
        }

        scopedURL?.stopAccessingSecurityScopedResource()
    }

    func chooseRecordingFolder() {
        let panel = NSOpenPanel()
        panel.message = "请选择录像保存目录。"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = recordingManager.currentRootDirectory

        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }

        do {
            let bookmarkData = try recordingFolderManager.saveFolder(selectedURL)
            recordingManager.updateRootDirectory(selectedURL, securityScopedBookmarkData: bookmarkData)
            recordingFolderPath = selectedURL.path
            setEvent(.recordingFolderUpdated)
            logManager.info("Recording folder updated: \(selectedURL.path)")
        } catch {
            setEvent(.recordingFolderUpdateFailed)
            logManager.error("Failed to save recording folder bookmark: \(error.localizedDescription)")
        }
    }

    func requestCameraPermissionFromMenu() {
        Task {
            _ = await permissionManager.requestCameraPermission()
            _ = await permissionManager.requestMicrophonePermission()
            refreshPermissionState()
        }
    }

    func openCameraPrivacySettings() {
        let deepLink = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
        if let deepLink, NSWorkspace.shared.open(deepLink) {
            return
        }
        if let settingsAppURL = URL(string: "x-apple.systempreferences:") {
            _ = NSWorkspace.shared.open(settingsAppURL)
        }
    }

    func openMicrophonePrivacySettings() {
        let deepLink = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        if let deepLink, NSWorkspace.shared.open(deepLink) {
            return
        }
        if let settingsAppURL = URL(string: "x-apple.systempreferences:") {
            _ = NSWorkspace.shared.open(settingsAppURL)
        }
    }

    func togglePreviewWindow() {
        if previewWindowController == nil {
            openPreviewWindow()
        } else {
            closePreviewWindow()
        }
    }

    func setLaunchesAtLoginEnabled(_ enabled: Bool) {
        do {
            try launchAtLoginManager.setEnabled(enabled)
            refreshLaunchAtLoginState()
            setEvent(.launchAtLoginUpdated(launchAtLoginStatus))
            logManager.info("Launch at login updated: \(launchAtLoginStatusText)")
        } catch {
            refreshLaunchAtLoginState()
            setEvent(.launchAtLoginUpdateFailed)
            logManager.error("Failed to update launch at login: \(error.localizedDescription)")
        }
    }

    private func restoreRecordingFolderIfNeeded() {
        do {
            if let resolved = try recordingFolderManager.restoreSavedFolder() {
                recordingManager.updateRootDirectory(resolved.url, securityScopedBookmarkData: resolved.bookmarkData)
                recordingFolderPath = resolved.url.path
                return
            }
        } catch {
            recordingFolderManager.clearSavedFolder()
            logManager.error("Failed to load recording folder bookmark: \(error.localizedDescription)")
        }

        recordingFolderPath = recordingManager.currentRootDirectory.path
    }

    private func refreshPermissionState() {
        permissionState = permissionManager.cameraPermissionState()
        microphonePermissionState = permissionManager.microphonePermissionState()
    }

    private func refreshLaunchAtLoginState() {
        launchAtLoginStatus = launchAtLoginManager.status()
    }

    private func openPreviewWindow() {
        refreshPermissionState()
        guard permissionState == .authorized else {
            setEvent(.cameraPermissionRequired)
            return
        }

        let controller = CameraPreviewWindowController(previewLayer: captureController.previewLayer)
        controller.onClose = { [weak self] in
            Task { @MainActor in
                self?.previewWindowController = nil
                self?.isPreviewOpen = false
                self?.stopMonitoringIfIdle()
            }
        }

        previewWindowController = controller
        isPreviewOpen = true
        captureController.startMonitoring()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        setEvent(.previewOpened)
    }

    private func closePreviewWindow() {
        previewWindowController?.close()
        previewWindowController = nil
        isPreviewOpen = false
        stopMonitoringIfIdle()
        setEvent(.previewClosed)
    }

    private func stopAllActivity(reason: StopReason, clearLockState: Bool, closePreview: Bool) {
        if closePreview {
            previewWindowController?.close()
            previewWindowController = nil
            isPreviewOpen = false
        }
        captureController.setFrameAnalysisEnabled(false)
        _ = recordingManager.forceStop(reason: reason)
        captureController.stopMonitoring(stopRecording: true)
        recordingManager.markRecordingFinished()
        stopTicker()
        armingController.stop()
        motionDetector.reset()
        securityState = .disarmed
        if clearLockState {
            isLocked = false
        }
    }

    private func handleSystemWillSleep() {
        stopAllActivity(reason: .appTermination, clearLockState: true, closePreview: true)
        setEvent(.systemSleeping)
        logManager.info("System will sleep. Monitoring stopped")
    }

    private func handleSystemDidWake() {
        refreshPermissionState()
        armingController.start()
        setEvent(.systemWoke)
        logManager.info("System did wake. Monitoring remains stopped until state refresh completes")
    }

    private func requestMediaPermissionsIfNeeded() async {
        if permissionManager.cameraPermissionState() == .notDetermined {
            let granted = await permissionManager.requestCameraPermission()
            refreshPermissionState()
            logManager.info("Camera permission granted: \(granted)")
        }
        if permissionManager.microphonePermissionState() == .notDetermined {
            let granted = await permissionManager.requestMicrophonePermission()
            refreshPermissionState()
            logManager.info("Microphone permission granted: \(granted)")
        }
    }

    private func handleLockStateChanged(_ locked: Bool) {
        isLocked = locked
        if locked {
            arm()
        } else {
            disarm()
        }
    }

    private func arm() {
        refreshPermissionState()
        guard permissionState == .authorized else {
            securityState = .disarmed
            setEvent(.cameraPermissionRequired)
            logManager.error("Cannot arm. Camera permission is not authorized")
            return
        }

        securityState = .armedIdle
        setEvent(.armed)
        motionDetector.reset()
        captureController.setFrameAnalysisEnabled(true)
        captureController.startMonitoring()
        startTicker()
        logManager.info("Entered armed mode")
    }

    private func disarm() {
        captureController.setFrameAnalysisEnabled(false)
        if case .stop = recordingManager.forceStop(reason: .unlock) {
            if captureController.isRecordingActive() {
                captureController.stopRecording()
            } else {
                recordingManager.markRecordingFinished()
            }
        }
        stopMonitoringIfIdle()
        stopTicker()
        motionDetector.reset()
        securityState = .disarmed
        setEvent(.disarmed)
        logManager.info("Entered disarmed mode")
    }

    private func startTicker() {
        stopTicker()
        ticker = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTick()
            }
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func onTick() {
        let now = clock.now()
        let action = recordingManager.handleNoMotionTick(at: now)
        handleRecordingAction(action)
    }

    private func stopMonitoringIfIdle() {
        let shouldKeepMonitoring = isLocked || isPreviewOpen || recordingManager.isRecording
        if !shouldKeepMonitoring {
            captureController.stopMonitoring(stopRecording: false)
        }
    }

    private func handleRecordingAction(_ action: RecordingAction) {
        switch action {
        case .none:
            break
        case .start:
            do {
                let now = clock.now()
                let outputURL = try recordingManager.prepareRecordingURL(at: now)
                captureController.startRecording(to: outputURL)
                securityState = .armedIdle
                setEvent(.recordingRequested)
                logManager.info("Recording requested: \(outputURL.path)")
            } catch {
                _ = recordingManager.forceStop(reason: .error)
                recordingManager.markRecordingFinished()
                securityState = isLocked ? .armedIdle : .disarmed
                setEvent(.recordingStartFailed)
                logManager.error("Failed to prepare recording file: \(error.localizedDescription)")
            }
        case .stop(let reason):
            if captureController.isRecordingActive() {
                captureController.stopRecording()
            } else {
                recordingManager.markRecordingFinished()
            }
            securityState = isLocked ? .armedIdle : .disarmed
            setEvent(.recordingStopped(reason))
            logManager.info("Stop recording. Reason: \(reason.rawValue)")
            stopMonitoringIfIdle()
        }
    }

    private func setEvent(_ event: RuntimeEvent) {
        lastEvent = event
    }
}

extension AppCoordinator: CaptureControllerDelegate {
    func captureController(_ controller: CaptureController, didOutput frame: VideoFrame) {
        guard isLocked else { return }
        let decision = motionDetector.consume(frame)

        if decision.isMotion {
            setEvent(.motionDetected)
            let action = recordingManager.handleMotionDetected(at: frame.timestamp)
            handleRecordingAction(action)
        }
    }

    func captureController(_ controller: CaptureController, didStartRecordingTo url: URL) {
        securityState = .recording
        setEvent(.recordingInProgress(url.lastPathComponent))
    }

    func captureController(_ controller: CaptureController, didFinishRecordingTo url: URL, error: Error?) {
        if let error {
            logManager.error("Recording finished with error: \(error.localizedDescription)")
            setEvent(.recordingError)
        } else {
            logManager.info("Recording saved: \(url.path)")
            setEvent(.recordingSaved(url.lastPathComponent))
        }
        recordingManager.markRecordingFinished()
        securityState = isLocked ? .armedIdle : .disarmed
        stopMonitoringIfIdle()
    }

    func captureController(_ controller: CaptureController, didFailWith error: Error) {
        logManager.error("Capture error: \(error.localizedDescription)")
        setEvent(.captureFailed)
        recordingManager.markRecordingFinished()
        securityState = isLocked ? .armedIdle : .disarmed
        stopMonitoringIfIdle()
    }
}
