import AppKit
import Foundation
import SwiftUI

@MainActor
final class SnipToastController {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var isHovered = false
    private var pendingAutoDismiss = false

    func showCaptureToast(
        cgImage: CGImage,
        scale: CGFloat,
        onOpenEditor: @escaping () -> Void
    ) {
        let thumbnail = SnipImageHelper.makeNSImage(from: cgImage, scale: scale)
        let view = SnipSuccessToastView(
            thumbnail: thumbnail,
            onTap: { [weak self] in
                self?.dismiss()
                onOpenEditor()
            },
            onClose: { [weak self] in
                self?.dismiss()
            },
            onHoverChanged: { [weak self] hovering in
                self?.setHovered(hovering)
            }
        )

        showToastView(view, duration: 5.0)
    }

    func showErrorToast(message: String) {
        let view = SnipErrorToastView(
            message: message,
            onClose: { [weak self] in
                self?.dismiss()
            }
        )
        showToastView(view, duration: 3.5)
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        pendingAutoDismiss = false
        isHovered = false

        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func setHovered(_ hovering: Bool) {
        isHovered = hovering
        if hovering {
            dismissTask?.cancel()
            dismissTask = nil
        } else if pendingAutoDismiss {
            scheduleAutoDismiss(seconds: 2.0)
        }
    }

    private func showToastView<Content: View>(_ rootView: Content, duration: TimeInterval) {
        dismiss()

        let hosting = NSHostingView(rootView: rootView)
        let size = hosting.fittingSize

        let toastPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        toastPanel.isOpaque = false
        toastPanel.backgroundColor = .clear
        toastPanel.hasShadow = true
        toastPanel.level = .floating
        toastPanel.hidesOnDeactivate = false
        toastPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        toastPanel.contentView = hosting

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main

        if let visible = screen?.visibleFrame {
            let finalOrigin = NSPoint(
                x: visible.maxX - size.width - 16,
                y: visible.minY + 16
            )
            let startOrigin = NSPoint(
                x: visible.maxX + 20,
                y: visible.minY + 16
            )
            toastPanel.setFrameOrigin(startOrigin)
            toastPanel.alphaValue = 0
            toastPanel.orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                toastPanel.animator().setFrameOrigin(finalOrigin)
                toastPanel.animator().alphaValue = 1
            }
        } else {
            toastPanel.orderFrontRegardless()
        }

        panel = toastPanel
        pendingAutoDismiss = true
        scheduleAutoDismiss(seconds: duration)
    }

    private func scheduleAutoDismiss(seconds: TimeInterval) {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, !self.isHovered else { return }
            self.dismiss()
        }
    }
}

private struct SnipSuccessToastView: View {
    let thumbnail: NSImage
    let onTap: () -> Void
    let onClose: () -> Void
    let onHoverChanged: (Bool) -> Void

    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 12) {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 64, height: 48)
                    .background(Color.black.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Snip saved to clipboard")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("Select here to mark up and share")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 14)
            }
            .padding(12)
            .frame(width: 336, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                onTap()
            }

            if isHovered {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .padding(8)
                .help("Dismiss")
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .onHover { hovering in
            isHovered = hovering
            onHoverChanged(hovering)
        }
    }
}

private struct SnipErrorToastView: View {
    let message: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 310)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }
}
