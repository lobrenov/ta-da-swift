// Sidebar: search, Agenda, the Tasks | Tags | Notes switch and its list, then at the foot Logbook, Attachments with its
// size, Trash with its count, the folder line and Settings. Tasks lists Loose tasks, active projects
// without an area, then each area with its active projects under it; Tags lists Untagged and the tag tree; Notes lists
// Loose (the top level) and the folder tree. Task rows drop onto Today, Loose tasks, the projects and the areas;
// project rows drop onto the areas; note rows drop onto Loose and the notes folders.
// With a rail, the list panel shows one of the lists alone (`list`); Notes as a tree lists each folder's notes under it,
// and a folder's click folds it. Tasks as a tree lists each parent's tasks under it, then its Completed row.
import SwiftUI
import TaDaCore

#if os(macOS)
struct SidebarView: View {
    @Bindable var model: AppModel
    /// Search Files focuses this sidebar's search field; a hidden sidebar's it doesn't.
    var takesSearchFocus = true
    /// The search field has the keyboard as the sidebar appears.
    var focusesSearch = false
    /// The vault menu opens over the folder line as the sidebar appears.
    var opensVaultMenu = false
    /// A domain, area or project was picked, the open one included.
    var picked: () -> Void = {}
    /// With a rail: the one list the list panel shows, without the search field, the Agenda, the switch or the foot.
    var list: AppModel.SidebarMode?
    @Environment(\.theme) private var theme
    @Environment(\.openSettings) private var openSettings
    @FocusState private var searchFocused: Bool
    /// The folder whose name is being typed: one just made, or one picked for Rename.
    @State private var namingFolder: String?
    @State private var namingTag: String?
    /// The list on show: `model.sidebarMode`, swapped with a slide, toward the trailing edge when the new one is to the right.
    @State private var listed: AppModel.SidebarMode
    @State private var slidesForward = true
    @State private var folderAnchor = ScreenAnchor()
    @State private var hoversFolderLine = false
    /// The list's visible height, which the notes list's background fills.
    @State private var listHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, takesSearchFocus: Bool = true, focusesSearch: Bool = false, opensVaultMenu: Bool = false,
         list: AppModel.SidebarMode? = nil, picked: @escaping () -> Void = {}) {
        self.model = model
        self.list = list
        self.takesSearchFocus = takesSearchFocus
        self.focusesSearch = focusesSearch
        self.opensVaultMenu = opensVaultMenu
        self.picked = picked
        _listed = State(initialValue: model.sidebarMode)
    }

    var body: some View {
        Group {
            if let list {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        switch list {
                        case .projects: if tasksAsTree { treeTasks } else { hierarchy }
                        case .tags: tags
                        case .notes: if notesAsTree { treeNotes } else { notes }
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, minHeight: listHeight, alignment: .topLeading)
                    .background { if list == .notes { notesBackground } }
                    .taskDragContainer(model)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            } else {
                sidebar
            }
        }
        .onChange(of: model.searchFocusRequest) { if takesSearchFocus { searchFocused = true } }
        .onChange(of: VaultMenu.shared.request) { if takesSearchFocus, folderAnchor.window?.isMainWindow == true { openVaultMenu() } }
        .task {
            // The floating sidebar's slide in has to finish for the line to be where the menu opens.
            guard opensVaultMenu else { return }
            try? await Task.sleep(for: .milliseconds(300))
            openVaultMenu()
        }
        .onChange(of: model.folderNameFocus, initial: true) {
            // A hidden sidebar leaves it to the floating one, as it does search.
            guard takesSearchFocus, let path = model.folderNameFocus else { return }
            model.folderNameFocus = nil
            name(path)
        }
        .onAppear { if focusesSearch { searchFocused = true } }
    }

    /// Tasks lists each parent's tasks under it, in the list panel with Tasks as a tree.
    private var tasksAsTree: Bool { list == .projects && model.tasksLayout == .tree }

    /// Notes lists each folder's notes under it, in the list panel with Notes as a tree.
    private var notesAsTree: Bool { list == .notes && model.notesLayout == .tree }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchField
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 4)
            VStack(alignment: .leading, spacing: 0) {
                row(.agenda, count: model.todayCount)
                    .taskDrop(model, onto: .agenda)
                SidebarModeSwitch(mode: $model.sidebarMode)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    VStack(alignment: .leading, spacing: 2) {
                        switch listed {
                        case .projects: hierarchy
                        case .tags: tags
                        case .notes: notes
                        }
                    }
                    .id(listed)
                    .transition(listTransition)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: listHeight, alignment: .topLeading)
                .background { if listed == .notes { notesBackground } }
                .taskDragContainer(model)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            VStack(alignment: .leading, spacing: 2) {
                row(.logbook, count: nil)
                row(.attachments, count: nil, text: ByteCountFormatter.string(fromByteCount: model.attachmentGroups.totalSize, countStyle: .file))
                row(.trash, count: model.trashCount)
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            folderLine
            settingsRow
        }
        .background(theme.color(\.side))
        .onChange(of: model.sidebarMode) { old, new in
            slidesForward = new.position > old.position
            withAnimation(.sidebarSlide) { listed = new }
        }
    }

    private var listTransition: AnyTransition {
        reduceMotion ? .opacity : .push(from: slidesForward ? .trailing : .leading)
    }

    /// Loose tasks, the active projects without an area, then each area with its active projects.
    @ViewBuilder private var hierarchy: some View {
        row(.loose, count: model.looseCount, title: "Loose")
            .taskDrop(model, onto: .loose)
        if model.looseProjects.isEmpty, model.areas.isEmpty {
            Text("No active projects")
                .font(.system(size: 12))
                .foregroundStyle(theme.color(\.muted))
                .padding(.horizontal, 10)
                .padding(.top, 12)
        }
        if !model.looseProjects.isEmpty { Spacer().frame(height: 12) }
        ForEach(model.looseProjects) { progress in
            projectRow(progress)
        }
        ForEach(model.areas) { area in
            areaRow(area.area)
                .padding(.top, 12)
            ForEach(area.projects) { progress in
                projectRow(progress)
            }
        }
    }

    /// Untagged, then the tag tree: a chevron column before each icon, 16pt per level, the last segment only, a parent
    /// folding from its chevron.
    @ViewBuilder private var tags: some View {
        row(.tag(nil), count: model.untaggedCount)
        Spacer().frame(height: 10)
        if model.tagTree.isEmpty {
            Text("No tags yet")
                .font(.system(size: 12))
                .foregroundStyle(theme.color(\.muted))
                .padding(.horizontal, 10)
        }
        ForEach(model.visibleTags, id: \.node.id) { entry in
            tagRow(entry.node, depth: entry.depth)
        }
    }

    /// Loose, the top level, then the folder tree: a chevron column before each icon, 16pt per level, a parent folding
    /// from its chevron.
    @ViewBuilder private var notes: some View {
        row(.folder(""), count: model.looseNoteCount, title: "Loose")
            .actionMenu(model, target: "folder:") { looseActions }
            .taskDrop(model, onto: .folder(""))
        Spacer().frame(height: 10)
        if model.folderTree.isEmpty {
            Text("No folders yet")
                .font(.system(size: 12))
                .foregroundStyle(theme.color(\.muted))
                .padding(.horizontal, 10)
        }
        ForEach(visibleFolders, id: \.node.id) { entry in
            folderRow(entry.node, depth: entry.depth)
        }
    }

    /// Loose and the folder tree, each with its notes under it while unfolded; a folder's click folds it.
    @ViewBuilder private var treeNotes: some View {
        let looseFolded = model.isFolderFolded("")
        SidebarRow(selected: false, height: 30, count: model.looseNoteCount, leading: Self.treeInset) {
            model.toggleFolderFolded("")
        } icon: {
            Image(systemName: AppModel.Domain.folder("").systemImage)
                .font(.system(size: 13))
                .foregroundStyle(theme.color(AppModel.Domain.folder("").tint))
                .frame(width: 16)
                .accessibilityHidden(true)
        } label: {
            Text("Loose")
        }
        .overlay(alignment: .leading) { foldChevron(folded: looseFolded, name: "Loose") { model.toggleFolderFolded("") } }
        .actionMenu(model, target: "folder:") { looseActions }
        .taskDrop(model, onto: .folder(""))
        if !looseFolded { treeNoteRows(in: "", depth: 1) }
        Spacer().frame(height: 10)
        ForEach(visibleFolders, id: \.node.id) { entry in
            folderRow(entry.node, depth: entry.depth)
            if !model.isFolderFolded(entry.node.path) { treeNoteRows(in: entry.node.path, depth: entry.depth + 1) }
        }
    }

    /// The Filter capsule and the picked tags, then Loose tasks, the loose projects and the areas, each with its open tasks
    /// and Completed row under it while unfolded. While tags are picked, only matching tasks and their branches show, open.
    @ViewBuilder private var treeTasks: some View {
        let filter = model.tagFilter(on: AppModel.taskTree)
        let tasks = model.index.tasks
        let tree = model.index.taskTree(filter: filter)
        HStack {
            GroupFilterButton(model: model, domain: AppModel.taskTree, items: tasks)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 4)
        TagFilterRow(model: model, domain: AppModel.taskTree, items: tasks, shown: (filter.apply(tasks).count, tasks.count))
            .padding(.horizontal, 2)
            .padding(.bottom, 4)
        if filter.isActive, tree.branches.allSatisfy({ $0.open.isEmpty && $0.completed.isEmpty && $0.projects.isEmpty }) {
            Text("Nothing carries the picked tags")
                .font(.system(size: 12))
                .foregroundStyle(theme.color(\.muted))
                .padding(.horizontal, 10)
                .padding(.top, 8)
        }
        if !filter.isActive || !tree.loose.open.isEmpty || !tree.loose.completed.isEmpty {
            treeBranch(tree.loose, depth: 0, filtered: filter.isActive)
        }
        if !tree.projects.isEmpty { Spacer().frame(height: 10) }
        ForEach(tree.projects) { treeBranch($0, depth: 0, filtered: filter.isActive) }
        ForEach(tree.areas) { area in
            Spacer().frame(height: 10)
            treeBranch(area, depth: 0, filtered: filter.isActive)
        }
    }

    /// A parent's row, then while unfolded its open tasks, an area's projects (each a branch) and the Completed row.
    @ViewBuilder private func treeBranch(_ branch: TaskTree.Branch, depth: Int, filtered: Bool) -> some View {
        let folded = !filtered && model.isTaskParentFolded(branch.id)
        treeParentRow(branch, depth: depth, folded: folded)
        if !folded {
            treeTaskRows(branch.open, depth: depth + 1)
            ForEach(branch.projects) { project in
                let projectFolded = !filtered && model.isTaskParentFolded(project.id)
                treeParentRow(project, depth: depth + 1, folded: projectFolded)
                if !projectFolded {
                    treeTaskRows(project.open, depth: depth + 2)
                    if !project.completed.isEmpty { treeCompleted(project, depth: depth + 2) }
                }
            }
            if !branch.completed.isEmpty { treeCompleted(branch, depth: depth + 1) }
        }
    }

    /// Loose tasks, a project or an area: its icon, title and open count, a fold chevron. Loose tasks' click folds it; a
    /// project's or area's opens its file.
    @ViewBuilder private func treeParentRow(_ branch: TaskTree.Branch, depth: Int, folded: Bool) -> some View {
        let name = branch.parent?.title ?? "Loose tasks"
        let toggle = { model.toggleTaskParentFolded(branch.id) }
        let row = SidebarRow(selected: branch.parent.map { model.selection == $0.path } ?? false, height: 30,
                             count: branch.openCount, leading: Self.treeInset) {
            if let parent = branch.parent { model.click(parent.path) } else { toggle() }
        } icon: {
            switch branch.parent?.properties.kind {
            case .project?:
                ProgressRing(model.index.progress(of: branch.parent!))
                    .foregroundStyle(theme.color(\.accent))
                    .frame(width: 16)
            case .area?:
                AreaIcon()
            default:
                Image(systemName: AppModel.Domain.loose.systemImage)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.color(AppModel.Domain.loose.tint))
                    .frame(width: 16)
                    .accessibilityHidden(true)
            }
        } label: {
            if branch.parent?.properties.kind == .area {
                Text(name).fontWeight(.semibold).foregroundStyle(theme.color(\.strong))
            } else {
                Text(name)
            }
        }
        .overlay(alignment: .leading) { foldChevron(folded: folded, name: name, toggle: toggle) }
        Group {
            if let parent = branch.parent {
                row
                    .fileMenu(model, path: parent.path)
                    .taskDrop(model, onto: parent.properties.kind == .area ? .area(parent) : .project(parent))
                    .draggable(containerItemID: parent.path)
            } else {
                row.taskDrop(model, onto: .loose)
            }
        }
        .padding(.leading, CGFloat(depth) * Self.treeIndent)
    }

    /// A parent's Done and Cancelled tasks that aren't logged, under a quiet row that folds them, folded at first.
    @ViewBuilder private func treeCompleted(_ branch: TaskTree.Branch, depth: Int) -> some View {
        let folded = model.isTaskParentFolded(branch.id, completed: true)
        let toggle = { model.toggleTaskParentFolded(branch.id, completed: true) }
        SidebarRow(selected: false, height: 28, count: branch.completed.count, leading: Self.treeInset) {
            toggle()
        } icon: {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 11))
                .foregroundStyle(theme.color(\.muted))
                .frame(width: 16)
                .accessibilityHidden(true)
        } label: {
            Text("Completed").foregroundStyle(theme.color(\.muted))
        }
        .overlay(alignment: .leading) { foldChevron(folded: folded, name: "Completed", toggle: toggle) }
        .padding(.leading, CGFloat(depth) * Self.treeIndent)
        if !folded { treeTaskRows(branch.completed, depth: depth + 1) }
    }

    /// Task rows at `depth`, their boxes in the column of a parent's icon at that depth: click opens the task, its box
    /// completes it.
    private func treeTaskRows(_ tasks: [Item], depth: Int) -> some View {
        ForEach(tasks) { task in
            TaskRow(item: task, selected: model.isSelected(task.path), today: model.today,
                    move: model.index.repeatMove(of: task, today: model.today),
                    onToggle: { Task { await model.toggleCompletion(task) } },
                    onSelect: { model.click(task.path) })
                .fileMenu(model, path: task.path)
                .taskDrag(model, path: task.path)
                .padding(.leading, Self.treeInset - 10 + CGFloat(depth) * Self.treeIndent)
        }
    }

    /// A folder's notes in the tree, one row each: click opens it, as in a folder's page.
    private func treeNoteRows(in folder: String, depth: Int) -> some View {
        ForEach(model.index.notes(in: folder)) { note in
            SidebarRow(selected: model.selection == note.path, height: 28, count: nil, leading: Self.treeInset) {
                model.click(note.path)
            } icon: {
                Image(systemName: "doc.text")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.color(\.muted))
                    .frame(width: 16)
                    .accessibilityHidden(true)
            } label: {
                Text(note.title)
            }
            .fileMenu(model, path: note.path)
            .draggable(containerItemID: note.path)
            .padding(.leading, CGFloat(depth) * 16)
        }
    }

    private func foldChevron(folded: Bool, name: String, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            Image(systemName: folded ? "chevron.right" : "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(theme.color(\.muted))
                .frame(width: 14, height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.leading, 8)
        .accessibilityLabel(folded ? "Expand \(name)" : "Collapse \(name)")
    }

    /// The folder tree's rows, less the folded folders' children.
    private var visibleFolders: [(node: FolderNode, depth: Int)] {
        func rows(_ nodes: [FolderNode], depth: Int) -> [(node: FolderNode, depth: Int)] {
            nodes.flatMap { [($0, depth)] + (model.isFolderFolded($0.path) ? [] : rows($0.children, depth: depth + 1)) }
        }
        return rows(model.folderTree, depth: 0)
    }

    /// A folder: a row with its icon, name and count, a fold chevron in the chevron column for a parent, and the folder
    /// menu. While it's being named, a field in place of the row.
    @ViewBuilder private func folderRow(_ node: FolderNode, depth: Int) -> some View {
        let path = node.path
        let folded = model.isFolderFolded(path)
        Group {
            if namingFolder == path {
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.color(\.link))
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    InlineTitleField(model: model, path: path, height: 30, font: .system(size: 13), focus: nil,
                                     rename: { name in
                                         guard FolderBrowserView.node(path, in: model.folderTree) != nil else { return }
                                         await model.renameFolder(path, to: name)
                                     },
                                     onEnd: { if namingFolder == path { namingFolder = nil } }) {
                        Text(node.name)
                    }
                }
                .padding(.leading, Self.treeInset)
            } else {
                SidebarRow(selected: !notesAsTree && model.domain == .folder(path) && !model.isSearching, height: 30,
                           count: node.count, leading: Self.treeInset) {
                    if notesAsTree { return model.toggleFolderFolded(path) }
                    model.show(.folder(path))
                    picked()
                } icon: {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.color(\.link))
                        .frame(width: 16)
                        .accessibilityHidden(true)
                } label: {
                    Text(node.name)
                }
                .accessibilityLabel("Folder \(path)")
                .actionMenu(model, target: "folder:" + path) { folderActions(path) }
                .taskDrop(model, onto: .folder(path))
            }
        }
        .overlay(alignment: .leading) {
            if !node.children.isEmpty || notesAsTree, namingFolder != path {
                foldChevron(folded: folded, name: node.name) { model.toggleFolderFolded(path) }
            }
        }
        .padding(.leading, CGFloat(depth) * 16)
    }

    /// The folder menu: New Note, New Folder, Rename, Reveal in Finder, Delete. New files go in the folder, whose
    /// page opens first.
    private func folderActions(_ path: String) -> [FileMenuAction] {
        [
            FileMenuAction(title: "New Note", systemImage: "plus", shortcut: "") {
                model.show(.folder(path))
                Task { await model.newNote() }
            },
            FileMenuAction(title: "New Folder", systemImage: "folder.badge.plus", shortcut: "") {
                Task { await model.newFolder(in: path) }
            },
            FileMenuAction(title: "Rename", systemImage: "pencil", shortcut: "", startsGroup: true) { name(path) },
            FileMenuAction(title: "Reveal in Finder", systemImage: "arrow.up.forward.square", shortcut: "") {
                model.revealInFinder([path])
            },
            FileMenuAction(title: "Delete", systemImage: "trash", shortcut: "", isDestructive: true, startsGroup: true) {
                model.trashFolder(path)
            },
        ]
    }

    /// Loose's menu: New Note in it and Reveal in Finder (the vault folder).
    private var looseActions: [FileMenuAction] {
        [
            newLooseNote,
            FileMenuAction(title: "Reveal in Finder", systemImage: "arrow.up.forward.square", shortcut: "", startsGroup: true) {
                model.revealInFinder([""])
            },
        ]
    }

    private var newLooseNote: FileMenuAction {
        FileMenuAction(title: "New Note", systemImage: "plus", shortcut: "") {
            model.show(.folder(""))
            Task { await model.newNote() }
        }
    }

    /// The notes list's background, whose menu has New Note (in Loose) and New Folder (at the top level).
    private var notesBackground: some View {
        Color.clear
            .contentShape(Rectangle())
            .actionMenu(model, target: "notes") {
                [
                    newLooseNote,
                    FileMenuAction(title: "New Folder", systemImage: "folder.badge.plus", shortcut: "") {
                        Task { await model.newFolder(in: "") }
                    },
                ]
            }
    }

    /// Shows the name field for the folder at `path`, unfolding its parents.
    private func name(_ path: String) {
        var parent = Vault.folder(of: path)
        while !parent.isEmpty {
            if model.isFolderFolded(parent) { model.toggleFolderFolded(parent) }
            parent = Vault.folder(of: parent)
        }
        // The field that was open renames as it goes.
        namingFolder = path
    }

    /// A tag: a row with its glyph, last segment and count, for a parent a fold chevron in the chevron column, and the tag
    /// menu. While it's being renamed, a field with its full path in place of the row.
    @ViewBuilder private func tagRow(_ node: TagNode, depth: Int) -> some View {
        let path = node.tag.path
        let folded = model.isTagFolded(path)
        Group {
            if namingTag == path {
                HStack(spacing: 10) {
                    Image(systemName: "tag")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.color(\.accent))
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    InlineTitleField(model: model, path: path, height: 30, font: .system(size: 13), focus: nil,
                                     rename: { name in model.askRenameTag(node.tag, to: name) },
                                     onEnd: { if namingTag == path { namingTag = nil } }, text: node.tag.name) {
                        Text(node.tag.name)
                    }
                }
                .padding(.leading, Self.treeInset)
            } else {
                SidebarRow(selected: model.domain == .tag(path) && !model.isSearching, height: 30, count: node.count,
                           leading: Self.treeInset) {
                    model.show(.tag(path))
                    picked()
                } icon: {
                    Image(systemName: "tag")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.color(\.accent))
                        .frame(width: 16)
                        .accessibilityHidden(true)
                } label: {
                    Text(node.tag.leaf)
                }
                .accessibilityLabel("Tag \(node.tag.name)")
                .actionMenu(model, target: "tag:" + path) { tagActions(node.tag) }
            }
        }
        .overlay(alignment: .leading) {
            if !node.children.isEmpty, namingTag != path {
                Button { model.toggleTagFolded(path) } label: {
                    Image(systemName: folded ? "chevron.right" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(theme.color(\.muted))
                        .frame(width: 14, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
                .accessibilityLabel(folded ? "Expand \(node.tag.name)" : "Collapse \(node.tag.name)")
            }
        }
        .padding(.leading, CGFloat(depth) * 16)
    }

    /// The tag menu: Rename, Delete
    private func tagActions(_ tag: Tag) -> [FileMenuAction] {
        [
            FileMenuAction(title: "Rename", systemImage: "pencil", shortcut: "") { namingTag = tag.path },
            FileMenuAction(title: "Delete", systemImage: "trash", shortcut: "", isDestructive: true, startsGroup: true) {
                model.askDeleteTag(tag)
            },
        ]
    }

    /// A tree row's leading padding: 8, the 14pt chevron column, then 6 before its icon.
    private static let treeInset: CGFloat = 28
    /// The Tasks tree's indent per level.
    private static let treeIndent: CGFloat = 18

    private func row(_ domain: AppModel.Domain, count: Int?, text: String? = nil, title: String? = nil) -> some View {
        SidebarRow(selected: model.domain == domain && !model.isSearching, height: 32, count: count, text: text) {
            model.show(domain)
            picked()
        } icon: {
            Image(systemName: domain.systemImage)
                .font(.system(size: 13))
                .foregroundStyle(theme.color(domain.tint))
                .frame(width: 16)
                .accessibilityHidden(true)
        } label: {
            Text(title ?? domain.title)
        }
    }

    /// An area: its cube and title, no count. Clicking the open area again toggles between its page and its file.
    private func areaRow(_ area: Item) -> some View {
        let path = area.path
        return SidebarRow(selected: model.domain == .area(path) && !model.isSearching, height: 32, count: nil) {
            if model.opensInTab(path) { return }
            model.pickProjectOrArea(.area(path))
            picked()
        } icon: {
            AreaIcon()
        } label: {
            Text(area.title).fontWeight(.semibold).foregroundStyle(theme.color(\.strong))
        }
        .fileMenu(model, path: path)
        .taskDrop(model, onto: .area(area))
    }

    private func projectRow(_ progress: ProjectProgress) -> some View {
        let path = progress.project.path
        return SidebarRow(selected: model.domain == .project(path) && !model.isSearching, height: 30, count: progress.open) {
            if model.opensInTab(path) { return }
            model.pickProjectOrArea(.project(path))
            picked()
        } icon: {
            ProgressRing(progress)
                .foregroundStyle(theme.color(\.accent))
                .frame(width: 16)
        } label: {
            Text(progress.project.title)
        }
        .accessibilityValue(progress.isOngoing ? "Ongoing" : "\(progress.done) of \(progress.total) tasks done")
        .fileMenu(model, path: path)
        .taskDrop(model, onto: .project(progress.project))
        .draggable(containerItemID: path)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(theme.color(\.muted))
                .accessibilityHidden(true)
            TextField("Search files", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(theme.color(\.fg))
                .focused($searchFocused)
                .onExitCommand { model.searchText = "" }
                .searchFieldKeys(model)
            if !model.searchText.isEmpty {
                Button { model.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(theme.color(\.muted))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(theme.color(\.surface), in: .rect(cornerRadius: 7))
        .help("Search (⌥⌘F)")
    }

    /// The folder, and whether Ta Da is watching it for changes made by other apps.
    private var folderLine: some View {
        Button(action: openVaultMenu) {
            HStack(spacing: 8) {
                Image(systemName: model.isInICloud ? "icloud" : "folder")
                    .foregroundStyle(theme.color(model.isWatching ? \.done : \.muted))
                    .accessibilityHidden(true)
                Text("\(model.isWatching ? "Watching" : "Not watching") · \(model.folderDisplayName)")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.color(\.muted))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.color(\.surface).opacity(hoversFolderLine || VaultMenu.shared.isOpen ? 1 : 0), in: .rect(cornerRadius: 7))
            .background(ScreenAnchorReader(anchor: folderAnchor))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hoversFolderLine = $0 }
        .accessibilityHint("Opens the vault menu")
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .help(model.isWatching
            ? "Changes made in other apps show up within a few seconds.\n\(model.vault?.root.path(percentEncoded: false) ?? "")"
            : "Ta Da can’t watch this folder, so it checks for changes when you switch back to it.")
    }

    private func openVaultMenu() {
        VaultMenu.shared.toggle(model: model, anchor: folderAnchor)
    }

    private var settingsRow: some View {
        SidebarRow(selected: false, height: 32, count: nil) {
            openSettings()
        } icon: {
            Image(systemName: "gearshape")
                .font(.system(size: 13))
                .foregroundStyle(theme.color(\.muted))
                .frame(width: 16)
                .accessibilityHidden(true)
        } label: {
            HStack {
                Text("Settings")
                Spacer()
                Text("⌘,")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.color(\.muted))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
    }
}

/// The Tasks | Tags | Notes switch: three equal segments on a `surface` track, the picked one on `bg` in semibold
/// `strong`.
private struct SidebarModeSwitch: View {
    @Binding var mode: AppModel.SidebarMode
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 2) {
            segment(.projects, "Tasks") { AreaIcon(size: 13) }
            segment(.tags, "Tags") {
                Image(systemName: "tag").font(.system(size: 11)).foregroundStyle(theme.color(\.accent))
            }
            segment(.notes, "Notes") {
                Image(systemName: "doc.text").font(.system(size: 11)).foregroundStyle(theme.color(\.link))
            }
        }
        .padding(2)
        .background(theme.color(\.surface), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar lists")
    }

    private func segment(_ value: AppModel.SidebarMode, _ title: String, @ViewBuilder icon: () -> some View) -> some View {
        let selected = mode == value
        return Button { mode = value } label: {
            HStack(spacing: 5) {
                icon()
                Text(title)
            }
            .font(.system(size: 12, weight: selected ? .semibold : .medium))
            .foregroundStyle(theme.color(selected ? \.strong : \.fg))
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .background(selected ? theme.color(\.bg) : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(title) (swipe sideways over the sidebar)")
    }
}

/// One selectable sidebar row: icon, label, optional count; selected rows sit on the surface colour, hovered ones on `border`.
struct SidebarRow<Icon: View, Label: View>: View {
    let selected: Bool
    let height: CGFloat
    let count: Int?
    /// Trailing text in place of a count.
    var text: String? = nil
    var leading: CGFloat = 10
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @ViewBuilder let label: Label
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon
                label
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.color(\.muted))
                        .monospacedDigit()
                } else if let text {
                    Text(text)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.color(\.muted))
                        .monospacedDigit()
                }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .medium))
            .foregroundStyle(theme.color(selected ? \.strong : \.fg))
            .padding(.leading, leading)
            .padding(.trailing, 10)
            .frame(height: height)
            .hoverFill(\.border, isOn: !selected)
            .background(selected ? theme.color(\.surface) : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#endif

/// A ring with a pie inside that fills clockwise from the top: done/total of a project's tasks. An Ongoing project
/// draws `checklist` instead.
struct ProgressRing: View {
    let fraction: Double
    let ongoing: Bool

    init(fraction: Double, ongoing: Bool = false) {
        self.fraction = fraction
        self.ongoing = ongoing
    }

    init(_ progress: ProjectProgress) {
        self.init(fraction: progress.fraction, ongoing: progress.isOngoing)
    }

    var body: some View {
        Group {
            if ongoing {
                Image(systemName: "checklist").resizable().scaledToFit().frame(width: 12, height: 12)
            } else {
                ZStack {
                    Circle().stroke(lineWidth: 1.4)
                    Pie(fraction: fraction)
                }
                .frame(width: 12, height: 12)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }

    nonisolated private struct Pie: Shape {
        let fraction: Double

        func path(in rect: CGRect) -> Path {
            guard fraction > 0 else { return Path() }
            let center = CGPoint(x: rect.midX, y: rect.midY)
            var path = Path()
            path.move(to: center)
            path.addArc(center: center, radius: min(rect.width, rect.height) / 2,
                        startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * min(fraction, 1)), clockwise: false)
            path.closeSubpath()
            return path
        }
    }
}
