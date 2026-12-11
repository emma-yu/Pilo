import SwiftUI

/// MenuBar popover v3.1：保留 hero + 仓库列表 + **完整 MenuActionRow footer**。
/// 移除 "一键推送全部"——push 走主面板单仓库 flow。
struct MenuBarView: View {

    let showMainPanel: () -> Void
    let showOnboarding: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.hasCompletedOnboarding.rawValue) private var hasCompletedOnboarding: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            if appState.isKillSwitchActive {
                killSwitchBanner
                    .padding(.horizontal, PiloSpacing.l)
                    .padding(.top, PiloSpacing.m)
            }

            hero
                .padding(.top, PiloSpacing.l)
                .padding(.bottom, PiloSpacing.m)

            content

            divider
                .padding(.vertical, PiloSpacing.s)

            footer
                .padding(.bottom, PiloSpacing.s)
        }
        .frame(width: 360)
        .padding(.horizontal, PiloSpacing.m)
        .background(Color.creamBg)
        .task {
            if !hasCompletedOnboarding {
                showOnboarding()
            }
        }
    }

    // MARK: - Kill switch banner

    private var killSwitchBanner: some View {
        Button {
            appState.deactivateKillSwitch()
        } label: {
            HStack(spacing: PiloSpacing.s) {
                Image(systemName: "eye.slash.fill")
                    .foregroundStyle(Color.amberWarn)
                Text(Copy.KillSwitch.bannerInMenuBar(appState.tone, remainingHours: appState.killSwitchRemainingHours))
                    .font(.piloCaption)
                    .foregroundStyle(Color.inkSecondary)
                    .multilineTextAlignment(.leading)
                Spacer()
            }
            .padding(.horizontal, PiloSpacing.m)
            .padding(.vertical, PiloSpacing.s)
            .background(
                RoundedRectangle(cornerRadius: PiloRadius.small, style: .continuous)
                    .fill(Color.amberWarn.opacity(0.16))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Hero（真鸽子 + 标题 + 副标题）

    @ViewBuilder
    private var hero: some View {
        VStack(spacing: PiloSpacing.s) {
            // 邮局风：mascot 上方加金色装饰线
            OrnamentDivider(width: 200)
                .padding(.bottom, PiloSpacing.xs)
            PiloMascot(mood: heroMood, size: 84, breathing: true)
                .padding(.bottom, PiloSpacing.xs)
            Text(heroTitle)
                .font(.piloSerifTitle)
                .tracking(0.3)
                .foregroundStyle(Color.inkPrimary)
            Text(heroSubtitle)
                .font(.piloSerifSubtitle)
                .foregroundStyle(Color.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var heroMood: PiloMascot.Mood {
        if appState.isKillSwitchActive { return .sunglasses }
        if appState.gitExecutablePath == nil { return .worried }
        if !appState.isInitialScanComplete && appState.repositories.isEmpty { return .alert }
        if appState.repositories.isEmpty { return .sleeping }
        if appState.pendingRepos.isEmpty { return .happy }
        return .alert
    }

    private var heroTitle: String {
        let lang = appState.language
        if appState.isKillSwitchActive {
            return Copy.MenuBar.heroTitlePaused(lang)
        }
        if appState.gitExecutablePath == nil {
            return Copy.MenuBar.heroTitleGitNotFound(lang)
        }
        if !appState.isInitialScanComplete && appState.repositories.isEmpty {
            return Copy.MenuBar.heroTitleScanning(lang)
        }
        if appState.repositories.isEmpty {
            return Copy.MenuBar.heroTitleEmpty(lang)
        }
        if appState.pendingRepos.isEmpty {
            return Copy.MenuBar.heroTitleSynced(lang)
        }
        return Copy.MenuBar.heroTitleEmpty(lang)
    }

    private var heroSubtitle: String {
        let lang = appState.language
        let tone = appState.tone
        if appState.isKillSwitchActive {
            return Copy.MenuBar.heroSubtitleAutoRestore(lang, hours: appState.killSwitchRemainingHours)
        }
        if appState.gitExecutablePath == nil {
            return Copy.gitNotFound(tone, lang).components(separatedBy: "\n").last ?? ""
        }
        if !appState.isInitialScanComplete && appState.repositories.isEmpty {
            return Copy.MenuBar.heroSubtitleAlmostThere(lang)
        }
        if appState.repositories.isEmpty {
            return Copy.emptyNoRepos(tone, lang).components(separatedBy: "\n").last ?? ""
        }
        if appState.pendingRepos.isEmpty {
            return Copy.menubarAllSynced(tone, lang).components(separatedBy: "\n").last ?? ""
        }
        return Copy.menubarPendingHeader(tone, lang, count: appState.pendingRepos.count)
    }

    // MARK: - Content（仓库列表）

    @ViewBuilder
    private var content: some View {
        if !appState.pendingRepos.isEmpty {
            VStack(alignment: .leading, spacing: PiloSpacing.s) {
                // 斜体宋体 group label — 邮局风 + 信堆叠 icon，强化"待寄出"复数感
                HStack(spacing: 6) {
                    Image("LetterStack")
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 22, height: 22)
                    Text(Copy.MenuBar.groupLabelLetters(lang))
                        .font(.piloSerifLabel)
                        .foregroundStyle(Color.piloGoldDark)
                        .tracking(0.5)
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.piloGold, Color.piloGold.opacity(0)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 1)
                }
                .padding(.horizontal, PiloSpacing.xs)
                .padding(.bottom, PiloSpacing.xs)

                VStack(spacing: 2) {
                    ForEach(appState.pendingRepos.prefix(4)) { repo in
                        pendingRepoRow(repo)
                    }
                    if appState.pendingRepos.count > 4 {
                        Text(Copy.MenuBar.moreReposCount(lang, count: appState.pendingRepos.count - 4))
                            .font(.piloSerifSubtitle)
                            .foregroundStyle(Color.inkTertiary)
                            .padding(.top, PiloSpacing.xs)
                    }
                }
            }
            .padding(.horizontal, PiloSpacing.xs)
        }
    }

    private var lang: Language { appState.language }

    private func pendingRepoRow(_ repo: Repository) -> some View {
        Button {
            appState.selectRepo(repo.id)
            openMainPanel()
        } label: {
            HStack(spacing: PiloSpacing.s) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(repo.name)
                        .font(.piloSection)
                        .foregroundStyle(Color.inkPrimary)
                    Text(repoSubtitle(repo))
                        .font(.piloCaption)
                        .foregroundStyle(Color.inkSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.inkTertiary)
            }
            .padding(.vertical, PiloSpacing.s)
            .padding(.horizontal, PiloSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverable(highlight: Color.piloBlue.opacity(0.08), cornerRadius: PiloRadius.small)
    }

    private func repoSubtitle(_ repo: Repository) -> String {
        var bits: [String] = []
        if repo.aheadCount > 0      { bits.append("↑ \(repo.aheadCount)") }
        if repo.behindCount > 0     { bits.append("↓ \(repo.behindCount)") }
        if repo.uncommittedCount > 0 {
            bits.append(Copy.MenuBar.repoUncommittedCount(lang, count: repo.uncommittedCount))
        }
        return bits.joined(separator: " · ")
    }

    // MARK: - Footer (Phase 2 style — 三行 MenuActionRow，已去除一键推送)

    private func openMainPanel() {
        dismiss()
        showMainPanel()
    }

    private var footer: some View {
        VStack(spacing: 0) {
            MenuActionRow(
                icon: "macwindow",
                title: Copy.menubarOpenMainWindow(appState.language),
                shortcut: "⌘↑",
                action: openMainPanel
            )
            .keyboardShortcut(.upArrow, modifiers: .command)
            // 邮票本快速召唤——切换屏幕边缘 floating dock 显隐
            MenuActionRow(
                icon: "wand.and.stars",
                title: appState.floatingStampDockVisible
                    ? Copy.menubarQuickStampsHide(appState.language)
                    : Copy.menubarQuickStampsShow(appState.language),
                shortcut: nil,
                action: { appState.setFloatingStampDockVisible(!appState.floatingStampDockVisible) }
            )
            MenuActionRowWithSettingsLink(
                icon: "gearshape",
                title: Copy.menubarSettings(appState.language),
                shortcut: "⌘,"
            )
            MenuActionRow(
                icon: "power",
                title: Copy.menubarQuit(appState.language),
                shortcut: "⌘Q",
                isDestructive: true,
                action: { NSApplication.shared.terminate(nil) }
            )
            .keyboardShortcut("q")
        }
    }

    // MARK: - Divider

    private var divider: some View {
        // 邮局风金色 hairline
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [Color.piloGold.opacity(0), Color.piloGold.opacity(0.5), Color.piloGold.opacity(0)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1)
    }
}

// MARK: - Menu action row

private struct MenuActionRow: View {
    let icon: String
    let title: String
    let shortcut: String?
    var isDestructive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: PiloSpacing.m) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 18)
                    .foregroundStyle(isDestructive ? Color.roseDanger : Color.piloBlue)
                Text(title)
                    .font(.piloBody)
                    .foregroundStyle(Color.inkPrimary)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(.piloCaption)
                        .foregroundStyle(Color.inkTertiary)
                }
            }
            .padding(.horizontal, PiloSpacing.s)
            .padding(.vertical, PiloSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverable(
            highlight: (isDestructive ? Color.roseDanger : Color.piloBlue).opacity(0.10),
            cornerRadius: PiloRadius.small
        )
    }
}

private struct MenuActionRowWithSettingsLink: View {
    let icon: String
    let title: String
    let shortcut: String

    var body: some View {
        SettingsLink {
            HStack(spacing: PiloSpacing.m) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 18)
                    .foregroundStyle(Color.piloBlue)
                Text(title)
                    .font(.piloBody)
                    .foregroundStyle(Color.inkPrimary)
                Spacer()
                Text(shortcut)
                    .font(.piloCaption)
                    .foregroundStyle(Color.inkTertiary)
            }
            .padding(.horizontal, PiloSpacing.s)
            .padding(.vertical, PiloSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverable(highlight: Color.piloBlue.opacity(0.10), cornerRadius: PiloRadius.small)
    }
}
