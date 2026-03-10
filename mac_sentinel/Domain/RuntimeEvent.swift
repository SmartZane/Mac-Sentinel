import Foundation

enum RuntimeEvent: Equatable {
    case idle
    case recordingFolderUpdated
    case recordingFolderUpdateFailed
    case cameraPermissionRequired
    case previewOpened
    case previewClosed
    case armed
    case disarmed
    case recordingRequested
    case recordingStartFailed
    case recordingStopped(StopReason)
    case motionDetected
    case recordingInProgress(String)
    case recordingError
    case recordingSaved(String)
    case captureFailed
    case systemSleeping
    case systemWoke
    case launchAtLoginUpdated(LaunchAtLoginStatus)
    case launchAtLoginUpdateFailed

    var displayText: String {
        switch self {
        case .idle:
            return "空闲"
        case .recordingFolderUpdated:
            return "录像目录已更新"
        case .recordingFolderUpdateFailed:
            return "录像目录更新失败"
        case .cameraPermissionRequired:
            return "需要摄像头权限"
        case .previewOpened:
            return "预览已打开"
        case .previewClosed:
            return "预览已关闭"
        case .armed:
            return "已布防"
        case .disarmed:
            return "未布防"
        case .recordingRequested:
            return "已请求开始录制"
        case .recordingStartFailed:
            return "录制启动失败"
        case .recordingStopped(let reason):
            return "录制已停止（\(reason.displayName)）"
        case .motionDetected:
            return "检测到移动"
        case .recordingInProgress(let fileName):
            return "录制中：\(fileName)"
        case .recordingError:
            return "录制发生错误"
        case .recordingSaved(let fileName):
            return "已保存：\(fileName)"
        case .captureFailed:
            return "采集失败"
        case .systemSleeping:
            return "系统休眠，监控已停止"
        case .systemWoke:
            return "系统已唤醒"
        case .launchAtLoginUpdated(let status):
            switch status {
            case .notRegistered:
                return "已关闭开机启动"
            case .enabled:
                return "已开启开机启动"
            case .requiresApproval:
                return "已请求开机启动，等待系统批准"
            case .unavailable:
                return "开机启动当前不可用"
            }
        case .launchAtLoginUpdateFailed:
            return "开机启动设置失败"
        }
    }
}
