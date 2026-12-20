// The file menu: a compact themed menu of file actions in a borderless panel, opened by a right-click on an area,
// project, task or note. Rows add it with `.fileMenu(model, path:)`. A task's or project's menu starts with its status boxes. On one
// file's row it starts with New Tab and New Background Tab. A note's menu (also its page's Note ▾) has Convert ▸ Task,
// Project and Area, Tags and Move to Folder (a row's), Copy, Reveal in Finder and Delete. Move, Schedule, Deadline,
// Tags (one file), then Convert ▸ Project or Note (one task), Copy, Reveal in Finder and Delete for tasks and projects, a
// project's with New Task in it first; New Task
// and New Project in it, Area File, Tags, Copy, Reveal in Finder and Delete for an area; Restore, Copy, Reveal in Finder
// and Delete Forever in Trash. A background's menu (`actionMenu(..., ringed: false)`) draws no ring; the Tasks list's has New Area,
// New Project and New Task, the Agenda's New Task, and a project or area heading in the Agenda has New Task in it. Copy ▸ copies markdown links, or the paths from the vault folder or from the system root.
#if os(macOS)
import SwiftUI
import AppKit
import TaDaCore

extension View {
    /// Opens the file menu on a right-click or control-click, and rings the row while it's open.
    func fileMenu(_ model: AppModel, path: String, cornerRadius: CGFloat = 7) -> some View {
        modifier(FileMenuTrigger(model: model, path: path, cornerRadius: cornerRadius))
    }

    /// Opens a menu of `actions` the same way, for something that isn't a file, such as a notes folder. `target` names
    /// it in `model.menuTarget` while the menu is open. A background's menu is `ringed: false`.
    func actionMenu(_ model: AppModel, target: String, cornerRadius: CGFloat = 7, ringed: Bool = true,
                    actions: @escaping () -> [FileMenuAction]) -> some View {
        modifier(FileMenuTrigger(model: model, path: target, cornerRadius: cornerRadius, ringed: ringed, actions: actions))
    }
}

/// One row of the file menu.
struct FileMenuAction: PopupMenuItem {
    let title: String
    let systemImage: String
    let shortcut: String
    var isDestructive = false
    /// Drawn after a divider.
    var startsGroup = false
    /// Drawn dimmed and not picked.
    var isEnabled = true
    /// Opens beside the row, which then doesn't run.
    var submenu: [PopupMenuSection<FileMenuAction>] = []
    let run: () -> Void

    /// Move (to a project or area for tasks, to an area for projects), Schedule, Deadline, Tags (only when the
    /// menu acts on one file), then Convert ▸ Project or Note (one task that isn't logged), Copy, Reveal in Finder and Delete
    /// for a file in the folder; Restore, Copy, Reveal in Finder and Delete Forever for one in `.trash/`. A
    /// right-click on a picked file acts on every picked file. Move, Schedule, Deadline and Tags open their menu at `point` (screen coordinates) in `window`, else under
    /// the row or the open file's chip.
    static func actions(for path: String, model: AppModel, at point: CGPoint? = nil, in window: NSWindow? = nil) -> [FileMenuAction] {
        if let area = model.index[path], area.properties.kind == .area {
            return areaActions(for: area, model: model, at: point, in: window)
        }
        if model.index[path]?.properties.kind == .note {
            return noteActions(for: path, model: model, onRow: true, at: point, in: window)
        }
        guard path.hasPrefix(Vault.trashFolder + "/") else {
            let paths = model.multiSelection.contains(path) ? model.multiSelection.sorted() : [path]
            let isProject = model.index[path]?.properties.kind == .project
            let moved = isProject ? model.areaTargets(for: path) : model.moveTargets(for: path)
            let move = FileMenuAction(title: "Move",
                                      systemImage: "folder", shortcut: "⌘P") {
                let items = moved.compactMap { model.index[$0] }
                if let point, let window {
                    let rect = CGRect(origin: point, size: .zero)
                    if isProject {
                        PropertyPicker.shared.pickArea(of: items, model: model, below: rect, gap: 0, in: window, ringing: path)
                    } else {
                        PropertyPicker.shared.pickProject(of: items, model: model, below: rect, gap: 0, in: window, ringing: path)
                    }
                } else {
                    model.propertyMenuRequest = AppModel.PropertyMenuRequest(menu: isProject ? .area : .project, paths: moved,
                                                                             anchor: path, onChip: model.selection == path)
                }
            }
            let files = model.dateTargets(for: path)
            func date(_ kind: AgendaEntry.Kind, title: String, shortcut: String) -> FileMenuAction {
                FileMenuAction(title: title, systemImage: kind.systemImage, shortcut: shortcut) {
                    if let point, let window {
                        PropertyPicker.shared.pickDate(kind, of: files.compactMap { model.index[$0] }, model: model,
                                                       below: CGRect(origin: point, size: .zero), gap: 0, in: window,
                                                       ringing: path)
                    } else {
                        model.propertyMenuRequest = AppModel.PropertyMenuRequest(menu: .date(kind), paths: files,
                                                                                 anchor: path, onChip: model.selection == path)
                    }
                }
            }
            let schedule = date(.due, title: "Schedule", shortcut: "⌘S")
            let deadline = date(.deadline, title: "Deadline", shortcut: "⌘D")
            let delete = FileMenuAction(title: "Delete",
                                        systemImage: "trash", shortcut: "⌘⌫", isDestructive: true) {
                Task { await model.moveToTrash(paths) }
            }
            var convert: [FileMenuAction] = []
            if paths.count == 1, let task = model.index[path], task.properties.kind == .task, !task.isLogged {
                convert = [FileMenuAction(title: "Convert", systemImage: "arrow.triangle.2.circlepath", shortcut: "", submenu: [
                    PopupMenuSection(items: [
                        FileMenuAction(title: "Project", systemImage: "checklist", shortcut: "") {
                            model.convertRequest = AppModel.ConvertRequest(path: path, kind: .project)
                        },
                        FileMenuAction(title: "Note", systemImage: "doc.text", shortcut: "") {
                            Task { await model.convert(path, to: .note) }
                        },
                    ]),
                ]) {}]
            }
            var fileActions = convert + [copyMenu(paths, model: model), reveal(paths, model: model), delete]
            fileActions[0].startsGroup = true
            let creates = paths.count == 1 && isProject ? model.index[path].map { [newTask(in: $0, model: model)] } ?? [] : []
            let actions = creates + (moved.isEmpty ? [] : [move]) + [schedule, deadline] + (paths.count == 1 ? [tags(path, model: model, at: point, in: window)] : []) + fileActions
            return paths.count == 1 ? withTabs(path, model: model, actions) : actions
        }
        let paths = model.trashSelection.contains(path) ? model.trashSelection : [path]
        return [
            FileMenuAction(title: "Restore", systemImage: "arrow.counterclockwise", shortcut: "⌘⌫") {
                Task { await model.restore(paths) }
            },
            copyMenu(paths.sorted(), model: model),
            reveal(paths.sorted(), model: model),
            FileMenuAction(title: "Delete Forever", systemImage: "xmark.bin", shortcut: "⌥⌘⌫",
                           isDestructive: true, startsGroup: true) {
                Task { await model.discard(paths) }
            },
        ]
    }

    /// Convert ▸ Task, Project and Area, each with its kind's icon and the folder it goes to; on a row, Tags and Move to Folder (when
    /// there's a folder to move to); then Copy, Reveal in Finder and Delete. A right-click on a picked note copies the
    /// paths of, reveals or trashes every picked file. Without a point (VoiceOver's actions), Tags opens the note first and Move to Folder
    /// is left out.
    static func noteActions(for path: String, model: AppModel, onRow: Bool, at point: CGPoint?, in window: NSWindow?) -> [FileMenuAction] {
        let paths = onRow && model.multiSelection.contains(path) ? model.multiSelection.sorted() : [path]
        let trash = FileMenuAction(title: "Delete",
                                   systemImage: "trash", shortcut: "⌘⌫", isDestructive: true, startsGroup: paths.count == 1) {
            Task { await model.moveToTrash(paths) }
        }
        guard paths.count == 1 else { return [copyMenu(paths, model: model), reveal(paths, model: model), trash] }
        let targets: [FileMenuAction] = [(Item.Kind.task, "Task", "checkmark.square", Vault.taskFolder),
                                         (.project, "Project", "checklist", Vault.projectFolder),
                                         (.area, "Area", "cube", Vault.areaFolder)].map { kind, name, icon, folder in
            FileMenuAction(title: name, systemImage: icon, shortcut: folder + "/") {
                model.convertRequest = AppModel.ConvertRequest(path: path, kind: kind)
            }
        }
        var actions = [FileMenuAction(title: "Convert", systemImage: "arrow.triangle.2.circlepath", shortcut: "",
                                      submenu: [PopupMenuSection(items: targets)]) {}]
        if onRow {
            // Without a row to open it under, the note's page opens and its Tags row takes the request.
            var tagsAction = point != nil ? tags(path, model: model, at: point, in: window)
                : FileMenuAction(title: "Tags", systemImage: "tag", shortcut: "⌘T") {
                    model.selection = path
                    model.propertyMenuRequest = AppModel.PropertyMenuRequest(menu: .tags, paths: [path], anchor: path, onChip: true)
                }
            tagsAction.startsGroup = true
            actions.append(tagsAction)
            let folders = moveTargets(for: path, model: model)
            if let point, let window, !folders.isEmpty {
                actions.append(FileMenuAction(title: "Move to Folder", systemImage: "folder", shortcut: "") {
                    showFolders(folders, for: path, model: model, at: point, in: window)
                })
            }
        }
        var copyAction = copyMenu([path], model: model)
        copyAction.startsGroup = true
        let files = [copyAction, reveal([path], model: model), trash]
        return onRow ? withTabs(path, model: model, actions + files) : actions + files
    }

    /// New Tab and New Background Tab, then `actions` after a divider.
    private static func withTabs(_ path: String, model: AppModel, _ actions: [FileMenuAction]) -> [FileMenuAction] {
        var rest = actions
        if !rest.isEmpty { rest[0].startsGroup = true }
        return [
            FileMenuAction(title: "New Tab", systemImage: "plus.square.on.square", shortcut: "") {
                model.openInNewTab(path, background: false)
            },
            FileMenuAction(title: "New Background Tab", systemImage: "square.on.square", shortcut: "") {
                model.openInNewTab(path, background: true)
            },
        ] + rest
    }

    /// The folders a note can move to: Loose, then the tree, indented, less its own folder.
    static func moveTargets(for path: String, model: AppModel) -> [(path: String, title: String)] {
        func rows(_ nodes: [FolderNode], depth: Int) -> [(path: String, title: String)] {
            nodes.flatMap { [($0.path, String(repeating: "   ", count: depth) + $0.name)] + rows($0.children, depth: depth + 1) }
        }
        let current = Vault.folder(of: path)
        return ([("", "Loose")] + rows(model.folderTree, depth: 0)).filter { $0.path != current }
    }

    /// A menu of `folders` that moves the note at `path` to the one picked.
    private static func showFolders(_ folders: [(path: String, title: String)], for path: String, model: AppModel,
                                    at point: CGPoint, in window: NSWindow) {
        let actions = folders.map { folder in
            FileMenuAction(title: folder.title, systemImage: folder.path.isEmpty ? "tray" : "folder", shortcut: "") {
                Task { await model.moveNote(path, to: folder.path) }
            }
        }
        model.menuTarget = path
        FileMenu.shared.show(actions, at: point, in: window, theme: model.theme) { model.menuTarget = nil }
    }

    /// New Task in the project or area `parent`: its page opens first, so the file lands there.
    static func newTask(in parent: Item, model: AppModel) -> FileMenuAction {
        FileMenuAction(title: "New Task in \(parent.title)", systemImage: "plus", shortcut: "") {
            model.show(parent.properties.kind == .area ? .area(parent.path) : .project(parent.path))
            Task { await model.newTask() }
        }
    }

    /// New Task in Loose tasks, from the Tasks list or the Agenda. In the Agenda it's due on the picked day.
    static func newLooseTask(model: AppModel, inAgenda: Bool = false) -> FileMenuAction {
        FileMenuAction(title: "New Task", systemImage: "plus", shortcut: "") {
            if !inAgenda { model.show(.loose) }
            model.selection = nil
            Task { await model.newTask() }
        }
    }

    /// New Area, New Project and New Task, the Tasks list's background menu; the project and task are loose.
    static func newTaskFiles(model: AppModel) -> [FileMenuAction] {
        [
            FileMenuAction(title: "New Area", systemImage: "plus", shortcut: "") {
                Task { await model.newArea() }
            },
            FileMenuAction(title: "New Project", systemImage: "plus", shortcut: "") {
                model.show(.loose)
                Task { await model.newProject() }
            },
            newLooseTask(model: model),
        ]
    }

    /// An area's page opens before a new file is made in it, so the file lands there.
    private static func areaActions(for area: Item, model: AppModel, at point: CGPoint?, in window: NSWindow?) -> [FileMenuAction] {
        withTabs(area.path, model: model, [
            newTask(in: area, model: model),
            FileMenuAction(title: "New Project in \(area.title)", systemImage: "plus", shortcut: "") {
                model.show(.area(area.path))
                Task { await model.newProject() }
            },
            FileMenuAction(title: "Area File", systemImage: "doc", shortcut: "", startsGroup: true) {
                model.open(area.path)
            },
            tags(area.path, model: model, at: point, in: window),
            copyMenu([area.path], model: model),
            reveal([area.path], model: model),
            FileMenuAction(title: "Delete", systemImage: "trash", shortcut: "⌘⌫", isDestructive: true, startsGroup: true) {
                Task { await model.moveToTrash([area.path]) }
            },
        ])
    }

    /// Opens tagMenu for the file at `path`, at `point` in `window`, else under the row or the open file's chip.
    private static func tags(_ path: String, model: AppModel, at point: CGPoint?, in window: NSWindow?) -> FileMenuAction {
        FileMenuAction(title: "Tags", systemImage: "tag", shortcut: "⌘T") {
            guard let item = model.index[path] else { return }
            if let point, let window {
                PropertyPicker.shared.pickTags(of: item, model: model, below: CGRect(origin: point, size: .zero), gap: 0,
                                               in: window, ringing: path)
            } else {
                model.propertyMenuRequest = AppModel.PropertyMenuRequest(menu: .tags, paths: [path], anchor: path,
                                                                         onChip: model.selection == path)
            }
        }
    }

    /// Copy ▸ markdown link, path from vault folder or path from system root.
    private static func copyMenu(_ paths: [String], model: AppModel) -> FileMenuAction {
        FileMenuAction(title: "Copy", systemImage: "doc.on.clipboard", shortcut: "", submenu: [
            PopupMenuSection(items: [
                FileMenuAction(title: "markdown link", systemImage: "link", shortcut: "⇧⌘C") {
                    model.copyLinks(paths)
                },
                FileMenuAction(title: "path from vault folder", systemImage: "folder", shortcut: "") {
                    model.copyPaths(paths, fromRoot: false)
                },
                FileMenuAction(title: "path from system root", systemImage: "internaldrive", shortcut: "") {
                    model.copyPaths(paths, fromRoot: true)
                },
            ]),
        ]) {}
    }

    private static func reveal(_ paths: [String], model: AppModel) -> FileMenuAction {
        FileMenuAction(title: "Reveal in Finder", systemImage: "arrow.up.forward.square", shortcut: "") {
            model.revealInFinder(paths)
        }
    }
}

extension AppModel {
    /// Selects the files at `paths` in a Finder window.
    func revealInFinder(_ paths: [String]) {
        guard let vault, !paths.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(paths.map { vault.url(for: $0) })
    }

    /// Puts the paths of the files at `paths` on the pasteboard, one per line, from the vault folder or from the system
    /// root, and says so in a toast.
    func copyPaths(_ paths: [String], fromRoot: Bool) {
        guard let vault, !paths.isEmpty else { return }
        let lines = fromRoot ? paths.map { vault.url(for: $0).path(percentEncoded: false) } : paths
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        undoToast = UndoToast(message: "Copied \(paths.count) file \(paths.count == 1 ? "path" : "paths")", actionName: nil)
    }

    /// Puts a `[[…]]` link to each file at `paths` on the pasteboard, one per line, and says so in a toast.
    func copyLinks(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ListKeyView.linkText(picked: Set(paths), inOrder: paths, index: index), forType: .string)
        undoToast = UndoToast(message: "Copied \(paths.count) \(paths.count == 1 ? "link" : "links")", actionName: nil)
    }
}

/// Shows the file menu, or the embed menu (`EmbedMenu.swift`), moves through it and runs its actions. One is open at
/// a time.
final class FileMenu {
    static let shared = FileMenu()

    private let menu = PopupMenu(style: .compact, takesKeys: true, row: FileMenuRow.init)
    private weak var model: AppModel?
    private var onClose: (() -> Void)?

    var isOpen: Bool { menu.isOpen }

    private init() {
        menu.onDismiss = { [weak self] in self?.hide() }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { FileMenu.shared.hide() }
        }
    }

    /// Opens the menu for `path` (or `actions`, when given) with its top-left corner at `point` (screen coordinates) in
    /// `window`.
    /// A task's or project's own menu has its status boxes at the top.
    func show(for path: String, actions: [FileMenuAction]? = nil, at point: CGPoint, in window: NSWindow, model: AppModel) {
        show(actions ?? FileMenuAction.actions(for: path, model: model, at: point, in: window),
             statuses: actions == nil ? FileMenuStatuses(for: path, model: model) : nil,
             at: point, in: window, theme: model.theme)
        self.model = model
        model.menuTarget = path
    }

    /// Opens a menu of `actions`, under `statuses` when given, with its top-left corner at `point` (screen
    /// coordinates) in `window`. `onClose` runs when it closes.
    func show(_ actions: [FileMenuAction], statuses: FileMenuStatuses? = nil, at point: CGPoint, in window: NSWindow,
              theme: Theme, onClose: (() -> Void)? = nil) {
        hide()
        self.onClose = onClose
        var sections: [PopupMenuSection<FileMenuAction>] = []
        for action in actions {
            if action.startsGroup || sections.isEmpty {
                sections.append(PopupMenuSection(items: [action]))
            } else {
                sections[sections.count - 1].items.append(action)
            }
        }
        menu.show(sections, highlight: nil, theme: theme, below: CGRect(origin: point, size: .zero),
                  inset: 0, gap: 0, in: window, header: statuses.map { (FileMenuStatuses.height, AnyView($0)) }) { [weak self] action in
            self?.hide()
            action.run()
        }
    }

    func hide() {
        menu.hide()
        model?.menuTarget = nil
        model = nil
        let onClose = onClose
        self.onClose = nil
        onClose?()
    }
}

/// The status boxes at the top of a task's or project's file menu. A click sets the status of every file the menu acts
/// on; Ongoing shows when they're all projects, and the current status is tinted when they all share it.
struct FileMenuStatuses: View {
    static let height: CGFloat = 30

    let choices: [Status]
    let current: Status?
    let pick: (Status) -> Void
    /// Whether every file is a repeating task, whose Cancelled box reads "Skip this time".
    let repeating: Bool
    /// Where the files move when they all move to the same place, or all end.
    let move: RepeatMove?
    let today: LocalDate
    @State private var hovered: Status?
    @Environment(\.theme) private var theme

    init?(for path: String, model: AppModel) {
        guard !path.hasPrefix(Vault.trashFolder + "/"), let kind = model.index[path]?.properties.kind,
              kind == .task || kind == .project else { return nil }
        let paths = model.multiSelection.contains(path) ? model.multiSelection.sorted() : [path]
        let items = paths.compactMap { model.index[$0] }.filter { $0.properties.kind == .task || $0.properties.kind == .project }
        let statuses = Set(items.map(\.properties.status))
        choices = Status.choices(for: items.allSatisfy { $0.properties.kind == .project } ? .project : .task)
        current = statuses.count == 1 ? statuses.first : nil
        today = model.today
        (repeating, move) = RepeatWording.statusContext(of: items, index: model.index, today: model.today)
        pick = { status in
            FileMenu.shared.hide()
            Task {
                for item in items where item.properties.status != status { await model.setStatus(status, in: item.path) }
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { status in
                if status != choices.first { Spacer(minLength: 4) }
                let (marker, tint) = StatusCheckbox.box(for: status, theme: theme)
                InlineCheckboxView(marker: marker, tint: tint, background: theme.bg)
                    .frame(width: 16, height: 16)
                    .frame(width: 28, height: 28)
                    .background(fill(status), in: .rect(cornerRadius: 6))
                    .contentShape(.rect)
                    .onHover { inside in
                        if inside { hovered = status } else if hovered == status { hovered = nil }
                    }
                    .onTapGesture { pick(status) }
                    .help(help(status))
                    .accessibilityElement()
                    .accessibilityLabel(help(status))
                    .accessibilityAddTraits(status == current ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { pick(status) }
            }
        }
    }

    private func help(_ status: Status) -> String {
        RepeatWording.statusHelp(status, repeating: repeating, move: move, current: current, today: today)
    }

    /// The current status in an `accent` tint, the hovered one in `surface`.
    private func fill(_ status: Status) -> Color {
        if status == current { return theme.color(\.accent).opacity(theme.isDark ? 0.22 : 0.14) }
        return status == hovered ? theme.color(\.surface) : .clear
    }
}

private struct FileMenuRow: View {
    let action: FileMenuAction
    let isHighlighted: Bool
    let theme: Theme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: action.systemImage)
                .font(.system(size: 12))
                .frame(width: 14)
                .foregroundStyle(theme.color(action.isDestructive ? \.deadline : isHighlighted ? \.accent : \.muted))
            Text(action.title)
                .foregroundStyle(theme.color(action.isDestructive ? \.deadline : isHighlighted ? \.strong : \.fg))
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(action.shortcut)
                .font(.system(size: 11.5))
                .tracking(0.5)
                .foregroundStyle(theme.color(\.muted))
        }
    }
}

private struct FileMenuTrigger: ViewModifier {
    let model: AppModel
    let path: String
    let cornerRadius: CGFloat
    /// Whether the row is ringed while the menu is open.
    var ringed = true
    /// The menu's actions; a file's own when nil.
    var actions: (() -> [FileMenuAction])? = nil
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .overlay {
                RightClickReader { point, window in
                    FileMenu.shared.show(for: path, actions: actions?(), at: point, in: window, model: model)
                }
                .accessibilityHidden(true)
            }
            .overlay {
                if ringed, model.menuTarget == path {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(theme.color(\.accent), lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityActions {
                ForEach(Array((actions?() ?? FileMenuAction.actions(for: path, model: model)).flatMap { action in
                    action.submenu.isEmpty ? [action]
                        : action.submenu.flatMap(\.items).map { FileMenuAction(title: "\(action.title) \($0.title)", systemImage: "", shortcut: "", run: $0.run) }
                }.enumerated()), id: \.offset) { _, action in
                    Button(action.title, action: action.run)
                }
            }
    }
}

/// A transparent view that takes only right-clicks and control-clicks; every other event goes to the row.
struct RightClickReader: NSViewRepresentable {
    let action: (CGPoint, NSWindow) -> Void

    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ view: Reader, context: Context) { view.action = action }

    final class Reader: NSView {
        var action: (CGPoint, NSWindow) -> Void = { _, _ in }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, Self.isContextClick(event) else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) { open(event) }
        override func mouseDown(with event: NSEvent) { open(event) }

        private func open(_ event: NSEvent) {
            guard let window else { return }
            action(window.convertPoint(toScreen: event.locationInWindow), window)
        }

        private static func isContextClick(_ event: NSEvent) -> Bool {
            event.type == .rightMouseDown || event.type == .leftMouseDown && event.modifierFlags.contains(.control)
        }
    }
}
#endif
