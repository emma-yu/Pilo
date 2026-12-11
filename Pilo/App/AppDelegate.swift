import AppKit
import Carbon
import SwiftUI

/// 接收 Dock 和访达事件，并管理主窗口、临时文档窗口和浮动邮票。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    private var floatingDockController: FloatingStampDockController?
    private var mainWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var markdownWindows: [URL: NSWindow] = [:]
    private var pendingMarkdownURLs: [URL] = []
    private var didFinishLaunching = false
    private var openedMarkdownAtLaunch = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        registerDocumentOpenHandler()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true
        for url in pendingMarkdownURLs {
            showMarkdown(at: url)
        }
        pendingMarkdownURLs.removeAll()

        // Keep document events routed here after SwiftUI finishes setting up its scenes.
        Task { @MainActor [weak self] in self?.registerDocumentOpenHandler() }
        observeDockToggle()
        syncDockVisibilityOnStartup()
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        guard !openedMarkdownAtLaunch else { return false }
        showMainPanel()
        return true
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainPanel()
        return false
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        _ = openMarkdown(urls)
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let opened = openMarkdown(filenames.map { URL(fileURLWithPath: $0) })
        sender.reply(toOpenOrPrint: opened ? .success : .failure)
    }

    private func registerDocumentOpenHandler() {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleOpenDocuments(_:reply:)),
            forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEOpenDocuments)
        )
    }

    @objc private func handleOpenDocuments(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        let opened = openMarkdown(Self.documentURLs(in: event))
        if !opened {
            reply.setParam(NSAppleEventDescriptor(int32: Int32(errAEEventNotHandled)),
                           forKeyword: AEKeyword(keyErrorNumber))
        }
    }

    static func documentURLs(in event: NSAppleEventDescriptor) -> [URL] {
        guard let documents = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else { return [] }
        guard documents.descriptorType == DescType(typeAEList) else {
            return documents.fileURLValue.map { [$0] } ?? []
        }
        return (0..<documents.numberOfItems).compactMap { index in
            documents.atIndex(index + 1)?.fileURLValue
        }
    }

    private func openMarkdown(_ urls: [URL]) -> Bool {
        let files = urls.filter { $0.isFileURL && ["md", "markdown"].contains($0.pathExtension.lowercased()) }
            .map(\.standardizedFileURL)
        guard !files.isEmpty else { return false }
        guard didFinishLaunching else {
            openedMarkdownAtLaunch = true
            pendingMarkdownURLs.append(contentsOf: files)
            return true
        }
        for file in files {
            showMarkdown(at: file)
        }
        return true
    }

    func showMainPanel() {
        guard let appState = AppState.shared else { return }
        if mainWindow == nil {
            let window = makeWindow(
                title: "Pilo",
                size: NSSize(width: 960, height: 680),
                minimumSize: NSSize(width: 880, height: 580),
                content: MainWindowView().environment(appState)
            )
            window.setFrameAutosaveName("PiloMainPanel")
            mainWindow = window
        }
        if let mainWindow {
            bringForward(mainWindow)
        }
    }

    func showOnboarding() {
        if let onboardingWindow {
            bringForward(onboardingWindow)
            return
        }
        guard let appState = AppState.shared else { return }
        let size = NSSize(width: 560, height: 560)
        let window = makeWindow(
            title: "Pilo",
            size: size,
            minimumSize: size,
            content: OnboardingFlow { [weak self] in
                self?.onboardingWindow?.close()
                self?.showMainPanel()
            }
            .environment(appState)
            .tone(appState.tone)
            .background(Color.creamBg)
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.remove([.resizable, .miniaturizable])
        window.delegate = self
        onboardingWindow = window
        bringForward(window)
    }

    private func showMarkdown(at url: URL) {
        guard let appState = AppState.shared else { return }
        if let existingWindow = markdownWindows[url] {
            bringForward(existingWindow)
            return
        }

        let window = makeWindow(
            title: url.lastPathComponent,
            size: NSSize(width: 900, height: 680),
            minimumSize: NSSize(width: 720, height: 600),
            content: MarkdownPreviewView(source: MarkdownPreviewSource(fileURL: url)) { [weak self] in
                self?.markdownWindows[url]?.close()
            }
            .environment(appState)
        )
        window.delegate = self
        markdownWindows[url] = window
        bringForward(window)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === onboardingWindow {
            onboardingWindow = nil
        } else if let url = markdownWindows.first(where: { $0.value === window })?.key {
            markdownWindows[url] = nil
        }
    }

    private func makeWindow<Content: View>(
        title: String, size: NSSize, minimumSize: NSSize, content: Content
    ) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.title = title
        window.contentViewController = NSHostingController(rootView: content)
        window.contentMinSize = minimumSize
        window.setContentSize(size)
        window.center()
        return window
    }

    private func bringForward(_ window: NSWindow) {
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.orderFrontRegardless()
        (window.attachedSheet ?? window).makeKeyAndOrderFront(nil)
    }

    /// 启动时显式拉一次 visibility——补 AppState.init defer post 的通知（彼时
    /// AppDelegate 还没注册观察者，通知发给空气，导致勾选了但 icon 不显示，必须
    /// 手动 toggle off→on 才能看到的 bug）。
    ///
    /// 直接读 UserDefaults：是 SSOT，且永远 ready（不依赖 AppState.shared 是否设置）。
    private func syncDockVisibilityOnStartup() {
        let visible = UserDefaults.standard.bool(forKey: SettingsKey.floatingStampDockVisible.rawValue)
        guard visible else { return }
        Task { @MainActor [weak self] in
            self?.updateDockVisibility(true)
        }
    }

    /// 监听 floating dock visibility 切换。
    /// 由 AppState.setFloatingStampDockVisible 触发；
    /// AppState.init 完成时也 post 一次（初始状态恢复）。
    private func observeDockToggle() {
        NotificationCenter.default.addObserver(
            forName: .floatingStampDockToggled,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let visible = (notification.object as? Bool) ?? false
            Task { @MainActor [weak self] in
                self?.updateDockVisibility(visible)
            }
        }
    }

    private func updateDockVisibility(_ visible: Bool) {
        guard let appState = AppState.shared else {
            NSLog("[AppDelegate] dock toggle 收到但 AppState.shared 未 ready")
            return
        }

        if visible {
            if floatingDockController == nil {
                floatingDockController = FloatingStampDockController(appState: appState)
            }
            floatingDockController?.show()
        } else {
            floatingDockController?.hide()
        }
    }
}
