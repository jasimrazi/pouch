import AppKit
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class PopupPanelController {
    static let panelSize = NSSize(width: 360, height: 480)

    let store: ClipboardStore
    private let pasteService: PasteService

    var searchQuery: String = ""
    var selectedItemID: UUID?
    private(set) var isVisible: Bool = false
    private(set) var isAccessibilityGranted: Bool = false

    private var panel: PopupPanel?
    private var previousApp: NSRunningApplication?
    private var globalMouseMonitor: Any?
    private var resignKeyObserver: NSObjectProtocol?
    private var appSwitchObserver: NSObjectProtocol?

    init(store: ClipboardStore, pasteService: PasteService) {
        self.store = store
        self.pasteService = pasteService
    }

    var displayedItems: [ClipboardItem] {
        store.filteredItems(matching: searchQuery)
    }

    func toggle() {
        if isVisible {
            close()
        } else {
            show()
        }
    }

    func show() {
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = frontmost
        }

        searchQuery = ""
        selectedItemID = store.items.first?.id
        isAccessibilityGranted = pasteService.isAccessibilityGranted

        let panel = ensurePanel()
        positionPanelNearCursor(panel)

        panel.makeKeyAndOrderFront(nil)
        isVisible = true
        installDismissMonitors(for: panel)
    }

    func close() {
        removeDismissMonitors()
        panel?.orderOut(nil)
        isVisible = false
        searchQuery = ""
    }

    func pasteItem(_ item: ClipboardItem) {
        let targetApp = previousApp
        pasteService.paste(item: item, targetApp: targetApp) { [weak self] in
            self?.close()
        }
    }

    func togglePin(for id: UUID) {
        store.togglePin(for: id)
        ensureValidSelection()
    }

    func deleteItem(id: UUID) {
        let currentItems = displayedItems
        let currentIndex = currentItems.firstIndex(where: { $0.id == id })

        store.deleteItem(id: id)

        let updatedItems = displayedItems
        if let currentIndex, !updatedItems.isEmpty {
            let nextIndex = min(currentIndex, updatedItems.count - 1)
            selectedItemID = updatedItems[nextIndex].id
        } else {
            selectedItemID = updatedItems.first?.id
        }
    }

    func clearUnpinned() {
        store.clearUnpinned()
        ensureValidSelection()
    }

    func clearSearch() {
        searchQuery = ""
        selectedItemID = displayedItems.first?.id
    }

    func requestAccessibilityAccess() {
        close()
        pasteService.requestAccessibilityAccess()
    }

    // MARK: - Keyboard Handling

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        switch event.keyCode {
        case 53: // Escape
            close()
            return true

        case 126: // Up arrow
            moveSelection(delta: -1)
            return true

        case 125: // Down arrow
            moveSelection(delta: 1)
            return true

        case 36, 76: // Return / Keypad Enter
            pasteSelectedItem()
            return true

        case 51: // Backspace / Delete
            if !searchQuery.isEmpty && !modifiers.contains(.command) {
                searchQuery.removeLast()
                ensureValidSelection(preferFirst: true)
            } else {
                deleteSelectedItem()
            }
            return true

        case 117: // Forward Delete
            deleteSelectedItem()
            return true

        default:
            break
        }

        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "p" {
            togglePinSelectedItem()
            return true
        }

        let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
        guard modifiers.intersection(disallowedModifiers).isEmpty,
              let characters = event.characters,
              !characters.isEmpty else {
            return false
        }

        let printable = String(characters.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) &&
            !(0xF700...0xF8FF).contains(scalar.value)
        })

        guard !printable.isEmpty else {
            return false
        }

        if searchQuery.isEmpty && printable.trimmingCharacters(in: .whitespaces).isEmpty {
            return false
        }

        searchQuery.append(printable)
        selectedItemID = displayedItems.first?.id
        return true
    }

    private func moveSelection(delta: Int) {
        let items = displayedItems
        guard !items.isEmpty else {
            selectedItemID = nil
            return
        }

        guard let selectedItemID,
              let currentIndex = items.firstIndex(where: { $0.id == selectedItemID }) else {
            self.selectedItemID = delta >= 0 ? items.first?.id : items.last?.id
            return
        }

        let nextIndex = min(max(currentIndex + delta, 0), items.count - 1)
        self.selectedItemID = items[nextIndex].id
    }

    private func pasteSelectedItem() {
        let items = displayedItems
        guard let target = items.first(where: { $0.id == selectedItemID }) ?? items.first else {
            return
        }
        pasteItem(target)
    }

    private func togglePinSelectedItem() {
        let items = displayedItems
        guard let target = items.first(where: { $0.id == selectedItemID }) ?? items.first else {
            return
        }
        togglePin(for: target.id)
    }

    private func deleteSelectedItem() {
        let items = displayedItems
        guard let target = items.first(where: { $0.id == selectedItemID }) ?? items.first else {
            return
        }
        deleteItem(id: target.id)
    }

    private func ensureValidSelection(preferFirst: Bool = false) {
        let items = displayedItems
        if preferFirst {
            selectedItemID = items.first?.id
            return
        }
        if let selectedItemID, items.contains(where: { $0.id == selectedItemID }) {
            return
        }
        selectedItemID = items.first?.id
    }

    // MARK: - Panel Setup & Positioning

    private func ensurePanel() -> PopupPanel {
        if let panel {
            return panel
        }

        let initialRect = NSRect(origin: .zero, size: Self.panelSize)
        let newPanel = PopupPanel(contentRect: initialRect)
        newPanel.onKeyEvent = { [weak self] event in
            self?.handleKeyEvent(event) ?? false
        }

        let rootView = PopupView(controller: self)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: Self.panelSize)
        newPanel.contentView = hostingView

        panel = newPanel
        return newPanel
    }

    private func positionPanelNearCursor(_ panel: PopupPanel) {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main

        let size = Self.panelSize
        panel.setContentSize(size)

        guard let visibleFrame = screen?.visibleFrame else {
            panel.setFrameOrigin(NSPoint(x: mouseLocation.x, y: mouseLocation.y - size.height))
            return
        }

        let margin: CGFloat = 8
        let desiredX = mouseLocation.x + 8
        let desiredY = mouseLocation.y - size.height - 8

        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - size.width - margin)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - size.height - margin)

        let clampedX = min(max(desiredX, minX), maxX)
        let clampedY = min(max(desiredY, minY), maxY)

        panel.setFrameOrigin(NSPoint(x: clampedX, y: clampedY))
    }

    // MARK: - Auto-Dismiss Monitors

    private func installDismissMonitors(for panel: PopupPanel) {
        removeDismissMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel, self.isVisible else { return }
                if !panel.frame.contains(NSEvent.mouseLocation) {
                    self.close()
                }
            }
        }

        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.close()
            }
        }

        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.close()
            }
        }
    }

    private func removeDismissMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
            self.resignKeyObserver = nil
        }
        if let appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver)
            self.appSwitchObserver = nil
        }
    }
}
