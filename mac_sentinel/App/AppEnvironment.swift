import Foundation

struct AppEnvironment {
    let logManager: LogManaging
    let powerEventManager: PowerEventManaging
    let launchAtLoginManager: LaunchAtLoginManaging
    let permissionManager: PermissionManaging
    let armingController: ArmingControlling
    let captureController: CaptureControlling
    let motionDetector: MotionDetecting
    let recordingManager: RecordingManaging
    let recordingFolderManager: RecordingFolderManaging
    let clock: Clock

    @MainActor
    static func live() -> AppEnvironment {
        let folderStore = RecordingFolderStore()
        return AppEnvironment(
            logManager: LogManager.shared,
            powerEventManager: PowerEventManager(),
            launchAtLoginManager: LaunchAtLoginManager(),
            permissionManager: PermissionManager(),
            armingController: ArmingController(),
            captureController: CaptureController(),
            motionDetector: MotionDetector(),
            recordingManager: RecordingManager(),
            recordingFolderManager: RecordingFolderManager(folderStore: folderStore),
            clock: SystemClock()
        )
    }
}
