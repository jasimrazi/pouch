import AppKit
import CoreGraphics
import Foundation

enum SnipMode: String, CaseIterable, Identifiable, Sendable {
    case rectangular
    case freeform
    case window
    case fullscreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rectangular: return "Rectangular snip"
        case .freeform: return "Freeform snip"
        case .window: return "Window snip"
        case .fullscreen: return "Fullscreen snip"
        }
    }

    var systemImage: String {
        switch self {
        case .rectangular: return "rectangle.dashed"
        case .freeform: return "lasso"
        case .window: return "macwindow"
        case .fullscreen: return "rectangle.inset.filled"
        }
    }
}

struct CapturedDisplayFrame: Sendable {
    let displayID: CGDirectDisplayID
    let screenFrame: CGRect
    let backingScaleFactor: CGFloat
    let cgImage: CGImage
}

struct SnipResult: Sendable {
    let cgImage: CGImage
    let backingScaleFactor: CGFloat
}

enum SnipImageHelper {
    static func writeToPasteboard(
        _ cgImage: CGImage,
        scale: CGFloat,
        pasteboard: NSPasteboard = .general
    ) -> Int? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let safeScale = max(1.0, scale)
        rep.size = NSSize(
            width: CGFloat(cgImage.width) / safeScale,
            height: CGFloat(cgImage.height) / safeScale
        )

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            return nil
        }

        pasteboard.clearContents()
        let pbItem = NSPasteboardItem()
        pbItem.setData(pngData, forType: .png)
        if let tiffData = rep.representation(using: .tiff, properties: [:]) {
            pbItem.setData(tiffData, forType: .tiff)
        }

        guard pasteboard.writeObjects([pbItem]) else {
            return nil
        }
        return pasteboard.changeCount
    }

    static func makeNSImage(from cgImage: CGImage, scale: CGFloat) -> NSImage {
        let safeScale = max(1.0, scale)
        let size = NSSize(
            width: CGFloat(cgImage.width) / safeScale,
            height: CGFloat(cgImage.height) / safeScale
        )
        return NSImage(cgImage: cgImage, size: size)
    }

    static func crop(
        _ cgImage: CGImage,
        pointRect: CGRect,
        in viewBounds: CGRect
    ) -> CGImage? {
        guard viewBounds.width > 0, viewBounds.height > 0 else { return nil }
        let clamped = pointRect.intersection(viewBounds)
        guard !clamped.isNull, clamped.width >= 2, clamped.height >= 2 else {
            return nil
        }

        let scaleX = CGFloat(cgImage.width) / viewBounds.width
        let scaleY = CGFloat(cgImage.height) / viewBounds.height

        let pixelRect = CGRect(
            x: floor(clamped.origin.x * scaleX),
            y: floor(clamped.origin.y * scaleY),
            width: max(1, ceil(clamped.width * scaleX)),
            height: max(1, ceil(clamped.height * scaleY))
        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))

        guard !pixelRect.isNull, pixelRect.width >= 1, pixelRect.height >= 1 else {
            return nil
        }

        return cgImage.cropping(to: pixelRect)
    }

    static func cropFreeform(
        _ cgImage: CGImage,
        points: [CGPoint],
        in viewBounds: CGRect
    ) -> CGImage? {
        guard points.count >= 3, viewBounds.width > 0, viewBounds.height > 0 else {
            return nil
        }

        let pathBounds = pointsBoundingRect(points).intersection(viewBounds)
        guard !pathBounds.isNull, pathBounds.width >= 4, pathBounds.height >= 4 else {
            return nil
        }

        let scaleX = CGFloat(cgImage.width) / viewBounds.width
        let scaleY = CGFloat(cgImage.height) / viewBounds.height

        let pixelBounds = CGRect(
            x: floor(pathBounds.origin.x * scaleX),
            y: floor(pathBounds.origin.y * scaleY),
            width: max(1, ceil(pathBounds.width * scaleX)),
            height: max(1, ceil(pathBounds.height * scaleY))
        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))

        guard !pixelBounds.isNull,
              pixelBounds.width >= 1,
              pixelBounds.height >= 1,
              let cropped = cgImage.cropping(to: pixelBounds) else {
            return nil
        }

        let pixelWidth = Int(pixelBounds.width)
        let pixelHeight = Int(pixelBounds.height)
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

        let maskPath = CGMutablePath()
        for (index, point) in points.enumerated() {
            let px = point.x * scaleX - pixelBounds.minX
            let py = pixelBounds.height - (point.y * scaleY - pixelBounds.minY)
            let mapped = CGPoint(x: px, y: py)
            if index == 0 {
                maskPath.move(to: mapped)
            } else {
                maskPath.addLine(to: mapped)
            }
        }
        maskPath.closeSubpath()

        ctx.addPath(maskPath)
        ctx.clip()
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))

        return ctx.makeImage()
    }

    static func pointsBoundingRect(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
