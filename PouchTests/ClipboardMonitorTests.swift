import AppKit
import XCTest
@testable import Pouch

@MainActor
final class ClipboardMonitorTests: XCTestCase {
    private var tempDir: URL!
    private var defaults: UserDefaults!
    private var defaultsSuiteName: String!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PouchMonitorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        defaultsSuiteName = "PouchMonitorTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)
        pasteboard = NSPasteboard.withUniqueName()
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        if let defaultsSuiteName {
            UserDefaults.standard.removePersistentDomain(forName: defaultsSuiteName)
        }
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try await super.tearDown()
    }

    func testSkipsPasswordManagerConcealedAndTransientItems() {
        let settings = AppSettings(defaults: defaults)
        let store = ClipboardStore(baseDirectoryURL: tempDir) { settings.historyLimit }
        let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: pasteboard)

        pasteboard.clearContents()
        let concealedItem = NSPasteboardItem()
        concealedItem.setString("super-secret-password", forType: .string)
        concealedItem.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pasteboard.writeObjects([concealedItem])
        monitor.pollPasteboard()
        XCTAssertTrue(store.items.isEmpty)

        pasteboard.clearContents()
        let transientItem = NSPasteboardItem()
        transientItem.setString("ephemeral-secret", forType: .string)
        transientItem.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.writeObjects([transientItem])
        monitor.pollPasteboard()
        XCTAssertTrue(store.items.isEmpty)

        pasteboard.clearContents()
        pasteboard.setString("regular copied text", forType: .string)
        monitor.pollPasteboard()
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.text, "regular copied text")
    }

    func testIgnoresSelfWriteChangeCount() {
        let settings = AppSettings(defaults: defaults)
        let store = ClipboardStore(baseDirectoryURL: tempDir) { settings.historyLimit }
        let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString("pasted back by pouch", forType: .string)
        monitor.markSelfWrite(changeCount: pasteboard.changeCount)
        monitor.pollPasteboard()

        XCTAssertTrue(store.items.isEmpty)
    }

    func testCapturesFileURLBeforePlainTextOrIcon() throws {
        let settings = AppSettings(defaults: defaults)
        let store = ClipboardStore(baseDirectoryURL: tempDir) { settings.historyLimit }
        let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: pasteboard)

        let fileURL = tempDir.appendingPathComponent("sample.txt")
        try Data("hello".utf8).write(to: fileURL)

        pasteboard.clearContents()
        pasteboard.writeObjects([fileURL as NSURL])
        monitor.pollPasteboard()

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.type, .file)
        XCTAssertEqual(store.items.first?.fileURLs, [fileURL.path])
    }

    func testCapturesTIFFImageAsPNGAndSkipsWhitespaceText() throws {
        let settings = AppSettings(defaults: defaults)
        let store = ClipboardStore(baseDirectoryURL: tempDir) { settings.historyLimit }
        let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString("   \n\t ", forType: .string)
        monitor.pollPasteboard()
        XCTAssertTrue(store.items.isEmpty)

        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 16,
                pixelsHigh: 12,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        let tiffData = try XCTUnwrap(rep.tiffRepresentation)
        pasteboard.clearContents()
        pasteboard.setData(tiffData, forType: .tiff)
        monitor.pollPasteboard()

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.type, .image)
        XCTAssertEqual(store.items.first?.imageWidth, 16)
        XCTAssertEqual(store.items.first?.imageHeight, 12)
    }
}
