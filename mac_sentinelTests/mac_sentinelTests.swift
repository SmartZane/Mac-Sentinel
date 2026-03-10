import Foundation
import AVFoundation
import Testing
@testable import mac_sentinel

struct mac_sentinelTests {

    @Test
    func motionDetectorTriggersAfterConsecutiveHits() {
        let detector = MotionDetector()
        let frameA = makeFrame(width: 16, height: 12, fill: 10)
        let frameB = makeFrameWithMovingBlock(width: 16, height: 12, background: 10, blockValue: 80, blockRect: (x: 2, y: 2, w: 8, h: 6))

        let first = detector.consume(frameA)
        #expect(first.isMotion == false)

        let second = detector.consume(frameB)
        #expect(second.isMotion == false)

        let third = detector.consume(frameA)
        #expect(third.isMotion == false)

        let fourth = detector.consume(frameB)
        #expect(fourth.isMotion == true)
    }

    @Test
    func motionDetectorIgnoresGlobalLightingShift() {
        let detector = MotionDetector()
        let dark = makeFrame(width: 16, height: 12, fill: 20)
        let bright = makeFrame(width: 16, height: 12, fill: 80)

        _ = detector.consume(dark)
        let second = detector.consume(bright)
        #expect(second.isMotion == false)

        let third = detector.consume(dark)
        #expect(third.isMotion == false)
    }

    @Test
    func recordingManagerRespectsMinimumDurationAndStopsAfterNoMotion() {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let policy = RecordingPolicy(minimumDuration: 15, extensionDuration: 5, noMotionStopDuration: 8)
        let manager = RecordingManager(policy: policy, rootDirectory: tempRoot)

        let t0 = Date(timeIntervalSince1970: 1000)
        let start = manager.handleMotionDetected(at: t0)
        assertStart(start)

        let early = manager.handleNoMotionTick(at: t0.addingTimeInterval(10))
        assertNone(early)

        let stop = manager.handleNoMotionTick(at: t0.addingTimeInterval(16))
        assertStop(stop)
    }

    @Test
    func recordingManagerExtendsWhenMotionContinues() {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let policy = RecordingPolicy(minimumDuration: 15, extensionDuration: 5, noMotionStopDuration: 8)
        let manager = RecordingManager(policy: policy, rootDirectory: tempRoot)

        let t0 = Date(timeIntervalSince1970: 2000)
        assertStart(manager.handleMotionDetected(at: t0))
        assertNone(manager.handleMotionDetected(at: t0.addingTimeInterval(14)))

        let beforeExtension = manager.handleNoMotionTick(at: t0.addingTimeInterval(20))
        assertNone(beforeExtension)

        let afterExtension = manager.handleNoMotionTick(at: t0.addingTimeInterval(23))
        assertStop(afterExtension)
    }

    @Test
    func recordingManagerDoesNotRestartBeforeFinishAfterStopRequested() {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let policy = RecordingPolicy(minimumDuration: 0, extensionDuration: 0, noMotionStopDuration: 0)
        let manager = RecordingManager(policy: policy, rootDirectory: tempRoot)

        let t0 = Date(timeIntervalSince1970: 5000)
        assertStart(manager.handleMotionDetected(at: t0))
        assertStop(manager.handleNoMotionTick(at: t0.addingTimeInterval(1)))

        let motionDuringPendingStop = manager.handleMotionDetected(at: t0.addingTimeInterval(2))
        assertNone(motionDuringPendingStop)

        manager.markRecordingFinished()
        let motionAfterFinish = manager.handleMotionDetected(at: t0.addingTimeInterval(3))
        assertStart(motionAfterFinish)
    }

    @Test
    func recordingManagerGeneratesUniqueFileNamesWithinSameTimestamp() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let manager = RecordingManager(rootDirectory: tempRoot)
        let fixedDate = Date(timeIntervalSince1970: 3000)

        let first = try manager.prepareRecordingURL(at: fixedDate)
        manager.markRecordingFinished()
        let second = try manager.prepareRecordingURL(at: fixedDate)

        #expect(first.lastPathComponent != second.lastPathComponent)
        #expect(first.deletingLastPathComponent() == second.deletingLastPathComponent())
    }

    @Test
    func recordingFolderManagerReturnsNilWithoutSavedBookmark() throws {
        let store = InMemoryRecordingFolderStore()
        let manager = RecordingFolderManager(folderStore: store)

        let result = try manager.restoreSavedFolder()
        #expect(result == nil)
    }

    @Test
    func recordingFolderManagerCanSaveAndRestoreFolder() throws {
        let store = InMemoryRecordingFolderStore()
        let manager = RecordingFolderManager(folderStore: store)
        let tempFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mac_sentinel_tests_\(UUID().uuidString)", isDirectory: true)

        _ = try manager.saveFolder(tempFolder)
        let restored = try manager.restoreSavedFolder()

        #expect(restored != nil)
        #expect(restored?.url.path == tempFolder.path)
    }

    @Test
    @MainActor
    func coordinatorDisarmMarksRecordingFinishedIfCaptureIsNotActiveYet() {
        let arming = TestArmingController()
        let capture = TestCaptureController()
        let recording = TestRecordingManager()
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: TestPowerEventManager(),
            launchAtLoginManager: TestLaunchAtLoginManager(),
            permissionManager: TestPermissionManager(),
            armingController: arming,
            captureController: capture,
            motionDetector: TestMotionDetector(),
            recordingManager: recording,
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()
        arming.emitLockState(true)
        capture.emitFrame()

        #expect(recording.isRecording == true)
        #expect(capture.startRecordingCallCount == 1)

        arming.emitLockState(false)

        #expect(recording.isRecording == false)
        #expect(recording.markRecordingFinishedCallCount == 1)
        #expect(capture.stopRecordingCallCount == 0)
    }

    @Test
    @MainActor
    func coordinatorDisarmStopsCaptureIfRecorderIsAlreadyActive() {
        let arming = TestArmingController()
        let capture = TestCaptureController()
        let recording = TestRecordingManager()
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: TestPowerEventManager(),
            launchAtLoginManager: TestLaunchAtLoginManager(),
            permissionManager: TestPermissionManager(),
            armingController: arming,
            captureController: capture,
            motionDetector: TestMotionDetector(),
            recordingManager: recording,
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()
        arming.emitLockState(true)
        capture.emitFrame()
        capture.recordingActive = true

        arming.emitLockState(false)

        #expect(capture.stopRecordingCallCount == 1)
        #expect(recording.markRecordingFinishedCallCount == 0)
        #expect(recording.isRecording == true)
    }

    @Test
    @MainActor
    func coordinatorResetsRecordingStateWhenPrepareRecordingURLFails() {
        let arming = TestArmingController()
        let capture = TestCaptureController()
        let recording = FailingPrepareRecordingManager()
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: TestPowerEventManager(),
            launchAtLoginManager: TestLaunchAtLoginManager(),
            permissionManager: TestPermissionManager(),
            armingController: arming,
            captureController: capture,
            motionDetector: TestMotionDetector(),
            recordingManager: recording,
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()
        arming.emitLockState(true)
        capture.emitFrame()

        #expect(capture.startRecordingCallCount == 0)
        #expect(recording.forceStopCallCount == 1)
        #expect(recording.markRecordingFinishedCallCount == 1)
        #expect(recording.isRecording == false)
    }

    @Test
    @MainActor
    func coordinatorStopsAllActivityWhenSystemWillSleep() {
        let power = TestPowerEventManager()
        let arming = TestArmingController()
        let capture = TestCaptureController()
        let recording = TestRecordingManager()
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: power,
            launchAtLoginManager: TestLaunchAtLoginManager(),
            permissionManager: TestPermissionManager(),
            armingController: arming,
            captureController: capture,
            motionDetector: TestMotionDetector(),
            recordingManager: recording,
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()
        arming.emitLockState(true)
        capture.emitFrame()
        capture.recordingActive = true

        power.emitWillSleep()

        #expect(coordinator.statusText == "未布防")
        #expect(coordinator.lastEventText == "系统休眠，监控已停止")
        #expect(capture.stopMonitoringCallCount == 1)
        #expect(capture.lastStopMonitoringRequestedRecording == true)
        #expect(recording.markRecordingFinishedCallCount == 1)
    }

    @Test
    @MainActor
    func coordinatorRestartsLockPollingWhenSystemDidWake() {
        let power = TestPowerEventManager()
        let arming = TestArmingController()
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: power,
            launchAtLoginManager: TestLaunchAtLoginManager(),
            permissionManager: TestPermissionManager(),
            armingController: arming,
            captureController: TestCaptureController(),
            motionDetector: TestMotionDetector(),
            recordingManager: TestRecordingManager(),
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()
        #expect(arming.startCallCount == 1)

        power.emitDidWake()

        #expect(arming.startCallCount == 2)
        #expect(coordinator.lastEventText == "系统已唤醒")
    }

    @Test
    @MainActor
    func coordinatorUpdatesLaunchAtLoginStateWhenToggleSucceeds() {
        let launchAtLogin = TestLaunchAtLoginManager()
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: TestPowerEventManager(),
            launchAtLoginManager: launchAtLogin,
            permissionManager: TestPermissionManager(),
            armingController: TestArmingController(),
            captureController: TestCaptureController(),
            motionDetector: TestMotionDetector(),
            recordingManager: TestRecordingManager(),
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()
        #expect(coordinator.launchesAtLoginEnabled == false)
        #expect(coordinator.launchAtLoginStatusText == "未开启")

        coordinator.setLaunchesAtLoginEnabled(true)

        #expect(launchAtLogin.status() == .enabled)
        #expect(coordinator.launchesAtLoginEnabled == true)
        #expect(coordinator.lastEventText == "已开启开机启动")
    }

    @Test
    @MainActor
    func coordinatorKeepsPreviousLaunchAtLoginStateWhenToggleFails() {
        let launchAtLogin = TestLaunchAtLoginManager(isEnabled: true, shouldThrow: true)
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: TestPowerEventManager(),
            launchAtLoginManager: launchAtLogin,
            permissionManager: TestPermissionManager(),
            armingController: TestArmingController(),
            captureController: TestCaptureController(),
            motionDetector: TestMotionDetector(),
            recordingManager: TestRecordingManager(),
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()
        #expect(coordinator.launchesAtLoginEnabled == true)

        coordinator.setLaunchesAtLoginEnabled(false)

        #expect(coordinator.launchesAtLoginEnabled == true)
        #expect(coordinator.lastEventText == "开机启动设置失败")
    }

    @Test
    @MainActor
    func coordinatorPreservesPendingApprovalLaunchAtLoginState() {
        let launchAtLogin = TestLaunchAtLoginManager(initialStatus: .requiresApproval)
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: TestPowerEventManager(),
            launchAtLoginManager: launchAtLogin,
            permissionManager: TestPermissionManager(),
            armingController: TestArmingController(),
            captureController: TestCaptureController(),
            motionDetector: TestMotionDetector(),
            recordingManager: TestRecordingManager(),
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()

        #expect(coordinator.launchesAtLoginEnabled == true)
        #expect(coordinator.launchAtLoginStatusText == "等待系统批准")
        #expect(coordinator.lastEventText == "空闲")
    }

    @Test
    @MainActor
    func coordinatorShowsUnavailableLaunchAtLoginState() {
        let launchAtLogin = TestLaunchAtLoginManager(initialStatus: .unavailable)
        let environment = AppEnvironment(
            logManager: TestLogManager(),
            powerEventManager: TestPowerEventManager(),
            launchAtLoginManager: launchAtLogin,
            permissionManager: TestPermissionManager(),
            armingController: TestArmingController(),
            captureController: TestCaptureController(),
            motionDetector: TestMotionDetector(),
            recordingManager: TestRecordingManager(),
            recordingFolderManager: TestRecordingFolderManager(),
            clock: TestClock(nowDate: Date(timeIntervalSince1970: 1000))
        )
        let coordinator = AppCoordinator(environment: environment)

        coordinator.startIfNeeded()

        #expect(coordinator.launchesAtLoginEnabled == false)
        #expect(coordinator.launchAtLoginStatusText == "当前不可用")
        #expect(coordinator.lastEventText == "空闲")
    }

    private func makeFrame(width: Int, height: Int, fill value: UInt8) -> VideoFrame {
        VideoFrame(timestamp: Date(), width: width, height: height, luma: Array(repeating: value, count: width * height))
    }

    private func makeFrameWithMovingBlock(
        width: Int,
        height: Int,
        background: UInt8,
        blockValue: UInt8,
        blockRect: (x: Int, y: Int, w: Int, h: Int)
    ) -> VideoFrame {
        var pixels = Array(repeating: background, count: width * height)
        for y in blockRect.y..<(blockRect.y + blockRect.h) {
            for x in blockRect.x..<(blockRect.x + blockRect.w) {
                let index = y * width + x
                pixels[index] = blockValue
            }
        }
        return VideoFrame(timestamp: Date(), width: width, height: height, luma: pixels)
    }

    private func assertStart(_ action: RecordingAction) {
        switch action {
        case .start:
            #expect(Bool(true))
        default:
            Issue.record("Expected .start")
        }
    }

    private func assertStop(_ action: RecordingAction) {
        switch action {
        case .stop:
            #expect(Bool(true))
        default:
            Issue.record("Expected .stop")
        }
    }

    private func assertNone(_ action: RecordingAction) {
        switch action {
        case .none:
            #expect(Bool(true))
        default:
            Issue.record("Expected .none")
        }
    }
}

private final class InMemoryRecordingFolderStore: RecordingFolderStoring {
    private var bookmarkData: Data?

    func loadBookmarkData() -> Data? {
        bookmarkData
    }

    func saveBookmarkData(_ data: Data) {
        bookmarkData = data
    }

    func clearBookmarkData() {
        bookmarkData = nil
    }
}

private final class TestLogManager: LogManaging {
    func info(_ message: String) {}
    func error(_ message: String) {}
}

@MainActor
private final class TestPowerEventManager: PowerEventManaging {
    private var willSleepHandler: (@MainActor () -> Void)?
    private var didWakeHandler: (@MainActor () -> Void)?

    func observeWillSleep(using handler: @escaping @MainActor () -> Void) {
        willSleepHandler = handler
    }

    func observeDidWake(using handler: @escaping @MainActor () -> Void) {
        didWakeHandler = handler
    }

    func emitWillSleep() {
        willSleepHandler?()
    }

    func emitDidWake() {
        didWakeHandler?()
    }
}

private final class TestLaunchAtLoginManager: LaunchAtLoginManaging {
    private var currentStatus: LaunchAtLoginStatus
    private let shouldThrow: Bool

    init(initialStatus: LaunchAtLoginStatus = .notRegistered, shouldThrow: Bool = false) {
        self.currentStatus = initialStatus
        self.shouldThrow = shouldThrow
    }

    convenience init(isEnabled: Bool, shouldThrow: Bool = false) {
        self.init(initialStatus: isEnabled ? .enabled : .notRegistered, shouldThrow: shouldThrow)
    }

    func status() -> LaunchAtLoginStatus {
        currentStatus
    }

    func setEnabled(_ enabled: Bool) throws {
        if shouldThrow {
            throw NSError(domain: "TestLaunchAtLoginManager", code: 1)
        }
        currentStatus = enabled ? .enabled : .notRegistered
    }
}

private final class TestPermissionManager: PermissionManaging {
    func cameraPermissionState() -> CameraPermissionState { .authorized }
    func requestCameraPermission() async -> Bool { true }
    func microphonePermissionState() -> CameraPermissionState { .authorized }
    func requestMicrophonePermission() async -> Bool { true }
}

@MainActor
private final class TestArmingController: ArmingControlling {
    var onLockStateChanged: ((Bool) -> Void)?
    private(set) var startCallCount = 0
    private(set) var stopCallCount = 0

    func start() {
        startCallCount += 1
    }

    func stop() {
        stopCallCount += 1
    }

    func emitLockState(_ locked: Bool) {
        onLockStateChanged?(locked)
    }
}

private final class TestCaptureController: CaptureControlling {
    weak var delegate: CaptureControllerDelegate?
    let previewLayer = AVCaptureVideoPreviewLayer()
    var recordingActive = false
    private(set) var startRecordingCallCount = 0
    private(set) var stopRecordingCallCount = 0
    private(set) var stopMonitoringCallCount = 0
    private(set) var lastStopMonitoringRequestedRecording: Bool?

    func isRecordingActive() -> Bool {
        recordingActive
    }

    func setFrameAnalysisEnabled(_ enabled: Bool) {}
    func startMonitoring() {}
    func stopMonitoring(stopRecording: Bool) {
        stopMonitoringCallCount += 1
        lastStopMonitoringRequestedRecording = stopRecording
    }

    func startRecording(to fileURL: URL) {
        startRecordingCallCount += 1
    }

    func stopRecording() {
        stopRecordingCallCount += 1
    }

    func emitFrame() {
        let frame = VideoFrame(
            timestamp: Date(timeIntervalSince1970: 1000),
            width: 8,
            height: 8,
            luma: Array(repeating: 128, count: 64)
        )
        delegate?.captureController(CaptureController(), didOutput: frame)
    }
}

private final class TestMotionDetector: MotionDetecting {
    func reset() {}
    func consume(_ frame: VideoFrame) -> MotionDecision {
        MotionDecision(isMotion: true, ratio: 1.0)
    }
}

private final class TestRecordingManager: RecordingManaging {
    private(set) var isRecording = false
    let currentRootDirectory = FileManager.default.temporaryDirectory
    private(set) var forceStopCallCount = 0
    private(set) var markRecordingFinishedCallCount = 0

    func updateRootDirectory(_ url: URL, securityScopedBookmarkData: Data?) {}

    func handleMotionDetected(at now: Date) -> RecordingAction {
        guard !isRecording else { return .none }
        isRecording = true
        return .start
    }

    func handleNoMotionTick(at now: Date) -> RecordingAction {
        .none
    }

    func forceStop(reason: StopReason) -> RecordingAction {
        forceStopCallCount += 1
        guard isRecording else { return .none }
        return .stop(reason)
    }

    func prepareRecordingURL(at date: Date) throws -> URL {
        currentRootDirectory.appendingPathComponent("event.mov")
    }

    func markRecordingFinished() {
        markRecordingFinishedCallCount += 1
        isRecording = false
    }
}

private final class FailingPrepareRecordingManager: RecordingManaging {
    private(set) var isRecording = false
    let currentRootDirectory = FileManager.default.temporaryDirectory
    private(set) var forceStopCallCount = 0
    private(set) var markRecordingFinishedCallCount = 0

    func updateRootDirectory(_ url: URL, securityScopedBookmarkData: Data?) {}

    func handleMotionDetected(at now: Date) -> RecordingAction {
        guard !isRecording else { return .none }
        isRecording = true
        return .start
    }

    func handleNoMotionTick(at now: Date) -> RecordingAction {
        .none
    }

    func forceStop(reason: StopReason) -> RecordingAction {
        forceStopCallCount += 1
        guard isRecording else { return .none }
        return .stop(reason)
    }

    func prepareRecordingURL(at date: Date) throws -> URL {
        throw NSError(
            domain: "FailingPrepareRecordingManager",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Simulated prepare failure"]
        )
    }

    func markRecordingFinished() {
        markRecordingFinishedCallCount += 1
        isRecording = false
    }
}

private final class TestRecordingFolderManager: RecordingFolderManaging {
    func restoreSavedFolder() throws -> ResolvedRecordingFolder? { nil }
    func saveFolder(_ url: URL) throws -> Data { Data() }
    func clearSavedFolder() {}
}

private struct TestClock: Clock {
    let nowDate: Date
    func now() -> Date { nowDate }
}
