// The window with a rail (Comfortable and Compact): the rail, one list panel, the document column under the tab strip,
// and the Agenda's panel at the right when it sits there. Comfortable's rail is labelled and has its own band, which
// holds the window's buttons; Compact's 44pt rail sits under a band shared with the list panel.
// The rail picks the section: Search, Agenda (unless it's a panel), Tasks, Tags and Notes at the top; Logbook, Files,
// Trash, the vault switcher and Settings at the foot. Tasks, Tags and two-pane Notes show their root list until a pick
// opens a page, with ‹ back to the root; Notes as a tree lists its notes inline. Trash spans the list panel and the
// document column. Over the rail or list panel a two-finger swipe to the right, or the mouse's back button, goes back
// as ‹ does, the root list sliding in from the leading edge.
#if os(macOS)
import SwiftUI
import TaDaCore

struct RailSplitView: View {
    let model: AppModel
    @State private var windowButtons = WindowButtons()
    @State private var listWidth: CGFloat = 352
    @State private var agendaWidth: CGFloat = 320
    /// A resize drag's starting width and the most it can reach.
    @State private var dragStart: (width: CGFloat, upper: CGFloat)?
    @State private var totalWidth: CGFloat = 0
    @FocusState private var searchFocused: Bool
    @State private var anchor = ScreenAnchor()
    @State private var swipe = SidebarSwipe()
    @State private var swipeMonitor: Any?
    @State private var mouseButtonMonitor: Any?
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let comfortableRail: CGFloat = 76
    static let compactRail: CGFloat = 44
    /// The narrowest a list panel or the Agenda's panel draws its content, as Roomy's browser.
    static let minPanel: CGFloat = 320

    /// The window's narrowest width: the rail, a list panel at its minimum, the document's 360, the gutters, and the
    /// Agenda's panel at its minimum while it's shown.
    static func windowMinWidth(compact: Bool, agendaPanel: Bool) -> CGFloat {
        fixedWidth(compact: compact, agendaPanel: agendaPanel) + minPanel * (agendaPanel ? 2 : 1)
    }

    /// The width the rail, the document's 360 and the gutters take, leaving the rest to the panels.
    private static func fixedWidth(compact: Bool, agendaPanel: Bool) -> CGFloat {
        let gutter = WorkspaceView.gutter
        return (compact ? compactRail : comfortableRail) + gutter + 360 + gutter + (agendaPanel ? gutter : 0)
    }

    /// The panels' drawn widths in `total`: the Agenda's panel gives way first, then the list panel, each down to
    /// `minPanel`. Without an Agenda panel its width is 0.
    static func drawnWidths(list: CGFloat, agenda: CGFloat?, fixed: CGFloat, total: CGFloat) -> (list: CGFloat, agenda: CGFloat) {
        guard total > 0 else { return (list, agenda ?? 0) }
        var excess = fixed + list + (agenda ?? 0) - total
        var agendaDrawn = agenda ?? 0
        if agenda != nil, excess > 0 {
            let cut = min(excess, agendaDrawn - minPanel)
            agendaDrawn -= max(cut, 0)
            excess -= max(cut, 0)
        }
        let listDrawn = excess > 0 ? max(list - excess, minPanel) : list
        return (listDrawn, agendaDrawn)
    }

    private var gutter: CGFloat { WorkspaceView.gutter }
    private var compact: Bool { model.layout == .compact }
    private var railWidth: CGFloat { compact ? Self.compactRail : Self.comfortableRail }

    /// The section the list panel shows: the Agenda gives way to Tasks once it's a panel.
    private var section: RailSection {
        model.railSection == .agenda && model.agendaInSidePanel ? .tasks : model.railSection
    }

    private var agendaPanelShown: Bool { model.agendaInSidePanel && model.agendaPanelOpen }

    /// Trash takes the list panel and the document column together.
    private var wide: Bool { section == .trash }

    private var fixedWidth: CGFloat { Self.fixedWidth(compact: compact, agendaPanel: agendaPanelShown) }

    /// The panels' widths as drawn, clamped to the window's width.
    private var drawn: (list: CGFloat, agenda: CGFloat) {
        Self.drawnWidths(list: listWidth, agenda: agendaPanelShown ? agendaWidth : nil, fixed: fixedWidth, total: totalWidth)
    }

    /// The width a drag leaves for the list panel or the Agenda's panel, keeping the document's 360.
    private var spareWidth: CGFloat { totalWidth - fixedWidth - drawn.list - (agendaPanelShown ? drawn.agenda : 0) }

    /// Widens the window, keeping its leading edge, when the panels' minimums need more than it has.
    private func widenWindow(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), let content = window.contentView else { return }
        let needed = Self.windowMinWidth(compact: compact, agendaPanel: agendaPanelShown) - content.frame.width
        guard needed > 0 else { return }
        var frame = window.frame
        frame.size.width += needed
        window.setFrame(frame, display: true, animate: false)
    }

    var body: some View {
        Group {
            if model.state == .ready, model.hasItems || model.domain == .trash {
                columns
            } else {
                HStack(spacing: 0) {
                    railColumn
                    WorkspaceView(model: model, bandInset: max(0, SidebarSplitView.windowButtonsWidth - railWidth))
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { totalWidth = $0 }
        .background(theme.color(\.side))
        .ignoresSafeArea(.container, edges: .top)
        .background(WindowReader {
            windowButtons.centre(in: $0)
            widenWindow($0)
        })
        .background(ScreenAnchorReader(anchor: anchor))
        .onAppear { watchBack() }
        .onDisappear { stopWatchingBack() }
        .onChange(of: Self.windowMinWidth(compact: compact, agendaPanel: agendaPanelShown)) {
            if let window = anchor.window { widenWindow(window) }
        }
        .onChange(of: model.searchFocusRequest) {
            model.railSection = .search
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: 0) {
            if compact {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        WindowBand().frame(width: railWidth)
                        listHeader.padding(.leading, max(0, SidebarSplitView.windowButtonsWidth - railWidth))
                    }
                    .frame(height: WorkspaceView.bandHeight)
                    HStack(alignment: .top, spacing: 0) {
                        RailView(model: model, compact: true, section: section)
                            .frame(width: railWidth)
                        listContent.insetPanel()
                    }
                }
                .frame(width: wide ? nil : railWidth + drawn.list)
            } else {
                railColumn
                VStack(spacing: 0) {
                    listHeader.frame(height: WorkspaceView.bandHeight)
                    listContent.insetPanel()
                }
                .frame(width: wide ? nil : drawn.list)
            }
            if !wide {
                resizeHandle($listWidth, drawn: drawn.list, min: Self.minPanel, sign: 1)
                VStack(spacing: 0) {
                    documentBand
                    Group {
                        if section == .files { AttachmentDetail(model: model) } else { DocumentPane(model: model) }
                    }
                    .insetPanel()
                }
            }
            if agendaPanelShown {
                HStack(spacing: 0) {
                    resizeHandle($agendaWidth, drawn: drawn.agenda, min: Self.minPanel, sign: -1)
                    VStack(spacing: 0) {
                        agendaBand
                        agendaList.insetPanel().environment(\.inAgendaPanel, true)
                    }
                    .frame(width: drawn.agenda)
                }
                .transition(.move(edge: .trailing))
            }
        }
        .padding(.trailing, gutter)
        .padding(.bottom, gutter)
        .foregroundStyle(theme.color(\.fg))
        .font(.system(size: 13))
        .taskDragContainer(model)
    }

    /// A gutter that drags to resize the panel at its leading (`sign` 1) or trailing (`sign` -1) side, from `min` to
    /// the width that leaves the document 360.
    private func resizeHandle(_ width: Binding<CGFloat>, drawn current: CGFloat, min lower: CGFloat, sign: CGFloat) -> some View {
        Color.clear
            .frame(width: gutter)
            .contentShape(.rect)
            .pointerStyle(.columnResize)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let start = dragStart ?? (current, Swift.max(lower, current + spareWidth))
                    dragStart = start
                    width.wrappedValue = Swift.min(Swift.max(round(start.width + sign * drag.translation.width), lower), start.upper)
                }
                .onEnded { _ in dragStart = nil })
    }

    /// Comfortable's rail under its own band, which holds the window's buttons.
    private var railColumn: some View {
        VStack(spacing: 0) {
            WindowBand()
            RailView(model: model, compact: compact, section: section)
        }
        .frame(width: railWidth)
    }

    // MARK: List panel

    /// Whether Tasks, Tags or Notes shows its root list rather than a page.
    private var showsRoot: Bool {
        guard !model.listAtRoot else { return true }
        return switch (section, model.domain) {
        case (.tasks, .loose), (.tasks, .project), (.tasks, .area), (.tags, .tag), (.notes, .folder): false
        default: true
        }
    }

    private var sectionTitle: String {
        switch section {
        case .tasks: "Tasks"
        case .tags: "Tags"
        case .notes: "Notes"
        default: ""
        }
    }

    /// A two-pane Notes page's parent folder, when it isn't the vault's top.
    private var parentFolder: String? {
        guard section == .notes, !showsRoot, case let .folder(path) = model.domain else { return nil }
        let parent = Vault.folder(of: path)
        return parent.isEmpty ? nil : parent
    }

    /// The list's band: ‹ the section's name (or a folder page's parent folder) over a page, empty over a root list or
    /// Search, else Back and Forward.
    @ViewBuilder private var listHeader: some View {
        switch section {
        case .tasks, .tags, .notes:
            HStack(spacing: 0) {
                if !showsRoot {
                    let back = parentFolder.map { ($0 as NSString).lastPathComponent } ?? sectionTitle
                    Button { goBack() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 12, weight: .medium))
                            Text(back)
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(theme.color(\.muted))
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                        .contentShape(.rect(cornerRadius: 7))
                        .hoverFill(\.border)
                    }
                    .buttonStyle(.plain)
                    .help("Back to \(back)")
                    .padding(.leading, 10)
                }
                WindowBand()
            }
        case .search:
            WindowBand()
        default:
            BackForwardButtons(model: model)
        }
    }

    @ViewBuilder private var listContent: some View {
        switch section {
        case .search: searchList
        case .agenda: agendaList
        case .tasks, .tags, .notes:
            // The panel stays put and clips the list sliding inside it.
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    if showsRoot {
                        SidebarView(model: model, list: section == .tasks ? .projects : section == .tags ? .tags : .notes)
                    } else {
                        pageList
                    }
                }
                .id(showsRoot ? nil : model.domain)
                .transition(reduceMotion ? .opacity : .push(from: .leading))
            }
        case .logbook: LogbookView(model: model)
        case .files: AttachmentsBrowser(model: model)
        case .trash: TrashView(model: model)
        }
    }

    // MARK: Back

    /// ‹, a swipe or the mouse's back button: from a page to its parent folder's page or the section's root list,
    /// sliding as Roomy's sidebar views do.
    private func goBack() {
        withAnimation(.sidebarSlide) {
            if let parentFolder { model.show(.folder(parentFolder)) } else { model.backToRoot() }
        }
    }

    /// Whether a swipe to the right, or the mouse's back button, with the pointer at `x` goes back: over the rail and
    /// list panel (left of `listEdge`) while `onPage`.
    static func goesBack(x: CGFloat, listEdge: CGFloat, onPage: Bool) -> Bool {
        onPage && x < listEdge
    }

    /// Whether the pointer at `x` in the window would go back now.
    private func goesBack(at x: CGFloat) -> Bool {
        guard [.tasks, .tags, .notes].contains(section) else { return false }
        return Self.goesBack(x: x, listEdge: railWidth + drawn.list, onPage: !showsRoot)
    }

    /// Two-finger swipes to the right and the mouse's back button (button 3) over the rail and list panel.
    private func watchBack() {
        stopWatchingBack()
        swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            MainActor.assumeIsolated {
                guard let window = anchor.window, event.window === window,
                      swipe.track(event.phase, dx: SidebarSwipe.fingersDX(event), dy: event.scrollingDeltaY) == .right,
                      goesBack(at: event.locationInWindow.x), !SidebarSwipe.scrollsLeft(event) else { return }
                goBack()
            }
            return event
        }
        mouseButtonMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { event in
            let (button, x, eventWindow) = (event.buttonNumber, event.locationInWindow.x, event.window)
            let used = MainActor.assumeIsolated {
                guard let window = anchor.window, eventWindow === window, button == 3, goesBack(at: x) else { return false }
                goBack()
                return true
            }
            return used ? nil : event
        }
    }

    private func stopWatchingBack() {
        for monitor in [swipeMonitor, mouseButtonMonitor].compactMap({ $0 }) { NSEvent.removeMonitor(monitor) }
        swipeMonitor = nil
        mouseButtonMonitor = nil
    }

    /// The page a root list opened.
    @ViewBuilder private var pageList: some View {
        switch model.domain {
        case .loose:
            TaskListView(model: model).id(AppModel.Domain.loose)
        case let .project(path):
            if let project = model.index[path] {
                ProjectBrowserView(model: model, project: project)
            } else {
                EmptyState(systemImage: "questionmark.folder", title: "Project not found",
                           message: "This project’s file is no longer in the folder.")
            }
        case let .area(path):
            if let area = model.index[path] {
                AreaBrowserView(model: model, area: area)
            } else {
                EmptyState(systemImage: "questionmark.folder", title: "Area not found",
                           message: "This area’s file is no longer in the folder.")
            }
        case let .tag(path):
            TagBrowserView(model: model, path: path).id(model.domain)
        case let .folder(path):
            FolderBrowserView(model: model, folder: path).id(model.domain)
        default:
            EmptyView()
        }
    }

    /// The search field, then the results once something is typed.
    private var searchList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(theme.color(\.muted))
                    .accessibilityHidden(true)
                TextField("Search files", text: Binding { model.searchText } set: { model.searchText = $0 })
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onExitCommand { model.searchText = "" }
                    .searchFieldKeys(model)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(theme.color(\.surface), in: .rect(cornerRadius: 7))
            .padding(.horizontal, 12)
            .padding(.top, 12)
            if model.isSearching {
                SearchResultsView(model: model)
            } else {
                Spacer()
            }
        }
        .onAppear { searchFocused = true }
    }

    @ViewBuilder private var agendaList: some View {
        switch model.agendaSelection {
        case let .day(day): AgendaDayList(model: model, day: day)
        case let .week(week): AgendaWeekList(model: model, week: week)
        }
    }

    // MARK: Document and Agenda bands

    /// The tab strip, then the Agenda panel's toggle while the panel is closed.
    private var documentBand: some View {
        HStack(spacing: 0) {
            TabStrip(model: model)
            if model.agendaInSidePanel, !model.agendaPanelOpen {
                agendaToggle.padding(.horizontal, 6)
            }
        }
        .frame(height: WorkspaceView.bandHeight)
    }

    private var agendaBand: some View {
        HStack(spacing: 0) {
            WindowBand()
            agendaToggle.padding(.trailing, 4)
        }
        .frame(height: WorkspaceView.bandHeight)
    }

    private var agendaToggle: some View {
        Button { withMotion(.sidebarSlide) { model.agendaPanelOpen.toggle() } } label: {
            Image(systemName: "sidebar.right")
                .font(.system(size: 14))
                .foregroundStyle(theme.color(\.muted))
                .frame(width: 28, height: 28)
                .contentShape(.rect(cornerRadius: 7))
                .hoverFill(\.border)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.agendaPanelOpen ? "Hide Agenda" : "Show Agenda")
        .help(model.agendaPanelOpen ? "Hide Agenda" : "Show Agenda")
    }
}

/// The rail: each section an icon, with its name under it in Comfortable or as its tooltip in Compact; the picked one
/// on `surface` in its tint.
private struct RailView: View {
    let model: AppModel
    let compact: Bool
    let section: RailSection
    @State private var vaultAnchor = ScreenAnchor()
    @Environment(\.theme) private var theme
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 4) {
            item(.search, "Search", tint: \.muted, icon: symbol("magnifyingglass"))
            if !model.agendaInSidePanel {
                item(.agenda, "Agenda", tint: AppModel.Domain.agenda.tint, icon: symbol(AppModel.Domain.agenda.systemImage))
            }
            item(.tasks, "Tasks", tint: \.doing) { tint in AnyView(AreaIcon(size: compact ? 16 : 18, tint: tint)) }
            item(.tags, "Tags", tint: \.accent, icon: symbol("tag"))
            item(.notes, "Notes", tint: \.link, icon: symbol("doc.text"))
            Spacer(minLength: 8)
            item(.logbook, "Logbook", tint: AppModel.Domain.logbook.tint, icon: symbol(AppModel.Domain.logbook.systemImage))
            item(.files, AppModel.Domain.attachments.title, tint: AppModel.Domain.attachments.tint,
                 icon: symbol(AppModel.Domain.attachments.systemImage))
            item(.trash, "Trash", tint: AppModel.Domain.trash.tint, icon: symbol(AppModel.Domain.trash.systemImage))
            vaultButton
            button("Settings", help: "Settings (⌘,)", action: { openSettings() }) {
                Image(systemName: "gearshape").font(.system(size: compact ? 15 : 17)).foregroundStyle(theme.color(\.muted))
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: VaultMenu.shared.request) {
            if vaultAnchor.window?.isMainWindow == true { VaultMenu.shared.toggle(model: model, anchor: vaultAnchor) }
        }
    }

    private func symbol(_ name: String) -> (KeyPath<Theme, NSColor>) -> AnyView {
        { tint in AnyView(Image(systemName: name).font(.system(size: compact ? 15 : 17)).foregroundStyle(theme.color(tint))) }
    }

    private func item(_ value: RailSection, _ title: String, tint: KeyPath<Theme, NSColor>,
                      icon: @escaping (KeyPath<Theme, NSColor>) -> AnyView) -> some View {
        let on = section == value
        return button(title, help: title, selected: on, action: { model.pick(value) }) { icon(on ? tint : \.muted) }
    }

    /// The vault switcher: the folder's cloud or folder, `done` while Ta Da watches it, opening the vault menu.
    private var vaultButton: some View {
        button("Vault", help: "\(model.isWatching ? "Watching" : "Not watching") · \(model.folderDisplayName) (⇧⌘O)",
               action: { VaultMenu.shared.toggle(model: model, anchor: vaultAnchor) }) {
            Image(systemName: model.isInICloud ? "icloud" : "folder")
                .font(.system(size: compact ? 14 : 16))
                .foregroundStyle(theme.color(model.isWatching ? \.done : \.muted))
        }
        .background(ScreenAnchorReader(anchor: vaultAnchor))
    }

    private func button(_ title: String, help: String, selected: Bool = false, action: @escaping () -> Void,
                        @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            Group {
                if compact {
                    icon().frame(width: 28, height: 28)
                } else {
                    VStack(spacing: 3) {
                        icon().frame(height: 20)
                        Text(title)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(theme.color(selected ? \.strong : \.muted))
                    }
                    .frame(width: 66)
                    .padding(.vertical, 6)
                }
            }
            .hoverFill(\.border, radius: compact ? 7 : 8, isOn: !selected)
            .background(selected ? theme.color(\.surface) : .clear, in: .rect(cornerRadius: compact ? 7 : 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
