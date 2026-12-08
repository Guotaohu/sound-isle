import AppKit
import Combine
import SwiftUI
#if SPARKLE_UPDATES
import Sparkle
#endif

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let store = PlayerStore()
    private var window: NSWindow!
    private var nowPlayingTitle: AnyCancellable?
    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var hideAfterFullScreen = false
    private var settingsWindow: NSWindow?
    private var menuBarPlayer: MenuBarPlayer?

    #if SPARKLE_UPDATES
    private var updater: SPUStandardUpdaterController?
    #endif

    func applicationDidFinishLaunching(_ note: Notification) {
        let hosting = NSHostingController(rootView: RootView(store: store))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "声屿"
        // The title bar takes the colour of the window below it instead of a grey strip.
        window.titlebarAppearsTransparent = true
        // The song name is not drawn in the title bar any more; the toolbar row moves up into that space.
        // (The title is still set, so Mission Control and the Window menu show the song.)
        window.titleVisibility = .hidden
        window.isOpaque = true
        window.backgroundColor = NSColor(red: 0.075, green: 0.07, blue: 0.065, alpha: 1)
        window.contentViewController = hosting
        window.delegate = self
        window.contentMinSize = NSSize(width: Layout.minWindow.width, height: Layout.minWindow.height)
        window.collectionBehavior = [.fullScreenPrimary]
        window.center()
        window.setFrameAutosaveName("SoundIsleNativeWindow")
        NSApp.appearance = NSAppearance(named: .darkAqua)
        window.appearance = NSAppearance(named: .darkAqua)
        // Show the song that is playing in the window title (Dock, Mission Control, Window menu).
        nowPlayingTitle = store.$currentID.combineLatest(store.$playing)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, playing in
                guard let self else { return }
                if let song = self.store.current {
                    self.window.title = (playing ? "♪ " : "") + song.title
                    self.window.subtitle = song.artist
                } else {
                    self.window.title = "声屿"
                    self.window.subtitle = ""
                }
            }
        #if SPARKLE_UPDATES
        if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") is String,
           Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") is String {
            updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        }
        #endif
        installMenus()
        menuBarPlayer = MenuBarPlayer(store: store) { [weak self] in
            self?.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        // Keyboard: handled here so it works wherever the focus is, except while typing in a text field.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if let editor = self.window.firstResponder as? NSTextView, editor.isEditable {
                // Esc leaves the search field; space in an empty search field still plays / pauses.
                if event.keyCode == 53 { self.window.makeFirstResponder(nil); return nil }
                if event.keyCode == 49, editor.string.isEmpty {
                    self.window.makeFirstResponder(nil)
                    self.store.togglePlayback()
                    return nil
                }
                return event
            }
            return self.store.handleKey(event) ? nil : event
        }
        // Clicking anywhere outside the search field takes the typing focus away from it.
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, event.window === self.window,
                  let editor = self.window.firstResponder as? NSTextView else { return event }
            let field = (editor.delegate as? NSView) ?? editor
            if !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
                self.window.makeFirstResponder(nil)
            }
            return event
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Don't start with the cursor in the search field, so the space bar plays music right away.
        for delay in [0.05, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.window.makeFirstResponder(nil) }
        }
    }

    /// Closing keeps the music playing. In full screen, leave full screen first, otherwise an empty black space remains.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !Preference.flag(Preference.keepPlayingWhenClosed), store.playing { store.togglePlayback() }
        if sender.styleMask.contains(.fullScreen) {
            hideAfterFullScreen = true
            sender.toggleFullScreen(nil)
        } else {
            sender.orderOut(nil)
        }
        return false
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        if hideAfterFullScreen {
            hideAfterFullScreen = false
            window.orderOut(nil)
        }
    }
    func applicationWillTerminate(_ notification: Notification) { store.flushSave() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow(nil)
        return true
    }

    @objc private func showWindow(_ sender: Any?) { window.makeKeyAndOrderFront(nil) }
    @objc private func importSongs(_ sender: Any?) { showWindow(nil); store.chooseMusic() }
    @objc private func importFolders(_ sender: Any?) { showWindow(nil); store.chooseMusic(folders: true) }
    @objc private func playPause(_ sender: Any?) { store.togglePlayback() }
    @objc private func next(_ sender: Any?) { store.advance(1) }
    @objc private func previous(_ sender: Any?) { store.advance(-1) }
    @objc private func immersive(_ sender: Any?) { showWindow(nil); store.immersive.toggle() }
    @objc private func fullScreen(_ sender: Any?) { window.toggleFullScreen(nil) }

    /// One settings window, reused; it stays dark like the main window.
    @objc private func showSettings(_ sender: Any?) {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }
        var automatic: Binding<Bool>? = nil
        var checkNow: (() -> Void)? = nil
        #if SPARKLE_UPDATES
        if let updater {
            automatic = Binding(get: { updater.updater.automaticallyChecksForUpdates },
                                set: { updater.updater.automaticallyChecksForUpdates = $0 })
            checkNow = { updater.checkForUpdates(nil) }
        }
        #endif
        let view = SettingsView(store: store, automaticUpdates: automatic, checkForUpdates: checkNow)
        let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 640),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
        settings.title = "设置"
        settings.appearance = NSAppearance(named: .darkAqua)
        settings.isReleasedWhenClosed = false
        settings.contentViewController = NSHostingController(rootView: view)
        settings.center()
        settings.makeKeyAndOrderFront(nil)
        settingsWindow = settings
    }

    private func installMenus() {
        let root = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let heading = NSMenuItem()
            let submenu = NSMenu(title: title)
            root.addItem(heading)
            heading.submenu = submenu
            return submenu
        }
        func add(_ menu: NSMenu, _ title: String, _ selector: Selector, _ key: String = "",
                 modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            menu.addItem(item)
        }

        let application = menu("声屿")
        add(application, "关于声屿", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        application.addItem(.separator())
        add(application, "设置…", #selector(showSettings(_:)), ",", target: self)
        #if SPARKLE_UPDATES
        if let updater {
            add(application, "检查更新…", #selector(SPUStandardUpdaterController.checkForUpdates(_:)), target: updater)
        }
        #endif
        application.addItem(.separator())
        add(application, "隐藏声屿", #selector(NSApplication.hide(_:)), "h")
        add(application, "退出声屿", #selector(NSApplication.terminate(_:)), "q")

        let file = menu("文件")
        add(file, "导入音乐…", #selector(importSongs(_:)), "o", target: self)
        add(file, "导入文件夹…", #selector(importFolders(_:)), "o", modifiers: [.command, .shift], target: self)
        add(file, "关闭窗口", #selector(NSWindow.performClose(_:)), "w")

        let edit = menu("编辑")
        add(edit, "撤销", Selector(("undo:")), "z")
        add(edit, "重做", Selector(("redo:")), "z", modifiers: [.command, .shift])
        edit.addItem(.separator())
        add(edit, "剪切", #selector(NSText.cut(_:)), "x")
        add(edit, "复制", #selector(NSText.copy(_:)), "c")
        add(edit, "粘贴", #selector(NSText.paste(_:)), "v")
        add(edit, "全选", #selector(NSText.selectAll(_:)), "a")

        let playback = menu("播放")
        add(playback, "播放或暂停", #selector(playPause(_:)), target: self)
        add(playback, "上一首", #selector(previous(_:)), "[", target: self)
        add(playback, "下一首", #selector(next(_:)), "]", target: self)

        let view = menu("显示")
        add(view, "打开或收起沉浸歌词", #selector(immersive(_:)), "l", target: self)
        add(view, "全屏", #selector(fullScreen(_:)), "f", modifiers: [.command, .control], target: self)
        let windows = menu("窗口")
        add(windows, "最小化", #selector(NSWindow.performMiniaturize(_:)), "m")
        add(windows, "声屿", #selector(showWindow(_:)), "1", target: self)
        NSApp.windowsMenu = windows
        NSApp.mainMenu = root
    }
}

@main
enum SoundIsleLaunch {
    @MainActor static func main() {
        let application = NSApplication.shared
        let appDelegate = AppDelegate()
        application.delegate = appDelegate
        application.setActivationPolicy(.regular)
        withExtendedLifetime(appDelegate) { application.run() }
    }
}
