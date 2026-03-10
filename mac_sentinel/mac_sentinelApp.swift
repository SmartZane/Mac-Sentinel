import SwiftUI

@main
struct mac_sentinelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var coordinator = AppCoordinator()

    var body: some Scene {
        MenuBarExtra("哨兵", systemImage: coordinator.menuBarIconName) {
            MenuBarView(coordinator: coordinator)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            EmptyView()
        }
    }
}
