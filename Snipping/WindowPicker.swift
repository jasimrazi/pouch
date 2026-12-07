import AppKit
import CoreGraphics
import Foundation

@MainActor
enum WindowPicker {
    struct WindowCandidate: Equatable {
        let windowID: CGWindowID
        let quartzBounds: CGRect
    }

    static func windowUnderCursor(atAppKitPoint appKitPoint: NSPoint) -> WindowCandidate? {
        guard let primaryHeight = primaryScreenHeight() else { return nil }
        let quartzPoint = CGPoint(x: appKitPoint.x, y: primaryHeight - appKitPoint.y)

        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier

        for entry in infoList {
            guard
                let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                pid != ownPID,
                let windowNumber = entry[kCGWindowNumber as String] as? CGWindowID,
                let layer = entry[kCGWindowLayer as String] as? Int,
                layer >= 0,
                layer < 20,
                let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDict),
                bounds.width >= 20,
                bounds.height >= 20
            else {
                continue
            }

            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }

            if let ownerName = entry[kCGWindowOwnerName as String] as? String,
               ownerName == "Window Server" || ownerName == "Dock" {
                continue
            }

            if bounds.contains(quartzPoint) {
                return WindowCandidate(windowID: windowNumber, quartzBounds: bounds)
            }
        }

        return nil
    }

    static func localRect(fromQuartzBounds quartzBounds: CGRect, onScreenFrame screenFrame: CGRect) -> CGRect? {
        guard let primaryHeight = primaryScreenHeight() else { return nil }
        let screenQuartzTop = primaryHeight - screenFrame.maxY
        let localRect = CGRect(
            x: quartzBounds.origin.x - screenFrame.minX,
            y: quartzBounds.origin.y - screenQuartzTop,
            width: quartzBounds.width,
            height: quartzBounds.height
        )
        let screenBounds = CGRect(origin: .zero, size: screenFrame.size)
        let intersected = localRect.intersection(screenBounds)
        guard !intersected.isNull, intersected.width >= 4, intersected.height >= 4 else {
            return nil
        }
        return intersected
    }

    private static func primaryScreenHeight() -> CGFloat? {
        let primary = NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.screens.first
        return primary?.frame.height
    }
}
