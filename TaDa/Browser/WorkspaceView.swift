// The area right of the sidebar, on the `side` tone: a domain's list beside the selected document, or a project's or
// area's own page. Each column is a title band in the title bar's row over an inset panel (`bg`, a `border` ring,
// radius 10), with 8pt gutters between and after the columns and below them.
#if os(macOS)
import SwiftUI
import TaDaCore

struct WorkspaceView: View {
    let model: AppModel
    /// Room at the first band's leading edge for the window's buttons and the sidebar button, while the sidebar is hidden.
    var bandInset: CGFloat = 0
    /// A gutter at the leading edge too, while the sidebar is hidden.
    var leadingGutter = false
    @Environment(\.theme) private var theme
    @State private var splitWidth: CGFloat = 0

    /// The columns' bands, in the title bar's row.
    nonisolated static let bandHeight: CGFloat = 40

    var body: some View {
        Group {
            if model.state == .loading {
                column {
                    ProgressView("Reading \(model.folderDisplayName)…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if !model.hasItems, model.domain != .trash {
                column {
                    EmptyState(systemImage: "doc.badge.plus", title: "No Ta Da files yet",
                               message: "Nothing in “\(model.folderDisplayName)” has `type: task`, `type: project` or `type: area` frontmatter.")
                }
            } else {
                domain
            }
        }
        .foregroundStyle(theme.color(\.fg))
        .font(.system(size: 13))
        .padding(.leading, leadingGutter ? Self.gutter : 0)
        .padding(.trailing, Self.gutter)
        .padding(.bottom, Self.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.color(\.side))
        .taskDragContainer(model)
    }

    @ViewBuilder private var domain: some View {
        if model.isSourceMode, model.document != nil {
            documentColumn
        } else if model.isSearching {
            split { SearchResultsView(model: model) }
        } else {
            domainLayout
        }
    }

    @ViewBuilder private var domainLayout: some View {
        switch model.domain {
        case .agenda:
            split {
                switch model.agendaSelection {
                case let .day(day): AgendaDayList(model: model, day: day)
                case let .week(week): AgendaWeekList(model: model, week: week)
                }
            }
        case .loose:
            split { TaskListView(model: model).id(AppModel.Domain.loose) }
        case .trash:
            column(band: browserBand) { TrashView(model: model) }
        case .logbook:
            split { LogbookView(model: model) }
        case .attachments:
            split { AttachmentsBrowser(model: model) } detail: { AttachmentDetail(model: model) }
        case let .project(path):
            if let project = model.index[path] {
                if model.selection == path {
                    documentColumn
                } else {
                    split { ProjectBrowserView(model: model, project: project) }
                }
            } else {
                column(band: browserBand) {
                    EmptyState(systemImage: "questionmark.folder", title: "Project not found",
                               message: "This project’s file is no longer in the folder.")
                }
            }
        case let .area(path):
            if let area = model.index[path] {
                if model.selection == path {
                    documentColumn
                } else {
                    split { AreaBrowserView(model: model, area: area) }
                }
            } else {
                column(band: browserBand) {
                    EmptyState(systemImage: "questionmark.folder", title: "Area not found",
                               message: "This area’s file is no longer in the folder.")
                }
            }
        case let .tag(path):
            split { TagBrowserView(model: model, path: path).id(model.domain) }
        case let .folder(path):
            split { FolderBrowserView(model: model, folder: path).id(model.domain) }
        }
    }

    /// The space between and after the columns, and below them.
    nonisolated static let gutter: CGFloat = 8

    /// The browser column, the gutters and the document column at their narrowest.
    nonisolated static let minWidth: CGFloat = 320 + gutter + 360 + gutter

    /// The document pane across the workspace, under the tab strip.
    private var documentColumn: some View {
        column(band: TabStrip(model: model).padding(.leading, bandInset)) { DocumentPane(model: model) }
    }

    /// The browser column's band: Back and Forward.
    private var browserBand: some View {
        BackForwardButtons(model: model).padding(.leading, bandInset)
    }

    /// A column: its band, then `content` on an inset panel.
    private func column(@ViewBuilder content: () -> some View) -> some View {
        column(band: WindowBand(), content: content)
    }

    private func column(band: some View, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            band
            content().insetPanel()
        }
    }

    nonisolated static let panelRadius: CGFloat = 10

    /// A browser column and the document column under the tab strip, with a gutter between them that drags to resize
    /// the browser.
    private func split(@ViewBuilder browser: () -> some View) -> some View {
        split(browser: browser, band: TabStrip(model: model)) { DocumentPane(model: model) }
    }

    private func split(@ViewBuilder browser: () -> some View, band: some View = WindowBand(),
                       @ViewBuilder detail: () -> some View) -> some View {
        SplitLayout(browserWidth: model.browserWidth.map { CGFloat($0) }) {
            column(band: browserBand, content: browser)
            Color.clear
                .contentShape(Rectangle())
                .pointerStyle(.columnResize)
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(SplitLayout.space))
                    .onChanged { model.browserWidth = Double(SplitLayout.clamp(round($0.location.x), in: splitWidth)) })
            column(band: band, content: detail)
        }
        .coordinateSpace(.named(SplitLayout.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { splitWidth = $0 }
    }
}

extension View {
    /// On an inset panel: `bg`, clipped to radius 10, with a `border` ring. The panel takes the width and height it's
    /// offered, clipping content that needs more.
    func insetPanel() -> some View {
        modifier(InsetPanel())
    }
}

private struct InsetPanel: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.color(\.bg))
            .clipShape(.rect(cornerRadius: WorkspaceView.panelRadius))
            .overlay { RoundedRectangle(cornerRadius: WorkspaceView.panelRadius).strokeBorder(theme.color(\.border), lineWidth: 1) }
    }
}

/// Back and Forward at the band's leading edge, `muted`, or `border` when there's no page to go to.
struct BackForwardButtons: View {
    let model: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 2) {
            button("chevron.left", "Back", key: "⌘[", enabled: !model.backPages.isEmpty) { model.goBack() }
            button("chevron.right", "Forward", key: "⌘]", enabled: !model.forwardPages.isEmpty) { model.goForward() }
            WindowBand()
        }
        .padding(.leading, 10)
    }

    private func button(_ symbol: String, _ title: String, key: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.color(enabled ? \.muted : \.border))
                .frame(width: 28, height: 28)
                .contentShape(.rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
        .help("\(title) (\(key))")
    }
}

/// The browser column, a gutter and the document column. The browser is `browserWidth` wide, at least 320, or else half
/// the width from 320 to 460; the document column keeps at least 360.
private struct SplitLayout: Layout {
    var browserWidth: CGFloat?

    static let space = "split"
    static let minBrowser: CGFloat = 320

    /// A dragged width, at least `minBrowser` and leaving the document pane 360 of the split's width.
    static func clamp(_ width: CGFloat, in total: CGFloat) -> CGFloat { max(minBrowser, min(width, total - gutter - 360)) }

    static let gutter = WorkspaceView.gutter

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: max(proposal.width ?? 1040, WorkspaceView.minWidth - Self.gutter), height: proposal.height ?? 600)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let preferred = browserWidth ?? max(320, min((bounds.width - Self.gutter) / 2, 460))
        let browser = max(Self.minBrowser, min(preferred, bounds.width - Self.gutter - 360))
        var x = bounds.minX
        for (subview, width) in zip(subviews, [browser, Self.gutter, max(0, bounds.width - browser - Self.gutter)]) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }
}
#endif
