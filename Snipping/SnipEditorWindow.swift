import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SnipEditorWindowController: NSObject, NSWindowDelegate {
    private let model: SnipEditorViewModel
    private let monitor: ClipboardMonitor
    private let onClose: (SnipEditorWindowController) -> Void

    private var window: NSWindow?
    private var feedbackTask: Task<Void, Never>?

    init(
        cgImage: CGImage,
        backingScaleFactor: CGFloat,
        monitor: ClipboardMonitor,
        onClose: @escaping (SnipEditorWindowController) -> Void
    ) {
        self.model = SnipEditorViewModel(cgImage: cgImage, backingScaleFactor: backingScaleFactor)
        self.monitor = monitor
        self.onClose = onClose
        super.init()
    }

    func show() {
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }

        let editorView = SnipEditorView(
            model: model,
            onCopy: { [weak self] in
                self?.copyToClipboard()
            },
            onSave: { [weak self] in
                _ = self?.saveToFile()
            }
        )

        let hosting = NSHostingController(rootView: editorView)
        let imageSize = model.imagePointSize
        let initialWidth = min(max(760, imageSize.width + 80), 1100)
        let initialHeight = min(max(520, imageSize.height + 110), 800)

        let win = NSWindow(contentViewController: hosting)
        win.title = "Pouch Snip & Sketch"
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.setContentSize(NSSize(width: initialWidth, height: initialHeight))
        win.center()
        win.delegate = self
        win.isReleasedWhenClosed = false

        NSApp.activate()
        win.makeKeyAndOrderFront(nil)
        window = win
    }

    func copyToClipboard() {
        guard let rendered = model.renderEditedImage(),
              let changeCount = SnipImageHelper.writeToPasteboard(
                  rendered,
                  scale: model.backingScaleFactor
              ) else {
            return
        }

        monitor.markSnipWrite(changeCount: changeCount)
        monitor.pollPasteboard()

        feedbackTask?.cancel()
        model.copiedFeedbackVisible = true
        feedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled else { return }
            self.model.copiedFeedbackVisible = false
        }
    }

    @discardableResult
    func saveToFile() -> Bool {
        guard let window, let rendered = model.renderEditedImage() else {
            return false
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = Self.defaultFilename()

        let formatPopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 120, height: 26), pullsDown: false)
        formatPopup.addItems(withTitles: ["PNG", "JPEG"])
        formatPopup.selectItem(at: 0)

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 34))
        let label = NSTextField(labelWithString: "Format:")
        label.frame = NSRect(x: 8, y: 8, width: 55, height: 18)
        formatPopup.frame = NSRect(x: 68, y: 4, width: 120, height: 26)
        accessory.addSubview(label)
        accessory.addSubview(formatPopup)
        panel.accessoryView = accessory

        let response = panel.runModal()
        guard response == .OK, var url = panel.url else {
            return false
        }

        let useJPEG = formatPopup.indexOfSelectedItem == 1 || url.pathExtension.lowercased() == "jpg" || url.pathExtension.lowercased() == "jpeg"
        let expectedExt = useJPEG ? "jpg" : "png"
        if url.pathExtension.lowercased() != expectedExt && !(useJPEG && url.pathExtension.lowercased() == "jpeg") {
            url = url.deletingPathExtension().appendingPathExtension(expectedExt)
        }

        let fileType: NSBitmapImageRep.FileType = useJPEG ? .jpeg : .png
        guard let data = model.encodedData(for: rendered, fileType: fileType) else {
            return false
        }

        do {
            try data.write(to: url, options: .atomic)
            model.markSaved()
            return true
        } catch {
            let alert = NSAlert(error: error)
            alert.beginSheetModal(for: window)
            return false
        }
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.hasUnsavedEdits else {
            return true
        }

        let alert = NSAlert()
        alert.messageText = "Do you want to save changes to your snip?"
        alert.informativeText = "Your markup or crop edits haven't been saved to a file."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            return saveToFile()
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        feedbackTask?.cancel()
        feedbackTask = nil
        window = nil
        onClose(self)
    }

    private static func defaultFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Pouch Snip \(formatter.string(from: Date())).png"
    }
}
