// The document column's band: the tabs, equal width up to 220pt, narrowing only when the strip is full, then + (the
// quick switcher, opening its pick in a new tab). The foreground tab is `bg` with a `border` ring and a close button;
// a background tab shows its close button and a `border` fill under the pointer. The close button fills with `surface`
// under the pointer. Dragging a tab moves it along the strip, its neighbours making way as it passes them.
#if os(macOS)
import SwiftUI
import TaDaCore

struct TabStrip: View {
    let model: AppModel
    @Environment(\.theme) private var theme
    /// The dragged tab, the index it started at and its offset from its place.
    @State private var drag: (path: String, start: Int, offset: CGFloat)?
    @State private var tabWidth: CGFloat = 0
    /// The window, kept from moving while the pointer is over a tab.
    @State private var window: NSWindow?

    private static let spacing: CGFloat = 4

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(Array(model.tabs.enumerated()), id: \.element) { index, path in
                let dragged = drag?.path == path
                TabButton(model: model, path: path, index: index)
                    .frame(minWidth: 56, maxWidth: 220)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tabWidth = $0 }
                    .offset(x: dragged ? drag!.offset : 0)
                    .zIndex(dragged ? 1 : 0)
                    .gesture(reorder(path))
                    .onHover { window?.isMovable = !$0 }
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
        .background(WindowReader { window = $0 })
        .onDisappear { window?.isMovable = true }
    }

    /// Moves the tab a place each time it passes half a neighbour, keeping it under the pointer.
    private func reorder(_ path: String) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                guard let at = model.tabs.firstIndex(of: path) else { return }
                let start = drag?.path == path ? drag!.start : at
                let step = tabWidth + Self.spacing
                let to = max(0, min(model.tabs.count - 1, start + Int((value.translation.width / step).rounded())))
                let next = (path, start, value.translation.width - CGFloat(to - start) * step)
                if to == at {
                    drag = next
                } else {
                    // Moves the slot and the offset in one animation.
                    withMotion(.snappy(duration: 0.2)) {
                        model.moveTab(from: at, to: to)
                        drag = next
                    }
                }
            }
            .onEnded { _ in withMotion(.snappy(duration: 0.2)) { drag = nil } }
    }
}

private struct TabButton: View {
    let model: AppModel
    let path: String
    let index: Int
    @Environment(\.theme) private var theme
    @State private var hovers = false
    @State private var hoversClose = false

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
                        .foregroundStyle(theme.color(hoversClose ? \.strong : \.muted))
                        .frame(width: 16, height: 16)
                        .contentShape(.rect)
                        .hoverFill(\.surface, radius: 4)
                }
                .buttonStyle(.plain)
                .onHover { hoversClose = $0 }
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
