import CoreGraphics
import Foundation

protocol LockStateProvider {
    func isScreenLocked() -> Bool
}

struct DefaultLockStateProvider: LockStateProvider {
    func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return false
        }

        if let locked = session["CGSSessionScreenIsLocked"] as? Int {
            return locked != 0
        }

        if let locked = session["CGSSessionScreenIsLocked"] as? Bool {
            return locked
        }

        if let onConsole = session[kCGSessionOnConsoleKey as String] as? Bool {
            return !onConsole
        }

        return false
    }
}

@MainActor
final class ArmingController: ArmingControlling {
    private let lockStateProvider: LockStateProvider
    private let pollInterval: TimeInterval
    private var timer: Timer?
    private(set) var isLocked = false

    var onLockStateChanged: ((Bool) -> Void)?

    init(lockStateProvider: LockStateProvider = DefaultLockStateProvider(), pollInterval: TimeInterval = 1.0) {
        self.lockStateProvider = lockStateProvider
        self.pollInterval = pollInterval
    }

    func start() {
        stop()
        pollOnce()
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollOnce()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isLocked = false
    }

    private func pollOnce() {
        let nextLocked = lockStateProvider.isScreenLocked()
        guard nextLocked != isLocked else { return }
        isLocked = nextLocked
        onLockStateChanged?(nextLocked)
    }
}
