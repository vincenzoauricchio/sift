import AppKit
import SiftBridge
import os

let logger = Logger(subsystem: "dev.sift.Sift", category: "app")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = UsageHistory.makeEngine()
    private let indexer = FileIndexer()
    private let clipboard = ClipboardRecorder()
    private let plugins = PluginLibrary()
    private lazy var searchModel = SearchModel(engine: engine, indexer: indexer, plugins: plugins)
    private lazy var widgets = PluginWidgetsModel(library: plugins)
    private lazy var searchPanel = SearchPanel(model: searchModel, widgets: widgets)
    private lazy var clipboardPanel = ClipboardPanel(model: ClipboardModel(recorder: clipboard))
    private lazy var pluginPanel = PluginPanel(model: PluginModel(library: plugins)) { [weak self] in self?.searchPanel.show() }
    private lazy var settings = SettingsWindow(
        model: SettingsModel(
            engine: engine, indexer: indexer, clipboard: clipboard, plugins: plugins,
            register: { [weak self] action, shortcut in self?.register(shortcut, for: action) ?? false },
            onMenuBarChanged: { [weak self] in self?.updateStatusItem() }
        )
    )
    /// Serial, so an older scan never replaces a newer one.
    private let scanQueue = DispatchQueue(label: "dev.sift.Sift.apps", qos: .userInitiated)
    private var appWatcher: FolderWatcher?
    private var hotKeys: [ShortcutAction: HotKey] = [:]
    private var statusItem: NSStatusItem?
    private var menuItems: [ShortcutAction: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        statusItem = makeStatusItem()
        updateStatusItem()
        _ = register(.saved(for: .search), for: .search)
        if ClipboardSetting.isOn { _ = register(.saved(for: .clipboard), for: .clipboard) }
        clipboard.refresh()
        clipboard.startCleanup()
        engine.setPackages(extensions: ClutterFilter.indexRules(home: NSHomeDirectory()).packages)
        if PluginSetting.isOn { PluginEnvironment.prepare() }
        searchModel.onCommand = { [weak self] in self?.run($0) }
        widgets.onCommand = { [weak self] in self?.run(.plugin($0)) }
        logger.info("Full Disk Access: \(FullDiskAccess.isGranted)")
        let scan = { [engine] in
            let apps = AppDiscovery.installedApps()
            engine.setApps(apps: apps)
            logger.info("Indexed \(apps.count) apps")
            DispatchQueue.main.async {
                IconLoader.shared.reset()
                IconLoader.shared.prepare(apps.map { .file($0.path) })
            }
        }
        // Watches before the first scan, so no change falls in between.
        appWatcher = FolderWatcher(folders: AppDiscovery.folders, queue: scanQueue) { _, _ in scan() }
        // Until the first scan finishes apps are missing from the results.
        scanQueue.async(execute: scan)
        indexer.refresh()
        // These only change with macOS itself.
        scanQueue.async { [engine] in engine.setSettings(pages: SettingsPages.all()) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        indexer.save()
    }

    /// Opening Sift again while it runs shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        searchPanel.show()
        return false
    }

    @objc private func showSearch() {
        searchPanel.show()
    }

    @objc private func showClipboard() {
        clipboardPanel.show()
    }

    @objc private func showSettings() {
        settings.show()
    }

    private func run(_ command: LauncherCommand) {
        switch command {
        case .builtIn(.clipboardHistory) where ClipboardSetting.isOn: clipboardPanel.show()
        // That is where to turn it on.
        case .builtIn(.clipboardHistory): settings.show()
        case .plugin(let command): pluginPanel.show(command)
        }
    }

    /// Replaces the registered shortcut. Returns false if macOS refuses.
    private func register(_ shortcut: Shortcut?, for action: ShortcutAction) -> Bool {
        hotKeys[action] = nil  // First, because the same keys can't be registered twice.
        guard let shortcut else { return true }
        hotKeys[action] = HotKey(
            id: action.rawValue, keyCode: UInt32(shortcut.keyCode), modifiers: shortcut.carbonModifiers
        ) { [weak self] in
            self?.panel(for: action).toggle()
        }
        guard hotKeys[action] != nil else {
            logger.error("Could not register the shortcut; use the menu bar icon")
            return false
        }
        logger.info("Shortcut: \(shortcut.label, privacy: .public)")
        menuItems[action]?.keyEquivalent = shortcut.menuKey
        menuItems[action]?.keyEquivalentModifierMask = shortcut.modifiers
        return true
    }

    private func panel(for action: ShortcutAction) -> FloatingPanel {
        switch action {
        case .search: searchPanel
        case .clipboard: clipboardPanel
        }
    }

    /// Never visible, but shortcuts such as ⌘V and ⌘W only work through a menu.
    private func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let appItem = NSMenuItem()  // The first item is always the app menu.
        appItem.submenu = app
        main.addItem(appItem)
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }

    /// Only hides the icon, because the menu also keeps the state of its items.
    private func updateStatusItem() {
        statusItem?.isVisible = MenuBarSetting.isOn
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Sift")
        let menu = NSMenu()
        menuItems[.search] = menu.addItem(withTitle: "Show Sift", action: #selector(showSearch), keyEquivalent: "")
        menuItems[.clipboard] = menu.addItem(
            withTitle: "Clipboard History", action: #selector(showClipboard), keyEquivalent: ""
        )
        menuItems.values.forEach { $0.target = self }
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Sift", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        return item
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem != menuItems[.clipboard] || ClipboardSetting.isOn
    }
}
