import AppKit
import Foundation

@MainActor
final class PowerEventManager: PowerEventManaging {
    private let notificationCenter: NotificationCenter

    init(notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.notificationCenter = notificationCenter
    }

    func observeWillSleep(using handler: @escaping @MainActor () -> Void) {
        notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                handler()
            }
        }
    }

    func observeDidWake(using handler: @escaping @MainActor () -> Void) {
        notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                handler()
            }
        }
    }
}
