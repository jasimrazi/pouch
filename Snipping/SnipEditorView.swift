import AppKit
import SwiftUI

struct SnipEditorView: View {
    @Bindable var model: SnipEditorViewModel
    let onCopy: () -> Void
    let onSave: () -> Void

    @State private var activePopoverTool: SnipEditorTool?

    private let paletteColors: [Color] = [
        .black, .white, .red, .orange, .yellow, .green, .blue, .purple
    ]

    var body: some View {
        VStack(spacing: 0) {
            toolbarView
            Divider()
            if model.selectedTool == .crop {
                cropActionBar
                Divider()
            }
            canvasScrollArea
        }
        .frame(minWidth: 680, minHeight: 460)
    }

    private var toolbarView: some View {
        HStack(spacing: 6) {
            ForEach(SnipEditorTool.allCases) { tool in
                toolButton(for: tool)
            }

            Divider()
                .frame(height: 20)
                .padding(.horizontal, 4)

            Button {
                model.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 28, height: 26)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canUndo)
            .keyboardShortcut("z", modifiers: .command)
            .help("Undo (Cmd+Z)")

            Button {
                model.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(width: 28, height: 26)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canRedo)
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .help("Redo (Cmd+Shift+Z)")

            Spacer()

            HStack(spacing: 4) {
                Button {
                    model.zoomOut()
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Zoom out")

                Button {
                    model.resetZoom()
                } label: {
                    Text("\(Int((model.zoomScale * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .frame(minWidth: 44)
                }
                .buttonStyle(.borderless)
                .help("Reset zoom (100%)")

                Button {
                    model.zoomIn()
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Zoom in")
            }

            Divider()
                .frame(height: 20)
                .padding(.horizontal, 4)

            Button {
                onCopy()
            } label: {
                Label(model.copiedFeedbackVisible ? "Copied" : "Copy", systemImage: model.copiedFeedbackVisible ? "checkmark" : "doc.on.doc")
            }
            .keyboardShortcut("c", modifiers: .command)

            Button {
                onSave()
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("s", modifiers: .command)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func toolButton(for tool: SnipEditorTool) -> some View {
        let isSelected = model.selectedTool == tool
        return Button {
            if isSelected && tool.supportsColorAndSize {
                activePopoverTool = activePopoverTool == tool ? nil : tool
            } else {
                activePopoverTool = nil
                model.selectTool(tool)
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 14, weight: .medium))
                if tool.supportsColorAndSize {
                    Circle()
                        .fill(colorForTool(tool))
                        .frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.5))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .help(tool.supportsColorAndSize ? "\(tool.title) (click again for color & size)" : tool.title)
        .popover(
            isPresented: Binding(
                get: { activePopoverTool == tool },
                set: { presented in
                    if !presented && activePopoverTool == tool {
                        activePopoverTool = nil
                    }
                }
            ),
            arrowEdge: .bottom
        ) {
            toolOptionsPopover
        }
    }

    private var toolOptionsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.selectedTool.title)
                .font(.headline)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 8), count: 4), spacing: 8) {
                ForEach(Array(paletteColors.enumerated()), id: \.offset) { _, swatch in
                    Button {
                        model.currentToolColor = swatch
                    } label: {
                        Circle()
                            .fill(swatch)
                            .frame(width: 24, height: 24)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.primary.opacity(0.25), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            ColorPicker("Custom color", selection: $model.currentToolColor, supportsOpacity: false)
                .font(.subheadline)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Size")
                        .font(.subheadline)
                    Spacer()
                    Text("\(Int(model.currentToolWidth.rounded())) pt")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Slider(value: $model.currentToolWidth, in: model.widthRange)
            }
        }
        .padding(14)
        .frame(width: 210)
    }

    private var cropActionBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "crop")
                .foregroundStyle(.secondary)
            Text("Drag the corners or area on the image to crop")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancel") {
                model.cancelCrop()
            }
            Button("Apply Crop") {
                model.applyCrop()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.04))
    }

    private var canvasScrollArea: some View {
        let baseSize = model.imagePointSize
        let scaledSize = CGSize(
            width: max(1, baseSize.width * model.zoomScale),
            height: max(1, baseSize.height * model.zoomScale)
        )

        return ScrollView([.horizontal, .vertical]) {
            ZStack {
                Color.clear
                    .frame(
                        minWidth: max(680, scaledSize.width + 48),
                        minHeight: max(390, scaledSize.height + 48)
                    )

                SnipEditorCanvas(model: model, scaledSize: scaledSize)
                    .frame(width: scaledSize.width, height: scaledSize.height)
                    .shadow(color: Color.black.opacity(0.25), radius: 12, x: 0, y: 4)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func colorForTool(_ tool: SnipEditorTool) -> Color {
        switch tool {
        case .pen: return model.penColor
        case .pencil: return model.pencilColor
        case .highlighter: return model.highlighterColor
        case .eraser, .crop: return .clear
        }
    }
}

private struct SnipEditorCanvas: View {
    @Bindable var model: SnipEditorViewModel
    let scaledSize: CGSize

    @State private var cropDragStart: CGPoint?
    @State private var activeHandle: CropHandle?
    @State private var initialCropRect: CGRect?

    private enum CropHandle: CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    var body: some View {
        let imagePointSize = model.imagePointSize
        let nsImage = SnipImageHelper.makeNSImage(from: model.cgImage, scale: model.backingScaleFactor)

        ZStack {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .frame(width: scaledSize.width, height: scaledSize.height)

            Canvas { context, size in
                let scaleX = size.width / max(1, imagePointSize.width)
                let scaleY = size.height / max(1, imagePointSize.height)
                context.scaleBy(x: scaleX, y: scaleY)

                for stroke in model.strokes {
                    drawStroke(stroke, into: &context)
                }
                if let activeStroke = model.activeStroke {
                    drawStroke(activeStroke, into: &context)
                }
            }
            .allowsHitTesting(false)

            if model.selectedTool == .crop, let cropRect = model.cropRect {
                cropOverlay(cropRect: cropRect, imageSize: imagePointSize)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let point = toImagePoint(value.location, imageSize: imagePointSize)
                    handleDragChanged(point: point, startLocation: toImagePoint(value.startLocation, imageSize: imagePointSize), imageSize: imagePointSize)
                }
                .onEnded { _ in
                    handleDragEnded()
                }
        )
    }

    private func drawStroke(_ stroke: SnipStroke, into context: inout GraphicsContext) {
        guard let first = stroke.points.first else { return }

        var path = Path()
        if stroke.points.count == 1 {
            let r = stroke.lineWidth * 0.5
            path.addEllipse(in: CGRect(x: first.x - r, y: first.y - r, width: stroke.lineWidth, height: stroke.lineWidth))
            context.fill(path, with: .color(Color(nsColor: stroke.color).opacity(stroke.opacity)))
            return
        }

        path.move(to: first)
        for pt in stroke.points.dropFirst() {
            path.addLine(to: pt)
        }

        let style = StrokeStyle(
            lineWidth: stroke.lineWidth,
            lineCap: stroke.tool == .highlighter ? .square : .round,
            lineJoin: .round
        )
        context.stroke(path, with: .color(Color(nsColor: stroke.color).opacity(stroke.opacity)), style: style)
    }

    @ViewBuilder
    private func cropOverlay(cropRect: CGRect, imageSize: CGSize) -> some View {
        let scaleX = scaledSize.width / max(1, imageSize.width)
        let scaleY = scaledSize.height / max(1, imageSize.height)
        let viewRect = CGRect(
            x: cropRect.minX * scaleX,
            y: cropRect.minY * scaleY,
            width: cropRect.width * scaleX,
            height: cropRect.height * scaleY
        )

        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: scaledSize))
                path.addRect(viewRect)
            }
            .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))

            Rectangle()
                .strokeBorder(Color.white, lineWidth: 1.5)
                .frame(width: viewRect.width, height: viewRect.height)
                .offset(x: viewRect.minX, y: viewRect.minY)

            ForEach(CropHandle.allCases, id: \.self) { handle in
                let center = handlePoint(handle, in: viewRect)
                Circle()
                    .fill(Color.white)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 1.5))
                    .position(center)
            }
        }
    }

    private func handlePoint(_ handle: CropHandle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    private func handleDragChanged(point: CGPoint, startLocation: CGPoint, imageSize: CGSize) {
        switch model.selectedTool {
        case .pen, .pencil, .highlighter:
            if model.activeStroke == nil {
                model.beginStroke(at: point)
            } else {
                model.appendStrokePoint(point)
            }

        case .eraser:
            model.eraseStrokes(near: point)

        case .crop:
            if cropDragStart == nil {
                cropDragStart = startLocation
                if let current = model.cropRect {
                    activeHandle = nearestHandle(to: startLocation, in: current, imageSize: imageSize)
                    initialCropRect = current
                }
            }

            if let handle = activeHandle, let baseRect = initialCropRect {
                model.cropRect = resizedCropRect(baseRect, handle: handle, to: point, imageSize: imageSize)
            } else if let start = cropDragStart {
                let raw = CGRect(
                    x: min(start.x, point.x),
                    y: min(start.y, point.y),
                    width: abs(point.x - start.x),
                    height: abs(point.y - start.y)
                )
                model.cropRect = raw.intersection(CGRect(origin: .zero, size: imageSize))
            }
        }
    }

    private func handleDragEnded() {
        switch model.selectedTool {
        case .pen, .pencil, .highlighter:
            model.finishStroke()
        case .eraser:
            break
        case .crop:
            cropDragStart = nil
            activeHandle = nil
            initialCropRect = nil
        }
    }

    private func nearestHandle(to point: CGPoint, in rect: CGRect, imageSize: CGSize) -> CropHandle? {
        let hitRadius = 18 / max(0.25, model.zoomScale)
        return CropHandle.allCases.first { handle in
            let hp = handlePoint(handle, in: rect)
            return hypot(point.x - hp.x, point.y - hp.y) <= hitRadius
        }
    }

    private func resizedCropRect(_ rect: CGRect, handle: CropHandle, to point: CGPoint, imageSize: CGSize) -> CGRect {
        let minSize: CGFloat = 12
        var minX = rect.minX
        var maxX = rect.maxX
        var minY = rect.minY
        var maxY = rect.maxY

        switch handle {
        case .topLeft:
            minX = min(max(0, point.x), maxX - minSize)
            minY = min(max(0, point.y), maxY - minSize)
        case .topRight:
            maxX = max(min(imageSize.width, point.x), minX + minSize)
            minY = min(max(0, point.y), maxY - minSize)
        case .bottomLeft:
            minX = min(max(0, point.x), maxX - minSize)
            maxY = max(min(imageSize.height, point.y), minY + minSize)
        case .bottomRight:
            maxX = max(min(imageSize.width, point.x), minX + minSize)
            maxY = max(min(imageSize.height, point.y), minY + minSize)
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func toImagePoint(_ location: CGPoint, imageSize: CGSize) -> CGPoint {
        let scaleX = imageSize.width / max(1, scaledSize.width)
        let scaleY = imageSize.height / max(1, scaledSize.height)
        return CGPoint(
            x: min(max(location.x * scaleX, 0), imageSize.width),
            y: min(max(location.y * scaleY, 0), imageSize.height)
        )
    }
}
