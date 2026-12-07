import AppKit
import CoreGraphics
import XCTest
@testable import Pouch

@MainActor
final class SnippingTests: XCTestCase {
    private var tempDir: URL!
    private var defaults: UserDefaults!
    private var defaultsSuiteName: String!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PouchSnipTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        defaultsSuiteName = "PouchSnipTests-\(UUID().uuidString)"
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

    private func makeTestCGImage(width: Int = 100, height: Int = 80) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    func testSnipImageIsMemoryOnlyAndClearedOnRelaunch() throws {
        let settings = AppSettings(defaults: defaults)
        let cgImage = try makeTestCGImage(width: 120, height: 80)

        do {
            let store = ClipboardStore(baseDirectoryURL: tempDir) { settings.historyLimit }
            let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: pasteboard)

            // Normal persisted item
            store.addText("keep-me", sourceAppName: "Notes")

            // Snip written to pasteboard without custom pasteboard types
            let changeCount = try XCTUnwrap(
                SnipImageHelper.writeToPasteboard(cgImage, scale: 2.0, pasteboard: pasteboard)
            )
            monitor.markSnipWrite(changeCount: changeCount)
            monitor.pollPasteboard()

            XCTAssertEqual(store.items.count, 2)
            let snipItem = try XCTUnwrap(store.items.first(where: { $0.type == .image }))
            XCTAssertFalse(snipItem.persistToDisk)
            XCTAssertNil(snipItem.imagePath)
            XCTAssertNotNil(snipItem.inMemoryImageData)
            XCTAssertNotNil(store.imageData(for: snipItem))

            // Verify zero files were written into images/ directory
            let imageFiles = try FileManager.default.contentsOfDirectory(
                at: store.imagesDirectoryURL,
                includingPropertiesForKeys: nil
            )
            XCTAssertTrue(imageFiles.isEmpty)

            // Verify snip can be pinned in-memory during session without writing to disk
            store.togglePin(for: snipItem.id)
            XCTAssertTrue(store.items.first(where: { $0.id == snipItem.id })?.isPinned == true)
            let imageFilesAfterPin = try FileManager.default.contentsOfDirectory(
                at: store.imagesDirectoryURL,
                includingPropertiesForKeys: nil
            )
            XCTAssertTrue(imageFilesAfterPin.isEmpty)
        }

        // Simulate app relaunch
        let reloadedStore = ClipboardStore(baseDirectoryURL: tempDir) { settings.historyLimit }
        XCTAssertEqual(reloadedStore.items.count, 1)
        XCTAssertEqual(reloadedStore.items.first?.text, "keep-me")
    }

    func testFreeformCropMakesOutsidePixelsTransparent() throws {
        let cgImage = try makeTestCGImage(width: 100, height: 100)
        let triangle = [
            CGPoint(x: 50, y: 10),
            CGPoint(x: 90, y: 90),
            CGPoint(x: 10, y: 90)
        ]

        let cropped = try XCTUnwrap(
            SnipImageHelper.cropFreeform(
                cgImage,
                points: triangle,
                in: CGRect(x: 0, y: 0, width: 100, height: 100)
            )
        )

        let rep = NSBitmapImageRep(cgImage: cropped)
        // Top-left corner of bounding box is outside the triangle -> transparent (alpha == 0)
        let cornerColor = try XCTUnwrap(rep.colorAt(x: 1, y: 1))
        XCTAssertEqual(cornerColor.alphaComponent, 0, accuracy: 0.01)

        // Center bottom inside triangle -> opaque
        let insideColor = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh - 10))
        XCTAssertGreaterThan(insideColor.alphaComponent, 0.9)
    }

    func testEditorStrokesEraserCropUndoAndRedo() throws {
        let cgImage = try makeTestCGImage(width: 200, height: 160)
        let model = SnipEditorViewModel(cgImage: cgImage, backingScaleFactor: 2.0)

        XCTAssertFalse(model.hasUnsavedEdits)
        XCTAssertFalse(model.canUndo)

        // Draw pen stroke
        model.selectTool(.pen)
        model.beginStroke(at: CGPoint(x: 10, y: 10))
        model.appendStrokePoint(CGPoint(x: 40, y: 40))
        model.finishStroke()

        XCTAssertEqual(model.strokes.count, 1)
        XCTAssertTrue(model.hasUnsavedEdits)
        XCTAssertTrue(model.canUndo)

        // Erase near the stroke
        model.selectTool(.eraser)
        model.eraseStrokes(near: CGPoint(x: 25, y: 25))
        XCTAssertTrue(model.strokes.isEmpty)

        // Undo eraser restores stroke
        model.undo()
        XCTAssertEqual(model.strokes.count, 1)

        // Crop image
        model.selectTool(.crop)
        model.cropRect = CGRect(x: 10, y: 10, width: 50, height: 40)
        model.applyCrop()
        XCTAssertEqual(model.cgImage.width, 100)
        XCTAssertEqual(model.cgImage.height, 80)

        // Undo crop restores original dimensions
        model.undo()
        XCTAssertEqual(model.cgImage.width, 200)
        XCTAssertEqual(model.cgImage.height, 160)

        // Redo crop re-applies crop
        model.redo()
        XCTAssertEqual(model.cgImage.width, 100)
        XCTAssertEqual(model.cgImage.height, 80)

        let rendered = try XCTUnwrap(model.renderEditedImage())
        XCTAssertEqual(rendered.width, 100)
        XCTAssertEqual(rendered.height, 80)
    }
}
