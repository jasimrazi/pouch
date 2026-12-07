import AppKit
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    private let settings = AppSettings.shared
    private lazy var store = ClipboardStore(historyLimitProvider: { [weak self] in
        self?.settings.historyLimit ?? 25
    })
    private lazy var monitor = ClipboardMonitor(store: store, settings: settings)
    private lazy var pasteService = PasteService(store: store, monitor: monitor, settings: settings)
    private lazy var popupController = PopupPanelController(store: store, pasteService: pasteService)
    private lazy var snipCoordinator = SnipCoordinator(monitor: monitor)
    private lazy var hotkeyManager = HotkeyManager(
        settings: settings,
        onTriggerPopup: { [weak self] in
            self?.popupController.toggle()
        },
        onTriggerSnip: { [weak self] in
            self?.popupController.close()
            self?.snipCoordinator.toggleSnip()
        }
    )

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }

        settings.onHistoryLimitChanged = { [weak self] _ in
            self?.store.enforceHistoryLimit()
        }
        settings.onExcludedBundleIDsChanged = { [weak self] _ in
            self?.hotkeyManager.refreshExcludedApps()
        }

        setupMenuBarItem()
        monitor.start()
        hotkeyManager.start()
        pasteService.promptAccessibilityOnFirstLaunchIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        hotkeyManager.stop()
    }

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Pouch")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()

        let openItem = NSMenuItem(
            title: "Open Clipboard History",
            action: #selector(openClipboardHistory),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let snipItem = NSMenuItem(
            title: "New Snip (Cmd+Shift+S)",
            action: #selector(startNewSnip),
            keyEquivalent: ""
        )
        snipItem.target = self
        menu.addItem(snipItem)

        let clearItem = NSMenuItem(
            title: "Clear History",
            action: #selector(clearHistory),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings...",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    @objc private func openClipboardHistory() {
        popupController.show()
    }

    @objc private func startNewSnip() {
        popupController.close()
        // Wait briefly so the menu bar popup finishes dismissing before freezing the display.
        snipCoordinator.startSnip(delayMilliseconds: 150)
    }

    @objc private func clearHistory() {
        popupController.clearUnpinned()
    }

    @objc private func openSettings() {
        popupController.close()

        if let settingsWindow {
            NSApp.activate()
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsView(
            settings: settings,
            pasteService: pasteService,
            hotkeyManager: hotkeyManager
        )
        let hostingController = NSHostingController(rootView: view)

        let window = NSWindow(contentViewController: hostingController)
        window.title = "Pouch Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
