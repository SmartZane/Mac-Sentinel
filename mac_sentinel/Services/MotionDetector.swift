import Foundation

struct MotionDetectorConfiguration {
    let pixelDifferenceThreshold: UInt8
    let motionRatioThreshold: Double
    let triggerConsecutiveFrames: Int
    let globalBrightnessShiftThreshold: Double
    let minActiveBlocks: Int
    let blockActivationRatio: Double

    static let `default` = MotionDetectorConfiguration(
        pixelDifferenceThreshold: 25,
        motionRatioThreshold: 0.025,
        triggerConsecutiveFrames: 3,
        globalBrightnessShiftThreshold: 24,
        minActiveBlocks: 3,
        blockActivationRatio: 0.10
    )
}

final class MotionDetector: MotionDetecting {
    private let config: MotionDetectorConfiguration
    private let blockCols = 8
    private let blockRows = 6
    private let blockCount = 8 * 6

    private var previousFrame: VideoFrame?
    private var consecutiveHits = 0
    private var blockChangedCount = Array(repeating: 0, count: 8 * 6)
    private var blockTotalCount = Array(repeating: 0, count: 8 * 6)

    init(config: MotionDetectorConfiguration = .default) {
        self.config = config
    }

    func reset() {
        previousFrame = nil
        consecutiveHits = 0
        for idx in 0..<blockCount {
            blockChangedCount[idx] = 0
            blockTotalCount[idx] = 0
        }
    }

    func consume(_ frame: VideoFrame) -> MotionDecision {
        guard let previousFrame,
              previousFrame.width == frame.width,
              previousFrame.height == frame.height,
              previousFrame.luma.count == frame.luma.count else {
            self.previousFrame = frame
            consecutiveHits = 0
            return MotionDecision(isMotion: false, ratio: 0)
        }

        var changedPixels = 0
        var deltaSum = 0
        let blockWidth = max(frame.width / blockCols, 1)
        let blockHeight = max(frame.height / blockRows, 1)

        for idx in 0..<blockCount {
            blockChangedCount[idx] = 0
            blockTotalCount[idx] = 0
        }

        for y in 0..<frame.height {
            for x in 0..<frame.width {
                let index = y * frame.width + x
                let previous = previousFrame.luma[index]
                let current = frame.luma[index]
                let diffSigned = Int(current) - Int(previous)
                deltaSum += diffSigned
                let diff = abs(diffSigned)
                let blockX = min(x / blockWidth, blockCols - 1)
                let blockY = min(y / blockHeight, blockRows - 1)
                let blockIndex = blockY * blockCols + blockX
                blockTotalCount[blockIndex] += 1
                if diff > Int(config.pixelDifferenceThreshold) {
                    changedPixels += 1
                    blockChangedCount[blockIndex] += 1
                }
            }
        }

        var activeBlockCount = 0
        for idx in 0..<blockCount {
            guard blockTotalCount[idx] > 0 else { continue }
            let ratio = Double(blockChangedCount[idx]) / Double(blockTotalCount[idx])
            if ratio >= config.blockActivationRatio {
                activeBlockCount += 1
            }
        }

        let ratio = Double(changedPixels) / Double(frame.luma.count)
        let averageShift = abs(Double(deltaSum) / Double(frame.luma.count))
        let isLikelyLightingShift = averageShift >= config.globalBrightnessShiftThreshold && ratio < 0.30
        let hasEnoughLocalRegions = activeBlockCount >= config.minActiveBlocks

        if ratio >= config.motionRatioThreshold && !isLikelyLightingShift && hasEnoughLocalRegions {
            consecutiveHits += 1
        } else {
            consecutiveHits = 0
        }

        self.previousFrame = frame
        return MotionDecision(isMotion: consecutiveHits >= config.triggerConsecutiveFrames, ratio: ratio)
    }
}
