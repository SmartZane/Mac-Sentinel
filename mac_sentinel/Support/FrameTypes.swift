import Foundation

struct VideoFrame {
    let timestamp: Date
    let width: Int
    let height: Int
    let luma: [UInt8]
}

struct MotionDecision {
    let isMotion: Bool
    let ratio: Double
}
