import AppKit
import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let togglePopup = Self(
        "togglePopup",
        initial: Shortcut(.v, modifiers: [.command, .shift])
    )

    static let takeSnip = Self(
        "takeSnip",
        initial: Shortcut(.s, modifiers: [.command, .shift])
    )
}

@MainActor
final class HotkeyManager {
    private let settings: AppSettings
    private let onTriggerPopup: () -> Void
    private let onTriggerSnip: () -> Void

    private var popupListenerTask: Task<Void, Never>?
    private var snipListenerTask: Task<Void, Never>?
    private var appActivationObserver: NSObjectProtocol?

    init(
        settings: AppSettings,
        onTriggerPopup: @escaping () -> Void,
        onTriggerSnip: @escaping () -> Void
    ) {
        self.settings = settings
        self.onTriggerPopup = onTriggerPopup
        self.onTriggerSnip = onTriggerSnip
    }

    func start() {
        if popupListenerTask == nil {
            popupListenerTask = Task { @MainActor [weak self] in
                for await _ in KeyboardShortcuts.events(.keyDown, for: .togglePopup) {
                    guard let self, !Task.isCancelled else { break }
                    if !self.isFrontmostAppExcluded() {
                        self.onTriggerPopup()
                    }
                }
            }
        }

        if snipListenerTask == nil {
            snipListenerTask = Task { @MainActor [weak self] in
                for await _ in KeyboardShortcuts.events(.keyDown, for: .takeSnip) {
                    guard let self, !Task.isCancelled else { break }
                    if !self.isFrontmostAppExcluded() {
                        self.onTriggerSnip()
                    }
                }
            }
        }

        if appActivationObserver == nil {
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
        }

        updateShortcutAvailability(frontmostApp: NSWorkspace.shared.frontmostApplication)
    }

    func stop() {
        popupListenerTask?.cancel()
        popupListenerTask = nil
        snipListenerTask?.cancel()
        snipListenerTask = nil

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
            KeyboardShortcuts.disable(.togglePopup, .takeSnip)
        } else {
            KeyboardShortcuts.enable(.togglePopup, .takeSnip)
        }
    }
}
