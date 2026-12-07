import AppKit
import Foundation

@MainActor
final class SnipCoordinator {
    private let captureService = ScreenCaptureService()
    private let toastController = SnipToastController()
    private let monitor: ClipboardMonitor

    private var sessionState = SnipSessionState()
    private var overlayWindows: [SnipOverlayWindow] = []
    private var overlayViews: [SnipOverlayView] = []
    private var localKeyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var isCapturing = false
    private var activeEditors: [ObjectIdentifier: SnipEditorWindowController] = [:]

    init(monitor: ClipboardMonitor) {
        self.monitor = monitor
    }

    var isOverlayActive: Bool {
        !overlayWindows.isEmpty
    }

    func toggleSnip() {
        if isOverlayActive {
            cancelSnip()
            return
        }
        startSnip()
    }

    func startSnip(delayMilliseconds: Int = 0) {
        guard !isCapturing else { return }
        if isOverlayActive {
            cancelSnip()
            return
        }

        guard captureService.hasScreenCaptureAccess else {
            _ = captureService.requestScreenCaptureAccess()
            captureService.showPermissionGuidanceWindow()
            return
        }

        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = frontmost
        } else {
            previousApp = nil
        }

        isCapturing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCapturing = false }

            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            }

            do {
                let frames = try await self.captureService.captureAllDisplays()
                guard !frames.isEmpty else {
                    self.toastController.showErrorToast(message: "Unable to capture display.")
                    return
                }
                self.presentOverlays(for: frames)
            } catch {
                self.dismissOverlays()
                if !self.captureService.hasScreenCaptureAccess {
                    self.captureService.showPermissionGuidanceWindow()
                } else {
                    self.toastController.showErrorToast(message: "Screen capture failed.")
                }
            }
        }
    }

    func cancelSnip() {
        let appToRestore = previousApp
        dismissOverlays()
        appToRestore?.activate()
    }

    private func presentOverlays(for frames: [CapturedDisplayFrame]) {
        dismissOverlays()

        sessionState = SnipSessionState()
        let mouseLocation = NSEvent.mouseLocation
        let cursorFrame = frames.first(where: { NSMouseInRect(mouseLocation, $0.screenFrame, false) }) ?? frames.first

        var windows: [SnipOverlayWindow] = []
        var views: [SnipOverlayView] = []
        var keyWindow: SnipOverlayWindow?

        for frame in frames {
            let showToolbar = frame.displayID == cursorFrame?.displayID
            let window = SnipOverlayWindow(frame: frame)
            window.onCancel = { [weak self] in
                self?.cancelSnip()
            }

            let view = SnipOverlayView(
                frameData: frame,
                session: sessionState,
                showToolbar: showToolbar,
                onSelectMode: { [weak self] mode in
                    self?.handleModeSelection(mode, frames: frames)
                },
                onComplete: { [weak self] result in
                    self?.finishSnip(with: result)
                },
                onCancel: { [weak self] in
                    self?.cancelSnip()
                }
            )
            window.contentView = view
            windows.append(window)
            views.append(view)

            if showToolbar {
                keyWindow = window
            }
        }

        overlayWindows = windows
        overlayViews = views

        NSApp.activate()
        for window in windows {
            if window === keyWindow {
                window.makeKeyAndOrderFront(nil)
            } else {
                window.orderFrontRegardless()
            }
        }
        if let keyWindow, let contentView = keyWindow.contentView {
            keyWindow.makeFirstResponder(contentView)
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.cancelSnip()
                return nil
            }
            return event
        }
    }

    private func handleModeSelection(_ mode: SnipMode, frames: [CapturedDisplayFrame]) {
        sessionState.mode = mode
        for view in overlayViews {
            view.clearInteractiveState()
        }

        if mode == .fullscreen {
            let mouse = NSEvent.mouseLocation
            if let target = frames.first(where: { NSMouseInRect(mouse, $0.screenFrame, false) }) ?? frames.first {
                finishSnip(
                    with: SnipResult(
                        cgImage: target.cgImage,
                        backingScaleFactor: target.backingScaleFactor
                    )
                )
            }
        } else if mode == .window {
            for view in overlayViews {
                view.refreshWindowHighlight()
            }
        }
    }

    private func finishSnip(with result: SnipResult) {
        let appToRestore = previousApp
        dismissOverlays()
        appToRestore?.activate()

        guard let changeCount = SnipImageHelper.writeToPasteboard(
            result.cgImage,
            scale: result.backingScaleFactor
        ) else {
            toastController.showErrorToast(message: "Failed to copy snip to clipboard.")
            return
        }

        monitor.markSnipWrite(changeCount: changeCount)
        monitor.pollPasteboard()

        toastController.showCaptureToast(
            cgImage: result.cgImage,
            scale: result.backingScaleFactor
        ) { [weak self] in
            self?.openEditor(cgImage: result.cgImage, scale: result.backingScaleFactor)
        }
    }

    private func openEditor(cgImage: CGImage, scale: CGFloat) {
        let controller = SnipEditorWindowController(
            cgImage: cgImage,
            backingScaleFactor: scale,
            monitor: monitor
        ) { [weak self] closedController in
            self?.activeEditors.removeValue(forKey: ObjectIdentifier(closedController))
        }
        activeEditors[ObjectIdentifier(controller)] = controller
        controller.show()
    }

    private func dismissOverlays() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        for window in overlayWindows {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }
        overlayWindows.removeAll()
        overlayViews.removeAll()
        previousApp = nil
    }
}
