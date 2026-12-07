import AppKit
import SwiftUI

struct ClipboardCardView: View {
    let item: ClipboardItem
    let imageURL: URL?
    let isSelected: Bool
    let referenceDate: Date
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var thumbnail: NSImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 8) {
                contentView
                    .frame(maxWidth: .infinity, alignment: .leading)

                footerView
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .onTapGesture {
                onSelect()
            }

            if isHovered || isSelected || item.isPinned {
                actionControls
                    .padding(8)
            }
        }
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isSelected ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering in
            isHovered = hovering
        }
        .task(id: item.id) {
            loadThumbnailIfNeeded()
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch item.type {
        case .text:
            Text(item.text ?? "")
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
                .padding(.trailing, 46)

        case .image:
            VStack(alignment: .leading, spacing: 5) {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 120, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(.trailing, 46)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "photo")
                        Text("Image")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 46)
                }

                if let width = item.imageWidth, let height = item.imageHeight, width > 0, height > 0 {
                    Text("\(width) × \(height)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

        case .file:
            fileContentView
                .padding(.trailing, 46)
        }
    }

    private var fileContentView: some View {
        let urls = item.fileURLObjects
        let firstURL = urls.first

        return HStack(spacing: 10) {
            if let firstURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: firstURL.path))
                    .resizable()
                    .frame(width: 28, height: 28)
            } else {
                Image(systemName: "doc")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                if urls.count == 1, let firstURL {
                    Text(firstURL.lastPathComponent)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2)
                    Text(firstURL.deletingLastPathComponent().path)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    let names = urls.prefix(3).map(\.lastPathComponent).joined(separator: ", ")
                    let extraCount = max(0, urls.count - 3)
                    Text(extraCount > 0 ? "\(names) +\(extraCount) more" : names)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2)
                    Text("\(urls.count) items")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var footerView: some View {
        HStack(spacing: 6) {
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.accentColor)
            }

            if let sourceAppName = item.sourceAppName, !sourceAppName.isEmpty {
                Text(sourceAppName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text("•")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }

            Text(Self.relativeTimestamp(from: item.timestamp, to: referenceDate))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Spacer()
        }
    }

    private var actionControls: some View {
        HStack(spacing: 4) {
            if isHovered || item.isPinned {
                Button(action: onTogglePin) {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(item.isPinned ? Color.accentColor : Color.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(isHovered ? 0.08 : 0.0))
                        )
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "Unpin (Cmd+P)" : "Pin (Cmd+P)")
            }

            if isHovered {
                Button(action: onDelete) {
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
                .help("Delete")
            }
        }
    }

    private var cardBackground: some ShapeStyle {
        if isSelected {
            return Color.primary.opacity(0.11)
        } else if isHovered {
            return Color.primary.opacity(0.07)
        } else {
            return Color.primary.opacity(0.04)
        }
    }

    private var borderColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.8)
        } else if isHovered {
            return Color.primary.opacity(0.14)
        } else {
            return Color.primary.opacity(0.07)
        }
    }

    private func loadThumbnailIfNeeded() {
        guard item.type == .image, thumbnail == nil else {
            return
        }
        if let data = item.inMemoryImageData {
            thumbnail = NSImage(data: data)
            return
        }
        if let imageURL {
            thumbnail = NSImage(contentsOf: imageURL)
        }
    }

    private static func relativeTimestamp(from date: Date, to now: Date) -> String {
        let elapsed = max(0, now.timeIntervalSince(date))
        if elapsed < 10 {
            return "Just now"
        }
        if elapsed < 60 {
            return "\(Int(elapsed)) sec ago"
        }
        let minutes = Int(elapsed / 60)
        if minutes < 60 {
            return "\(minutes) min ago"
        }
        let hours = Int(elapsed / 3600)
        if hours < 24 {
            return hours == 1 ? "1 hr ago" : "\(hours) hr ago"
        }
        let days = Int(elapsed / 86_400)
        if days == 1 {
            return "Yesterday"
        }
        if days < 7 {
            return "\(days) days ago"
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
