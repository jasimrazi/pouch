import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import SwiftUI

@MainActor
final class ScreenCaptureService {
    private var permissionWindow: NSWindow?

    var hasScreenCaptureAccess: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    func requestScreenCaptureAccess() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func showPermissionGuidanceWindow() {
        if let permissionWindow {
            NSApp.activate()
            permissionWindow.makeKeyAndOrderFront(nil)
            return
        }

        let view = ScreenRecordingPermissionView(
            onOpenSettings: { [weak self] in
                self?.openScreenRecordingSettings()
            },
            onDismiss: { [weak self] in
                self?.permissionWindow?.close()
                self?.permissionWindow = nil
            }
        )

        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Screen Recording Permission Required"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        permissionWindow = window
    }

    func captureAllDisplays() async throws -> [CapturedDisplayFrame] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApplications = content.applications.filter { $0.processID == ownPID }
        let screens = NSScreen.screens

        var frames: [CapturedDisplayFrame] = []
        frames.reserveCapacity(content.displays.count)

        for scDisplay in content.displays {
            let matchingScreen = screens.first { screen in
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return false
                }
                return CGDirectDisplayID(number.uint32Value) == scDisplay.displayID
            }

            guard let screen = matchingScreen else { continue }

            let scale = max(1.0, screen.backingScaleFactor)
            let filter = SCContentFilter(
                display: scDisplay,
                excludingApplications: ownApplications,
                exceptingWindows: []
            )

            let config = SCStreamConfiguration()
            config.width = max(1, Int((screen.frame.width * scale).rounded()))
            config.height = max(1, Int((screen.frame.height * scale).rounded()))
            config.showsCursor = false
            config.capturesAudio = false
            config.scalesToFit = true

            let cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )

            frames.append(
                CapturedDisplayFrame(
                    displayID: scDisplay.displayID,
                    screenFrame: screen.frame,
                    backingScaleFactor: scale,
                    cgImage: cgImage
                )
            )
        }

        return frames
    }
}

private struct ScreenRecordingPermissionView: View {
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.dashed.badge.record")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Screen Recording access required")
                        .font(.headline)
                    Text("Pouch needs Screen Recording permission to capture your screen into the clipboard.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("Enable Pouch under System Settings → Privacy & Security → Screen Recording. You may need to quit and relaunch Pouch after granting access.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Close", action: onDismiss)
                Button("Open Screen Recording Settings...", action: onOpenSettings)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
