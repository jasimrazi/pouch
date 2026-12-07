import SwiftUI

struct SnipToolbarView: View {
    @Binding var selectedMode: SnipMode
    let onSelectMode: (SnipMode) -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SnipMode.allCases) { mode in
                Button {
                    selectedMode = mode
                    onSelectMode(mode)
                } label: {
                    Image(systemName: mode.systemImage)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 34, height: 30)
                        .foregroundStyle(selectedMode == mode ? Color.accentColor : Color.primary)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selectedMode == mode ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help(mode.title)
            }

            Divider()
                .frame(height: 18)
                .padding(.horizontal, 4)

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Cancel (Esc)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
    }
}
