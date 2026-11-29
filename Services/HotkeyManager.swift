import AppKit
import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let togglePopup = Self(
        "togglePopup",
        initial: Shortcut(.v, modifiers: [.command, .shift])
    )
}

@MainActor
final class HotkeyManager {
    private let settings: AppSettings
    private let onTrigger: () -> Void

    private var listenerTask: Task<Void, Never>?
    private var appActivationObserver: NSObjectProtocol?

    init(settings: AppSettings, onTrigger: @escaping () -> Void) {
        self.settings = settings
        self.onTrigger = onTrigger
    }

    func start() {
        guard listenerTask == nil else { return }

        listenerTask = Task { @MainActor [weak self] in
            for await _ in KeyboardShortcuts.events(.keyDown, for: .togglePopup) {
                guard let self, !Task.isCancelled else { break }
                if !self.isFrontmostAppExcluded() {
                    self.onTrigger()
                }
            }
        }

        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                self?.updateShortcutAvailability(frontmostApp: app)
            }
        }

        updateShortcutAvailability(frontmostApp: NSWorkspace.shared.frontmostApplication)
    }

    func stop() {
        listenerTask?.cancel()
        listenerTask = nil

        if let observer = appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            appActivationObserver = nil
        }
    }

    func refreshExcludedApps() {
        updateShortcutAvailability(frontmostApp: NSWorkspace.shared.frontmostApplication)
    }

    private func isFrontmostAppExcluded(frontmostApp: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) -> Bool {
        guard let bundleID = frontmostApp?.bundleIdentifier else {
            return false
        }
        return settings.excludedBundleIDs.contains {
            $0.caseInsensitiveCompare(bundleID) == .orderedSame
        }
    }

    private func updateShortcutAvailability(frontmostApp: NSRunningApplication?) {
        if isFrontmostAppExcluded(frontmostApp: frontmostApp) {
            KeyboardShortcuts.disable(.togglePopup)
        } else {
            KeyboardShortcuts.enable(.togglePopup)
        }
    }
}
