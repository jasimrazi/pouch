import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class SnipSessionState {
    var mode: SnipMode = .rectangular
}

final class SnipOverlayWindow: NSWindow {
    var onCancel: (() -> Void)?

    init(frame: CapturedDisplayFrame) {
        super.init(
            contentRect: frame.screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

final class SnipOverlayView: NSView {
    private let frameData: CapturedDisplayFrame
    private let frozenNSImage: NSImage
    private let session: SnipSessionState
    private let onComplete: (SnipResult) -> Void
    private let onCancel: () -> Void

    private var toolbarHostingView: NSHostingView<SnipToolbarView>?
    private var trackingAreaRef: NSTrackingArea?

    private var dragStartPoint: CGPoint?
    private var currentDragRect: CGRect?
    private var freeformPoints: [CGPoint] = []
    private var highlightedWindowRect: CGRect?

    init(
        frameData: CapturedDisplayFrame,
        session: SnipSessionState,
        showToolbar: Bool,
        onSelectMode: @escaping (SnipMode) -> Void,
        onComplete: @escaping (SnipResult) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.frameData = frameData
        self.frozenNSImage = SnipImageHelper.makeNSImage(
            from: frameData.cgImage,
            scale: frameData.backingScaleFactor
        )
        self.session = session
        self.onComplete = onComplete
        self.onCancel = onCancel

        super.init(frame: NSRect(origin: .zero, size: frameData.screenFrame.size))

        if showToolbar {
            installToolbar(onSelectMode: onSelectMode)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .crosshair)
        if let toolbarHostingView {
            addCursorRect(toolbarHostingView.frame, cursor: .arrow)
        }
    }

    func clearInteractiveState() {
        dragStartPoint = nil
        currentDragRect = nil
        freeformPoints.removeAll()
        highlightedWindowRect = nil
        needsDisplay = true
    }

    func refreshWindowHighlight() {
        guard session.mode == .window else {
            if highlightedWindowRect != nil {
                highlightedWindowRect = nil
                needsDisplay = true
            }
            return
        }

        let mouse = NSEvent.mouseLocation
        guard NSMouseInRect(mouse, frameData.screenFrame, false),
              let candidate = WindowPicker.windowUnderCursor(atAppKitPoint: mouse),
              let localRect = WindowPicker.localRect(
                  fromQuartzBounds: candidate.quartzBounds,
                  onScreenFrame: frameData.screenFrame
              ) else {
            if highlightedWindowRect != nil {
                highlightedWindowRect = nil
                needsDisplay = true
            }
            return
        }

        if highlightedWindowRect != localRect {
            highlightedWindowRect = localRect
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // 1. Frozen screenshot
        frozenNSImage.draw(in: bounds)

        // 2. Dim overlay (~35% black)
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()

        // 3. Mode-specific highlight
        switch session.mode {
        case .rectangular:
            if let rect = currentDragRect, rect.width >= 1, rect.height >= 1 {
                drawUndimmedRegion(rect: rect, borderColor: .white, lineWidth: 1.5)
            }

        case .window:
            if let rect = highlightedWindowRect, rect.width >= 1, rect.height >= 1 {
                drawUndimmedRegion(rect: rect, borderColor: .white, lineWidth: 2.0)
            }

        case .freeform:
            if freeformPoints.count >= 2 {
                drawFreeformPath()
            }

        case .fullscreen:
            break
        }
    }

    private func drawUndimmedRegion(rect: CGRect, borderColor: NSColor, lineWidth: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        frozenNSImage.draw(in: bounds)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.black.withAlphaComponent(0.35).setStroke()
        let outerPath = NSBezierPath(rect: rect.insetBy(dx: -0.5, dy: -0.5))
        outerPath.lineWidth = lineWidth + 1
        outerPath.stroke()

        borderColor.setStroke()
        let borderPath = NSBezierPath(rect: rect)
        borderPath.lineWidth = lineWidth
        borderPath.stroke()
    }

    private func drawFreeformPath() {
        let path = NSBezierPath()
        for (index, point) in freeformPoints.enumerated() {
            if index == 0 {
                path.move(to: point)
            } else {
                path.line(to: point)
            }
        }
        path.lineJoinStyle = .round
        path.lineCapStyle = .round

        NSColor.black.withAlphaComponent(0.45).setStroke()
        path.lineWidth = 3.5
        path.stroke()

        NSColor.white.setStroke()
        path.lineWidth = 2.0
        path.stroke()
    }

    // MARK: - Mouse Events

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }

    override func mouseMoved(with event: NSEvent) {
        refreshWindowHighlight()
    }

    override func mouseExited(with event: NSEvent) {
        if highlightedWindowRect != nil {
            highlightedWindowRect = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))

        switch session.mode {
        case .rectangular:
            dragStartPoint = point
            currentDragRect = CGRect(origin: point, size: .zero)
            needsDisplay = true

        case .freeform:
            freeformPoints = [point]
            needsDisplay = true

        case .window:
            refreshWindowHighlight()

        case .fullscreen:
            break
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))

        switch session.mode {
        case .rectangular:
            guard let start = dragStartPoint else { return }
            currentDragRect = normalizedRect(from: start, to: point).intersection(bounds)
            needsDisplay = true

        case .freeform:
            if let last = freeformPoints.last {
                let dx = point.x - last.x
                let dy = point.y - last.y
                if dx * dx + dy * dy < 4 {
                    return
                }
            }
            freeformPoints.append(point)
            needsDisplay = true

        case .window, .fullscreen:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))

        switch session.mode {
        case .rectangular:
            guard let start = dragStartPoint else { return }
            let finalRect = normalizedRect(from: start, to: point).intersection(bounds)
            dragStartPoint = nil
            currentDragRect = nil
            needsDisplay = true

            if let cropped = SnipImageHelper.crop(frameData.cgImage, pointRect: finalRect, in: bounds) {
                onComplete(SnipResult(cgImage: cropped, backingScaleFactor: frameData.backingScaleFactor))
            }

        case .freeform:
            freeformPoints.append(point)
            let capturedPoints = freeformPoints
            freeformPoints.removeAll()
            needsDisplay = true

            if let masked = SnipImageHelper.cropFreeform(frameData.cgImage, points: capturedPoints, in: bounds) {
                onComplete(SnipResult(cgImage: masked, backingScaleFactor: frameData.backingScaleFactor))
            }

        case .window:
            refreshWindowHighlight()
            if let rect = highlightedWindowRect,
               let cropped = SnipImageHelper.crop(frameData.cgImage, pointRect: rect, in: bounds) {
                onComplete(SnipResult(cgImage: cropped, backingScaleFactor: frameData.backingScaleFactor))
            }

        case .fullscreen:
            onComplete(
                SnipResult(
                    cgImage: frameData.cgImage,
                    backingScaleFactor: frameData.backingScaleFactor
                )
            )
        }
    }

    private func installToolbar(onSelectMode: @escaping (SnipMode) -> Void) {
        let modeBinding = Binding<SnipMode>(
            get: { [weak self] in self?.session.mode ?? .rectangular },
            set: { [weak self] newValue in
                self?.session.mode = newValue
            }
        )

        let toolbarView = SnipToolbarView(
            selectedMode: modeBinding,
            onSelectMode: { [weak self] mode in
                self?.clearInteractiveState()
                onSelectMode(mode)
            },
            onCancel: { [weak self] in
                self?.onCancel()
            }
        )

        let hosting = NSHostingView(rootView: toolbarView)
        let size = hosting.fittingSize

        // Respect visible top (menu bar offset) so toolbar sits comfortably centered at the top
        let topInset = max(16, (frameData.screenFrame.maxY - visibleTopY()) + 14)
        let origin = NSPoint(
            x: round((bounds.width - size.width) / 2),
            y: topInset
        )
        hosting.frame = NSRect(origin: origin, size: size)
        addSubview(hosting)
        toolbarHostingView = hosting
    }

    private func visibleTopY() -> CGFloat {
        let matching = NSScreen.screens.first { $0.frame == frameData.screenFrame }
        return matching?.visibleFrame.maxY ?? frameData.screenFrame.maxY
    }

    private func clampedPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0), bounds.width),
            y: min(max(point.y, 0), bounds.height)
        )
    }

    private func normalizedRect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }
}
