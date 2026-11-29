import AppKit
import Foundation

@MainActor
final class ClipboardMonitor {
    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let pasteboard: NSPasteboard
    private let store: ClipboardStore
    private let settings: AppSettings

    private var timer: Timer?
    private var lastObservedChangeCount: Int
    private var ignoredChangeCount: Int?

    init(
        store: ClipboardStore,
        settings: AppSettings,
        pasteboard: NSPasteboard = .general
    ) {
        self.store = store
        self.settings = settings
        self.pasteboard = pasteboard
        self.lastObservedChangeCount = pasteboard.changeCount
    }

    func start() {
        guard timer == nil else { return }
        lastObservedChangeCount = pasteboard.changeCount

        let scheduled = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollPasteboard()
            }
        }
        scheduled.tolerance = 0.1
        RunLoop.main.add(scheduled, forMode: .common)
        timer = scheduled
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func markSelfWrite(changeCount: Int) {
        ignoredChangeCount = changeCount
        lastObservedChangeCount = changeCount
    }

    func pollPasteboard() {
        let currentChangeCount = pasteboard.changeCount
        guard currentChangeCount != lastObservedChangeCount else {
            return
        }
        lastObservedChangeCount = currentChangeCount

        if let ignoredChangeCount, ignoredChangeCount == currentChangeCount {
            self.ignoredChangeCount = nil
            return
        }

        captureCurrentPasteboard()
    }

    private func captureCurrentPasteboard() {
        if settings.ignorePasswordManagers && containsSensitiveMarkers() {
            return
        }

        let sourceAppName = frontmostSourceAppName()

        // 1. Check file URLs first (Finder also writes filename string & icon TIFF)
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            store.addFiles(urls, sourceAppName: sourceAppName)
            return
        }

        // 2. Check images (PNG or TIFF)
        if let imagePayload = extractImagePayload() {
            store.addImage(
                pngData: imagePayload.pngData,
                width: imagePayload.width,
                height: imagePayload.height,
                sourceAppName: sourceAppName
            )
            return
        }

        // 3. Check plain text
        if let text = pasteboard.string(forType: .string) {
            store.addText(text, sourceAppName: sourceAppName)
        }
    }

    private func containsSensitiveMarkers() -> Bool {
        if let topLevelTypes = pasteboard.types {
            if topLevelTypes.contains(Self.concealedType) || topLevelTypes.contains(Self.transientType) {
                return true
            }
        }

        if let items = pasteboard.pasteboardItems {
            for item in items {
                let types = item.types
                if types.contains(Self.concealedType) || types.contains(Self.transientType) {
                    return true
                }
            }
        }

        return false
    }

    private func extractImagePayload() -> (pngData: Data, width: Int, height: Int)? {
        // Prefer PNG directly if present
        if let pngData = pasteboard.data(forType: .png) {
            guard pngData.count <= ClipboardStore.maxImageBytes else {
                return nil
            }
            if let rep = NSBitmapImageRep(data: pngData) {
                return (pngData, rep.pixelsWide, rep.pixelsHigh)
            }
            if let image = NSImage(data: pngData),
               let converted = pngRepresentation(of: image) {
                return converted
            }
        }

        // Fallback to TIFF
        if let tiffData = pasteboard.data(forType: .tiff) {
            // Avoid decoding excessively huge raw TIFF buffers
            guard tiffData.count <= ClipboardStore.maxImageBytes * 4 else {
                return nil
            }
            if let rep = NSBitmapImageRep(data: tiffData),
               let pngData = rep.representation(using: .png, properties: [:]) {
                guard pngData.count <= ClipboardStore.maxImageBytes else {
                    return nil
                }
                return (pngData, rep.pixelsWide, rep.pixelsHigh)
            }
            if let image = NSImage(data: tiffData),
               let converted = pngRepresentation(of: image) {
                return converted
            }
        }

        return nil
    }

    private func pngRepresentation(of image: NSImage) -> (pngData: Data, width: Int, height: Int)? {
        guard let tiffData = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiffData),
              let pngData = rep.representation(using: .png, properties: [:]),
              pngData.count <= ClipboardStore.maxImageBytes else {
            return nil
        }
        return (pngData, rep.pixelsWide, rep.pixelsHigh)
    }

    private func frontmostSourceAppName() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return nil
        }
        if app.bundleIdentifier == Bundle.main.bundleIdentifier {
            return nil
        }
        return app.localizedName
    }
}
