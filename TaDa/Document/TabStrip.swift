// The document column's band: the tabs, equal width up to 220pt, narrowing only when the strip is full, then + (the
// quick switcher, opening its pick in a new tab). The foreground tab is `bg` with a `border` ring and a close button;
// a background tab shows its close button and a `border` fill under the pointer.
#if os(macOS)
import SwiftUI
import TaDaCore

struct TabStrip: View {
    let model: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(model.tabs.enumerated()), id: \.element) { index, path in
                TabButton(model: model, path: path, index: index)
                    .frame(minWidth: 56, maxWidth: 220)
                    .layoutPriority(1)
            }
            Button { model.showQuickSwitcher(inNewTab: true) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color(\.muted))
                    .frame(width: 26, height: 28)
                    .contentShape(.rect(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New Tab")
            .help("New Tab")
            WindowBand()
                .frame(minWidth: 0)
        }
        .frame(height: WorkspaceView.bandHeight)
    }
}

private struct TabButton: View {
    let model: AppModel
    let path: String
    let index: Int
    @Environment(\.theme) private var theme
    @State private var hovers = false

    private var isFront: Bool { model.selection == path }

    var body: some View {
        let item = model.index[path]
        HStack(spacing: 8) {
            icon(item)
            Text(item?.title ?? Item.title(ofPath: path))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isFront || hovers {
                Button { model.closeTab(at: index) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(theme.color(\.muted))
                        .frame(width: 16, height: 16)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Tab")
                .help("Close Tab (⌘W)")
            }
        }
        .font(.system(size: 12.5, weight: isFront ? .semibold : .medium))
        .foregroundStyle(theme.color(isFront ? \.strong : \.muted))
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(isFront ? theme.color(\.bg) : hovers ? theme.color(\.border) : .clear, in: .rect(cornerRadius: 7))
        .overlay {
            if isFront { RoundedRectangle(cornerRadius: 7).strokeBorder(theme.color(\.border), lineWidth: 1) }
        }
        .contentShape(.rect(cornerRadius: 7))
        .onTapGesture { model.selection = path }
        .onHover { hovers = $0 }
        .help(path)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isFront ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private func icon(_ item: Item?) -> some View {
        switch item?.properties.kind {
        case .project:
            ProgressRing(model.index.progress(of: item!))
                .foregroundStyle(theme.color(\.accent))
                .frame(width: 14)
        case .area:
            AreaIcon(size: 14)
        case .note:
            NoteIcon(size: 14)
        default:
            NoteIcon(size: 14, tint: \.accent)
        }
    }
}
#endif
