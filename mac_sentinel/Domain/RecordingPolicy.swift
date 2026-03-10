import Foundation

struct RecordingPolicy {
    let minimumDuration: TimeInterval
    let extensionDuration: TimeInterval
    let noMotionStopDuration: TimeInterval

    static let `default` = RecordingPolicy(
        minimumDuration: 0,
        extensionDuration: 0,
        noMotionStopDuration: 60
    )
}

enum RecordingAction {
    case none
    case start
    case stop(StopReason)
}
