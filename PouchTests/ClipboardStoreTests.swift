import AppKit
import XCTest
@testable import Pouch

@MainActor
final class ClipboardStoreTests: XCTestCase {
    private var tempDir: URL!
    private var historyLimit = 25

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PouchTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        historyLimit = 25
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try await super.tearDown()
    }

    private func makeStore() -> ClipboardStore {
        ClipboardStore(baseDirectoryURL: tempDir) { [weak self] in
            self?.historyLimit ?? 25
        }
    }

    private func makePNGData(width: Int = 10, height: Int = 10) throws -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        let unwrappedRep = try XCTUnwrap(rep)
        let data = try XCTUnwrap(unwrappedRep.representation(using: .png, properties: [:]))
        return data
    }

    func testIgnoresEmptyAndWhitespaceOnlyText() {
        let store = makeStore()
        store.addText("", sourceAppName: "Notes")
        store.addText("   \n\t  ", sourceAppName: "Notes")
        XCTAssertTrue(store.items.isEmpty)

        store.addText("  valid text  ", sourceAppName: "Notes")
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.text, "  valid text  ")
    }

    func testDeduplicationMovesMatchingItemToTop() {
        let store = makeStore()
        let t0 = Date(timeIntervalSince1970: 1000)
        let t1 = Date(timeIntervalSince1970: 2000)
        let t2 = Date(timeIntervalSince1970: 3000)

        store.addText("first", sourceAppName: "Safari", timestamp: t0)
        store.addText("second", sourceAppName: "Safari", timestamp: t1)
        XCTAssertEqual(store.items.map(\.text), ["second", "first"])

        store.addText("first", sourceAppName: "Notes", timestamp: t2)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.map(\.text), ["first", "second"])
        XCTAssertEqual(store.items.first?.sourceAppName, "Notes")
    }

    func testTwentySixthUnpinnedItemEvictsOldestUnpinnedAndPreservesPinned() {
        let store = makeStore()

        store.addText("pinned-item", sourceAppName: "Notes", timestamp: Date(timeIntervalSince1970: 100))
        let pinnedID = try! XCTUnwrap(store.items.first?.id)
        store.togglePin(for: pinnedID)

        for i in 1...26 {
            store.addText(
                "item-\(i)",
                sourceAppName: "Safari",
                timestamp: Date(timeIntervalSince1970: Double(1000 + i))
            )
        }

        // 1 pinned + 25 unpinned = 26 total
        XCTAssertEqual(store.items.count, 26)
        XCTAssertEqual(store.items.first?.text, "pinned-item")
        XCTAssertTrue(store.items.first?.isPinned == true)

        let unpinnedTexts = store.items.filter { !$0.isPinned }.compactMap(\.text)
        XCTAssertEqual(unpinnedTexts.count, 25)
        XCTAssertFalse(unpinnedTexts.contains("item-1"))
        XCTAssertEqual(unpinnedTexts.first, "item-26")
        XCTAssertEqual(unpinnedTexts.last, "item-2")
    }

    func testClearUnpinnedKeepsPinnedItems() {
        let store = makeStore()
        store.addText("keep-me", sourceAppName: "Safari", timestamp: Date(timeIntervalSince1970: 100))
        let pinnedID = try! XCTUnwrap(store.items.first?.id)
        store.togglePin(for: pinnedID)

        store.addText("remove-me", sourceAppName: "Safari", timestamp: Date(timeIntervalSince1970: 200))
        store.clearUnpinned()

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.text, "keep-me")
    }

    func testPersistenceAcrossRelaunchWithImagesAndPins() throws {
        let pngData = try makePNGData(width: 24, height: 16)
        do {
            let store = makeStore()
            store.addText("persisted text", sourceAppName: "TextEdit", timestamp: Date(timeIntervalSince1970: 100))
            let textID = try XCTUnwrap(store.items.first?.id)
            store.togglePin(for: textID)

            store.addImage(pngData: pngData, width: 24, height: 16, sourceAppName: "Preview", timestamp: Date(timeIntervalSince1970: 200))
            store.addFiles([URL(fileURLWithPath: "/tmp/example.txt")], sourceAppName: "Finder", timestamp: Date(timeIntervalSince1970: 300))
        }

        let reloaded = makeStore()
        XCTAssertEqual(reloaded.items.count, 3)
        XCTAssertEqual(reloaded.items[0].type, .text)
        XCTAssertTrue(reloaded.items[0].isPinned)
        XCTAssertEqual(reloaded.items[1].type, .file)
        XCTAssertEqual(reloaded.items[2].type, .image)
        XCTAssertEqual(reloaded.items[2].imageWidth, 24)
        XCTAssertEqual(reloaded.items[2].imageHeight, 16)
        XCTAssertEqual(reloaded.imageData(for: reloaded.items[2]), pngData)
    }

    func testImageSizeCapSkipsOversizedImages() {
        let store = makeStore()
        let oversized = Data(repeating: 0xAB, count: ClipboardStore.maxImageBytes + 1)
        store.addImage(pngData: oversized, width: 5000, height: 5000, sourceAppName: "Preview")
        XCTAssertTrue(store.items.isEmpty)
    }

    func testSearchFiltersTextAndFileItems() throws {
        let store = makeStore()
        let pngData = try makePNGData()
        store.addText("Hello SwiftUI world", sourceAppName: "Notes", timestamp: Date(timeIntervalSince1970: 100))
        store.addText("Another clipboard entry", sourceAppName: "Safari", timestamp: Date(timeIntervalSince1970: 200))
        store.addImage(pngData: pngData, width: 10, height: 10, sourceAppName: "Preview", timestamp: Date(timeIntervalSince1970: 300))
        store.addFiles([URL(fileURLWithPath: "/Users/test/swift-notes.md")], sourceAppName: "Finder", timestamp: Date(timeIntervalSince1970: 400))

        let matches = store.filteredItems(matching: "swift")
        XCTAssertEqual(matches.count, 2)
    }
}
