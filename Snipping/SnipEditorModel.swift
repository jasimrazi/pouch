import AppKit
import CoreGraphics
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

enum SnipEditorTool: String, CaseIterable, Identifiable {
    case pen
    case pencil
    case highlighter
    case eraser
    case crop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: return "Ballpoint pen"
        case .pencil: return "Pencil"
        case .highlighter: return "Highlighter"
        case .eraser: return "Eraser"
        case .crop: return "Crop"
        }
    }

    var systemImage: String {
        switch self {
        case .pen: return "pencil.tip"
        case .pencil: return "pencil"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .crop: return "crop"
        }
    }

    var supportsColorAndSize: Bool {
        switch self {
        case .pen, .pencil, .highlighter: return true
        case .eraser, .crop: return false
        }
    }
}

struct SnipStroke: Identifiable, Equatable {
    let id: UUID
    let tool: SnipEditorTool
    var points: [CGPoint]
    let color: NSColor
    let lineWidth: CGFloat

    init(
        id: UUID = UUID(),
        tool: SnipEditorTool,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat
    ) {
        self.id = id
        self.tool = tool
        self.points = points
        self.color = color
        self.lineWidth = lineWidth
    }

    var opacity: CGFloat {
        switch tool {
        case .pen: return 1.0
        case .pencil: return 0.78
        case .highlighter: return 0.36
        case .eraser, .crop: return 1.0
        }
    }
}

private struct EditorSnapshot {
    let cgImage: CGImage
    let strokes: [SnipStroke]
}

@MainActor
@Observable
final class SnipEditorViewModel {
    private(set) var cgImage: CGImage
    let backingScaleFactor: CGFloat
    private(set) var strokes: [SnipStroke] = []
    var activeStroke: SnipStroke?

    var selectedTool: SnipEditorTool = .pen
    var penColor: Color = .red
    var penWidth: CGFloat = 4
    var pencilColor: Color = .black
    var pencilWidth: CGFloat = 2.5
    var highlighterColor: Color = .yellow
    var highlighterWidth: CGFloat = 18

    var zoomScale: CGFloat = 1.0
    var cropRect: CGRect?
    private(set) var hasUnsavedEdits: Bool = false
    var copiedFeedbackVisible: Bool = false

    private var undoStack: [EditorSnapshot] = []
    private var redoStack: [EditorSnapshot] = []

    init(cgImage: CGImage, backingScaleFactor: CGFloat) {
        self.cgImage = cgImage
        self.backingScaleFactor = max(1.0, backingScaleFactor)
    }

    var imagePointSize: CGSize {
        CGSize(
            width: CGFloat(cgImage.width) / backingScaleFactor,
            height: CGFloat(cgImage.height) / backingScaleFactor
        )
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var currentToolColor: Color {
        get {
            switch selectedTool {
            case .pen: return penColor
            case .pencil: return pencilColor
            case .highlighter: return highlighterColor
            case .eraser, .crop: return .clear
            }
        }
        set {
            switch selectedTool {
            case .pen: penColor = newValue
            case .pencil: pencilColor = newValue
            case .highlighter: highlighterColor = newValue
            case .eraser, .crop: break
            }
        }
    }

    var currentToolWidth: CGFloat {
        get {
            switch selectedTool {
            case .pen: return penWidth
            case .pencil: return pencilWidth
            case .highlighter: return highlighterWidth
            case .eraser, .crop: return 10
            }
        }
        set {
            switch selectedTool {
            case .pen: penWidth = newValue
            case .pencil: pencilWidth = newValue
            case .highlighter: highlighterWidth = newValue
            case .eraser, .crop: break
            }
        }
    }

    var widthRange: ClosedRange<CGFloat> {
        switch selectedTool {
        case .pen: return 2...20
        case .pencil: return 1...12
        case .highlighter: return 8...44
        case .eraser, .crop: return 2...20
        }
    }

    func selectTool(_ tool: SnipEditorTool) {
        selectedTool = tool
        if tool == .crop {
            if cropRect == nil {
                cropRect = CGRect(origin: .zero, size: imagePointSize)
            }
        } else {
            cropRect = nil
        }
    }

    func beginStroke(at point: CGPoint) {
        guard selectedTool.supportsColorAndSize else { return }
        activeStroke = SnipStroke(
            tool: selectedTool,
            points: [point],
            color: NSColor(currentToolColor),
            lineWidth: currentToolWidth
        )
    }

    func appendStrokePoint(_ point: CGPoint) {
        guard var stroke = activeStroke else { return }
        if let last = stroke.points.last {
            let dx = point.x - last.x
            let dy = point.y - last.y
            if dx * dx + dy * dy < 1.5 {
                return
            }
        }
        stroke.points.append(point)
        activeStroke = stroke
    }

    func finishStroke() {
        guard let stroke = activeStroke else { return }
        activeStroke = nil
        pushUndoSnapshot()
        strokes.append(stroke)
        hasUnsavedEdits = true
    }

    func eraseStrokes(near point: CGPoint, radius: CGFloat = 12) {
        let hitIndices = strokes.indices.filter { index in
            strokeIntersects(strokes[index], point: point, radius: radius + strokes[index].lineWidth * 0.5)
        }
        guard !hitIndices.isEmpty else { return }
        pushUndoSnapshot()
        for index in hitIndices.reversed() {
            strokes.remove(at: index)
        }
        hasUnsavedEdits = true
    }

    func applyCrop() {
        guard let cropRect else { return }
        let imageBounds = CGRect(origin: .zero, size: imagePointSize)
        let clamped = cropRect.intersection(imageBounds)
        guard !clamped.isNull, clamped.width >= 8, clamped.height >= 8 else {
            self.cropRect = nil
            selectedTool = .pen
            return
        }

        guard let croppedImage = SnipImageHelper.crop(cgImage, pointRect: clamped, in: imageBounds) else {
            self.cropRect = nil
            selectedTool = .pen
            return
        }

        pushUndoSnapshot()

        let dx = clamped.minX
        let dy = clamped.minY
        let newSize = CGSize(
            width: CGFloat(croppedImage.width) / backingScaleFactor,
            height: CGFloat(croppedImage.height) / backingScaleFactor
        )
        let newBounds = CGRect(origin: .zero, size: newSize)

        strokes = strokes.compactMap { stroke in
            let shifted = stroke.points.map { CGPoint(x: $0.x - dx, y: $0.y - dy) }
            let bbox = SnipImageHelper.pointsBoundingRect(shifted).insetBy(
                dx: -stroke.lineWidth,
                dy: -stroke.lineWidth
            )
            guard !bbox.intersection(newBounds).isNull else {
                return nil
            }
            var copy = stroke
            copy.points = shifted
            return copy
        }

        cgImage = croppedImage
        self.cropRect = nil
        selectedTool = .pen
        hasUnsavedEdits = true
    }

    func cancelCrop() {
        cropRect = nil
        selectedTool = .pen
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(EditorSnapshot(cgImage: cgImage, strokes: strokes))
        cgImage = previous.cgImage
        strokes = previous.strokes
        cropRect = nil
        hasUnsavedEdits = !undoStack.isEmpty
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(EditorSnapshot(cgImage: cgImage, strokes: strokes))
        cgImage = next.cgImage
        strokes = next.strokes
        cropRect = nil
        hasUnsavedEdits = true
    }

    func zoomIn() {
        zoomScale = min(4.0, (zoomScale * 1.25 * 20).rounded() / 20)
    }

    func zoomOut() {
        zoomScale = max(0.25, (zoomScale / 1.25 * 20).rounded() / 20)
    }

    func resetZoom() {
        zoomScale = 1.0
    }

    func markSaved() {
        hasUnsavedEdits = false
    }

    func renderEditedImage() -> CGImage? {
        let pixelWidth = cgImage.width
        let pixelHeight = cgImage.height
        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))

        // Transform CGContext to top-left point coordinates matching SwiftUI Canvas
        ctx.translateBy(x: 0, y: CGFloat(pixelHeight))
        ctx.scaleBy(x: backingScaleFactor, y: -backingScaleFactor)

        for stroke in strokes {
            drawStroke(stroke, in: ctx)
        }

        return ctx.makeImage()
    }

    func encodedData(for cgImage: CGImage, fileType: NSBitmapImageRep.FileType) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(
            width: CGFloat(cgImage.width) / backingScaleFactor,
            height: CGFloat(cgImage.height) / backingScaleFactor
        )
        let properties: [NSBitmapImageRep.PropertyKey: Any] = fileType == .jpeg
            ? [.compressionFactor: 0.92]
            : [:]
        return rep.representation(using: fileType, properties: properties)
    }

    // MARK: - Private

    private func pushUndoSnapshot() {
        undoStack.append(EditorSnapshot(cgImage: cgImage, strokes: strokes))
        redoStack.removeAll()
    }

    private func drawStroke(_ stroke: SnipStroke, in ctx: CGContext) {
        guard let first = stroke.points.first else { return }

        ctx.saveGState()
        ctx.setAlpha(stroke.opacity)
        ctx.setStrokeColor(stroke.color.cgColor)
        ctx.setFillColor(stroke.color.cgColor)
        ctx.setLineWidth(stroke.lineWidth)
        ctx.setLineJoin(.round)
        ctx.setLineCap(stroke.tool == .highlighter ? .square : .round)

        if stroke.points.count == 1 {
            let r = stroke.lineWidth * 0.5
            ctx.fillEllipse(in: CGRect(x: first.x - r, y: first.y - r, width: stroke.lineWidth, height: stroke.lineWidth))
            ctx.restoreGState()
            return
        }

        ctx.beginPath()
        ctx.move(to: first)
        for point in stroke.points.dropFirst() {
            ctx.addLine(to: point)
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func strokeIntersects(_ stroke: SnipStroke, point: CGPoint, radius: CGFloat) -> Bool {
        guard let first = stroke.points.first else { return false }
        if stroke.points.count == 1 {
            return hypot(point.x - first.x, point.y - first.y) <= radius
        }
        for i in 0..<(stroke.points.count - 1) {
            if distanceFromPoint(point, toSegmentStart: stroke.points[i], end: stroke.points[i + 1]) <= radius {
                return true
            }
        }
        return false
    }

    private func distanceFromPoint(_ p: CGPoint, toSegmentStart a: CGPoint, end b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared <= 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - proj.x, p.y - proj.y)
    }
}
