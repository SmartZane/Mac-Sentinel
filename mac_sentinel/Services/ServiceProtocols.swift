import AVFoundation
import Foundation

protocol LogManaging {
    func info(_ message: String)
    func error(_ message: String)
}

protocol PowerEventManaging {
    func observeWillSleep(using handler: @escaping @MainActor () -> Void)
    func observeDidWake(using handler: @escaping @MainActor () -> Void)
}

enum LaunchAtLoginStatus: Equatable {
    case notRegistered
    case enabled
    case requiresApproval
    case unavailable

    var isToggleOn: Bool {
        switch self {
        case .enabled, .requiresApproval:
            return true
        case .notRegistered, .unavailable:
            return false
        }
    }

    var displayText: String {
        switch self {
        case .notRegistered:
            return "未开启"
        case .enabled:
            return "已开启"
        case .requiresApproval:
            return "等待系统批准"
        case .unavailable:
            return "当前不可用"
        }
    }
}

protocol LaunchAtLoginManaging {
    func status() -> LaunchAtLoginStatus
    func setEnabled(_ enabled: Bool) throws
}

protocol PermissionManaging {
    func cameraPermissionState() -> CameraPermissionState
    func requestCameraPermission() async -> Bool
    func microphonePermissionState() -> CameraPermissionState
    func requestMicrophonePermission() async -> Bool
}

@MainActor
protocol ArmingControlling: AnyObject {
    var onLockStateChanged: ((Bool) -> Void)? { get set }
    func start()
    func stop()
}

protocol CaptureControlling: AnyObject {
    var delegate: CaptureControllerDelegate? { get set }
    var previewLayer: AVCaptureVideoPreviewLayer { get }

    func isRecordingActive() -> Bool
    func setFrameAnalysisEnabled(_ enabled: Bool)
    func startMonitoring()
    func stopMonitoring(stopRecording: Bool)
    func startRecording(to fileURL: URL)
    func stopRecording()
}

protocol MotionDetecting {
    func reset()
    func consume(_ frame: VideoFrame) -> MotionDecision
}

protocol RecordingManaging {
    var isRecording: Bool { get }
    var currentRootDirectory: URL { get }

    func updateRootDirectory(_ url: URL, securityScopedBookmarkData: Data?)
    func handleMotionDetected(at now: Date) -> RecordingAction
    func handleNoMotionTick(at now: Date) -> RecordingAction
    func forceStop(reason: StopReason) -> RecordingAction
    func prepareRecordingURL(at date: Date) throws -> URL
    func markRecordingFinished()
}
