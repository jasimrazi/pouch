import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation
import SwiftUI

@MainActor
final class PasteService {
    private let store: ClipboardStore
    private let monitor: ClipboardMonitor
    private let settings: AppSettings
    private let noticeHUD = PasteNoticeHUD()

    init(store: ClipboardStore, monitor: ClipboardMonitor, settings: AppSettings) {
        self.store = store
        self.monitor = monitor
        self.settings = settings
    }

    var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    func promptAccessibilityOnFirstLaunchIfNeeded() {
        guard !settings.hasPromptedAccessibility else { return }
        settings.hasPromptedAccessibility = true

        guard !AXIsProcessTrusted() else { return }
        // Use the underlying CFString key directly to avoid Swift 6 concurrency warning on the imported C var.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func requestAccessibilityAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openAccessibilitySettings()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func paste(
        item: ClipboardItem,
        targetApp: NSRunningApplication?,
        closePopup: () -> Void
    ) {
        guard writeItemToPasteboard(item) else {
            closePopup()
            return
        }

        closePopup()

        if let targetApp, targetApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            targetApp.activate()
        }

        guard AXIsProcessTrusted() else {
            noticeHUD.show(message: "Copied. Press Cmd+V to paste")
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            Self.postSyntheticPaste()
        }
    }

    @discardableResult
    private func writeItemToPasteboard(_ item: ClipboardItem) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        let success: Bool
        switch item.type {
        case .text:
            guard let text = item.text else { return false }
            success = pasteboard.setString(text, forType: .string)

        case .image:
            guard let pngData = store.imageData(for: item) else { return false }
            let pbItem = NSPasteboardItem()
            pbItem.setData(pngData, forType: .png)
            if let image = NSImage(data: pngData), let tiffData = image.tiffRepresentation {
                pbItem.setData(tiffData, forType: .tiff)
            }
            success = pasteboard.writeObjects([pbItem])

        case .file:
            let urls = item.fileURLObjects.map { $0 as NSURL }
            guard !urls.isEmpty else { return false }
            success = pasteboard.writeObjects(urls)
        }

        if success {
            monitor.markSelfWrite(changeCount: pasteboard.changeCount)
        }
        return success
    }

    private static func postSyntheticPaste() {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let vKeyCode = CGKeyCode(kVK_ANSI_V)

        guard
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}

@MainActor
private final class PasteNoticeHUD {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    func show(message: String) {
        dismissTask?.cancel()
        panel?.orderOut(nil)

        let view = HStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 13, weight: .semibold))
            Text(message)
                .font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )

        let hosting = NSHostingView(rootView: view)
        let fittingSize = hosting.fittingSize

        let hudPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        hudPanel.level = .floating
        hudPanel.ignoresMouseEvents = true
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hudPanel.contentView = hosting

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let x = visible.midX - fittingSize.width / 2
            let y = visible.minY + 60
            hudPanel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        hudPanel.orderFrontRegardless()
        panel = hudPanel

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
            self?.panel = nil
        }
    }
}
