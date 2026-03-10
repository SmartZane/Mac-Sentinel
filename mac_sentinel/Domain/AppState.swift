import Foundation

enum AppSecurityState: String {
    case disarmed
    case armedIdle
    case recording

    var displayName: String {
        switch self {
        case .disarmed: return "未布防"
        case .armedIdle: return "已布防"
        case .recording: return "录制中"
        }
    }

    var menuBarSymbolName: String {
        switch self {
        case .disarmed:
            return "shield.slash"
        case .armedIdle:
            return "shield"
        case .recording:
            return "record.circle.fill"
        }
    }
}

enum StopReason: String {
    case timeout
    case unlock
    case error
    case appTermination

    var displayName: String {
        switch self {
        case .timeout:
            return "超时无移动"
        case .unlock:
            return "用户解锁"
        case .error:
            return "发生错误"
        case .appTermination:
            return "应用退出"
        }
    }
}
