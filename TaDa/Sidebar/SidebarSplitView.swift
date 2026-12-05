// The window's sidebar column beside the workspace, under the window's hidden title bar: each column's top is a band
// in the title bar's row, the sidebar's holding the window's buttons and the sidebar button. When the window is too
// narrow for both, the sidebar hides, and the sidebar button (or View ▸ Toggle Sidebar) floats it over the workspace
// until a click elsewhere or a pick in it.
// While the sidebar is hidden, a two-finger swipe to the right floats it too; a swipe to the left hides a floating
// sidebar. Over the docked sidebar a swipe switches Projects (right) and Tags (left), as the mouse's back and forward
// buttons do over the docked or floating sidebar.
#if os(macOS)
import SwiftUI

struct SidebarSplitView: View {
    let model: AppModel
    @State private var state = SidebarState()
    @State private var sidebarWidth: CGFloat = 240
    @State private var anchor = ScreenAnchor()
    @State private var swipe = SidebarSwipe()
    @State private var swipeMonitor: Any?
    @State private var mouseButtonMonitor: Any?
    @State private var windowButtons = WindowButtons()

    /// The window's buttons, at the band's leading edge.
    static let windowButtonsWidth: CGFloat = 76

    private var docked: Bool { state.columns != .detailOnly }

    var body: some View {
        HStack(spacing: 0) {
            if docked {
                VStack(spacing: 0) {
                    WindowBand()
                    SidebarView(model: model)
                }
                .frame(width: sidebarWidth)
                .background(model.theme.color(\.side))
                .overlay(alignment: .trailing) { resizeHandle }
                .transition(Motion.transition(.move(edge: .leading)))
            }
            WorkspaceView(model: model, bandInset: docked ? 0 : Self.windowButtonsWidth + 36 - WorkspaceView.gutter,
                          leadingGutter: !docked)
        }
        .overlay(alignment: .topLeading) {
            toggleButton
                .frame(height: WorkspaceView.bandHeight)
                .padding(.leading, docked ? sidebarWidth - 38 : Self.windowButtonsWidth)
        }
        .overlay(alignment: .leading) { floatingSidebar }
        .ignoresSafeArea(.container, edges: .top)
        .background(ScreenAnchorReader(anchor: anchor))
        .background(WindowReader { window in
            windowButtons.centre(in: window)
            fit(width: window.frame.width)
        })
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { note in
            if let window = note.object as? NSWindow, window === anchor.window { fit(width: window.frame.width) }
        }
        .onAppear { watchSwipes() }
        .onDisappear { stopWatchingSwipes() }
        .onChange(of: state.columns) { slide(to: state.columnsChanged()) }
        .onChange(of: model.sidebarToggleRequest) { slide(to: state.toggle()) }
        .onChange(of: model.searchFocusRequest) { state.searchRequested() }
        .onChange(of: VaultMenu.shared.request) { state.vaultMenuRequested() }
        .onChange(of: model.domain) { state.floats = false }
    }

    /// The sidebar button: in the sidebar's band, or after the window's buttons while the sidebar is hidden.
    private var toggleButton: some View {
        Button { slide(to: state.toggle()) } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14))
                .foregroundStyle(model.theme.color(\.muted))
                .frame(width: 28, height: 28)
                .contentShape(.rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Toggle Sidebar")
        .help(docked ? "Hide Sidebar" : state.floats ? "Hide Sidebar" : "Show Sidebar")
    }

    /// Drags the sidebar's trailing edge, from 200 to 340 wide.
    private var resizeHandle: some View {
        Color.clear
            .frame(width: 6)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { sidebarWidth = min(max(round($0.location.x), 200), 340) })
    }

    /// The sidebar over the workspace, sliding in from the left, with a click anywhere else hiding it.
    private var floatingSidebar: some View {
        ZStack(alignment: .leading) {
            if state.floats {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { state.floats = false }
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    WindowBand()
                    SidebarView(model: model, focusesSearch: state.floatsForSearch, opensVaultMenu: state.floatsForVaultMenu) { state.floats = false }
                }
                .frame(width: sidebarWidth)
                .background { model.theme.color(\.side).ignoresSafeArea() }
                .overlay(alignment: .trailing) { Hairline(axis: .vertical).ignoresSafeArea() }
                .shadow(color: .black.opacity(0.18), radius: 16)
                .transition(Motion.transition(.move(edge: .leading)))
            }
        }
        .animation(Motion.animation(.sidebarSlide), value: state.floats)
    }

    /// Hides the sidebar when the window is too narrow for it, as it opens or resizes, and shows it again when there's
    /// room.
    private func fit(width: CGFloat) {
        slide(to: state.fit(narrow: width < sidebarWidth + WorkspaceView.minWidth))
    }

    /// Slides the docked sidebar in or out to `columns`, if there are any.
    private func slide(to columns: NavigationSplitViewVisibility?) {
        guard let columns else { return }
        withMotion(.sidebarSlide) { state.columns = columns }
    }

    /// Two-finger swipes, for `SidebarState.swiped` or the sidebar's view, and the mouse's back (button 3) and forward
    /// (button 4) buttons over the sidebar.
    private func watchSwipes() {
        stopWatchingSwipes()
        swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            MainActor.assumeIsolated {
                guard let window = anchor.window, event.window === window,
                      let direction = swipe.track(event.phase, dx: SidebarSwipe.fingersDX(event), dy: event.scrollingDeltaY)
                else { return }
                if state.switchesViews(overSidebar: event.locationInWindow.x < sidebarWidth, swiping: true) {
                    model.sidebarMode = direction == .left ? model.sidebarMode.next : model.sidebarMode.previous
                } else {
                    state.swiped(direction) { SidebarSwipe.scrollsLeft(event) }
                }
            }
            return event
        }
        mouseButtonMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { event in
            let (button, x, eventWindow) = (event.buttonNumber, event.locationInWindow.x, event.window)
            let used = MainActor.assumeIsolated {
                guard let window = anchor.window, eventWindow === window, [3, 4].contains(button),
                      state.switchesViews(overSidebar: x < sidebarWidth, swiping: false) else { return false }
                model.sidebarMode = button == 3 ? model.sidebarMode.previous : model.sidebarMode.next
                return true
            }
            return used ? nil : event
        }
    }

    private func stopWatchingSwipes() {
        for monitor in [swipeMonitor, mouseButtonMonitor].compactMap({ $0 }) { NSEvent.removeMonitor(monitor) }
        swipeMonitor = nil
        mouseButtonMonitor = nil
    }
}

/// A column's band in the title bar's row, empty: it drags the window.
struct WindowBand: View {
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: WorkspaceView.bandHeight)
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }
}

/// Keeps the window's close, minimise and zoom buttons centred in the bands' row, moving them again after AppKit lays
/// them or the title bar out, at once and once more after.
@MainActor final class WindowButtons {
    private var observers: [NSObjectProtocol] = []

    func centre(in window: NSWindow) {
        guard observers.isEmpty else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        let views = buttons + [buttons.first?.superview].compactMap { $0 }
        for view in views {
            view.postsFrameChangedNotifications = true
            observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view,
                                                                    queue: nil) { _ in
                MainActor.assumeIsolated {
                    buttons.forEach(Self.centre)
                    // AppKit lays out a button after its moved neighbour without telling; this catches it.
                    Task { buttons.forEach(Self.centre) }
                }
            })
        }
        buttons.forEach(Self.centre)
    }

    private static func centre(_ button: NSButton) {
        guard let bar = button.superview, button.window?.styleMask.contains(.fullScreen) == false else { return }
        let fromTop = (WorkspaceView.bandHeight - button.frame.height) / 2
        let y = bar.isFlipped ? fromTop : bar.bounds.height - fromTop - button.frame.height
        if button.frame.origin.y != y { button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: y)) }
    }
}

/// Hands over the window its view joins. Clicks pass through it.
private struct WindowReader: NSViewRepresentable {
    let joined: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView { WindowView(joined: joined) }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class WindowView: NSView {
        let joined: (NSWindow) -> Void

        init(joined: @escaping (NSWindow) -> Void) {
            self.joined = joined
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            if let window { joined(window) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

extension Animation {
    /// The sidebar's slide, and the sidebar lists' sliding past each other.
    static let sidebarSlide = Animation.snappy(duration: 0.25)
}
#endif

extension AppModel.SidebarMode {
    /// Tasks, Tags, Notes: 0, 1, 2.
    var position: Int {
        switch self {
        case .projects: 0
        case .tags: 1
        case .notes: 2
        }
    }

    /// Tasks → Tags → Notes; Notes stays.
    var next: Self {
        switch self {
        case .projects: .tags
        case .tags, .notes: .notes
        }
    }

    /// Notes → Tags → Tasks; Tasks stays.
    var previous: Self {
        switch self {
        case .notes: .tags
        case .tags, .projects: .projects
        }
    }
}
