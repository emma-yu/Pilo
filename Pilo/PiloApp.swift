import SwiftUI

@main
struct PiloApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        // 1. 菜单栏弹窗 — 用 SF Symbol（用户偏好：彩色 mascot 留给 Dock，菜单栏要轻量）
        MenuBarExtra("Pilo", systemImage: menuBarSymbol) {
            MenuBarView(showMainPanel: appDelegate.showMainPanel, showOnboarding: appDelegate.showOnboarding)
                .environment(appState)
                .tone(appState.tone)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(showOnboarding: appDelegate.showOnboarding)
                .environment(appState)
                .tone(appState.tone)
        }
    }

    // 菜单栏图标：用 SF Symbol，按状态切换；不会糊也省 menubar 空间
    private var menuBarSymbol: String {
        if appState.isKillSwitchActive { return "eye.slash" }
        if appState.gitExecutablePath == nil { return "exclamationmark.triangle" }
        let pending = appState.pendingRepos.count
        if pending == 0 { return "bird" }
        return "bird.fill"
    }
}
