import SwiftUI

struct PopupView: View {
    @Bindable var controller: PopupPanelController

    var body: some View {
        VStack(spacing: 0) {
            headerView
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            if !controller.searchQuery.isEmpty {
                searchBannerView
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            Divider()
                .opacity(0.4)

            contentArea

            if !controller.isAccessibilityGranted {
                accessibilityBannerView
            }
        }
        .frame(
            width: PopupPanelController.panelSize.width,
            height: PopupPanelController.panelSize.height
        )
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }

    private var headerView: some View {
        HStack(alignment: .center) {
            Text("Clipboard history")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            Button("Clear all") {
                controller.clearUnpinned()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(controller.store.hasUnpinnedItems ? Color.accentColor : Color.secondary.opacity(0.5))
            .disabled(!controller.store.hasUnpinnedItems)
        }
    }

    private var searchBannerView: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Text(controller.searchQuery)
                .font(.system(size: 13))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                controller.clearSearch()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Clear search")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var contentArea: some View {
        let items = controller.displayedItems

        if items.isEmpty {
            emptyStateView
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 8) {
                            ForEach(items) { item in
                                ClipboardCardView(
                                    item: item,
                                    imageURL: controller.store.imageURL(for: item),
                                    isSelected: controller.selectedItemID == item.id,
                                    referenceDate: timeline.date,
                                    onSelect: {
                                        controller.pasteItem(item)
                                    },
                                    onTogglePin: {
                                        controller.togglePin(for: item.id)
                                    },
                                    onDelete: {
                                        controller.deleteItem(id: item.id)
                                    }
                                )
                                .id(item.id)
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: controller.selectedItemID) { _, newID in
                        guard let newID else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(newID)
                        }
                    }
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: controller.searchQuery.isEmpty ? "clipboard" : "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)

            Text(controller.searchQuery.isEmpty ? "Nothing copied yet" : "No matching items")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            if controller.searchQuery.isEmpty {
                Text("Copy text, images, or files to see them here")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var accessibilityBannerView: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility permission needed")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text("Allow auto-paste when selecting items")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)

            Spacer(minLength: 8)

            Button("Grant") {
                controller.requestAccessibilityAccess()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .font(.system(size: 12.5, weight: .semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.primary.opacity(0.06))
        .overlay(alignment: .top) {
            Divider().opacity(0.4)
        }
    }
}
