import SwiftUI

extension AppSecurityState {
    var statusTint: Color {
        switch self {
        case .disarmed:
            return .secondary
        case .armedIdle:
            return .orange
        case .recording:
            return .red
        }
    }
}
