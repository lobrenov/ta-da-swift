// Rows in the iPhone's lists: a task on one line with its checkbox, date and glyphs, a project with its ring, an area with
// its cube, a note with its page, an area's and a project's heading in Today, and the menu a press and hold opens on any
// of them.
#if os(iOS)
import SwiftUI
import TaDaCore

/// What a task row shows besides its title.
enum PhoneRowMeta {
    /// One date, then glyphs, then where the task lives where the list's groups don't show its project or area.
    case row(TaskRow.Dates, place: String? = nil)
    /// An Agenda entry: where the task lives and the entry's date.
    case agenda(AgendaEntry, place: String)
    /// A search match: where the task lives under the title; the title and summary highlight the words.
    case search(words: [String], place: String)
}

struct PhoneTaskRow: View {
    let model: AppModel
    let item: Item
    var meta = PhoneRowMeta.row(.elsewhere)
    @Environment(PhoneNavigation.self) private var nav
    @Environment(\.theme) private var theme

    init(model: AppModel, item: Item, meta: PhoneRowMeta = .row(.elsewhere)) {
        self.model = model
        self.item = item
        self.meta = meta
    }

    init(model: AppModel, item: Item, search: (words: [String], place: String)) {
        self.init(model: model, item: item, meta: .search(words: search.words, place: search.place))
    }

    var body: some View {
        let isPicked = nav.picked.contains(item.path)
        let isSearch = if case .search = meta { true } else { false }
        VStack(spacing: 0) {
            HStack(alignment: isSearch ? .top : .center, spacing: 12) {
                StatusCheckbox(status: item.properties.status, title: item.title, size: 22) { toggle() }
                    .contentShape(.rect.inset(by: -10))
                    .padding(.top, isSearch ? 1 : 0)
                Button { open() } label: {
                    HStack(spacing: 8) {
                        if case let .search(words, place) = meta {
                            searchBody(words: words, place: place)
                        } else {
                            oneLine
                        }
                        if nav.isPicking {
                            Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                                .scaledFont(size: 22)
                                .foregroundStyle(isPicked ? theme.color(\.accent) : theme.color(\.border))
                                // No height of its own, so the row keeps its height while picking.
                                .frame(height: 0)
                                .transition(.opacity.animation(PhoneNavigation.pickFade))
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
                .accessibilityActions {
                    if hasPlace, let parent = model.index.parent(of: item) {
                        Button("Open \(parent.title)") { nav.push(.page(of: parent)) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, isSearch ? 10 : 0)
            .scaledMinHeight(isSearch ? 0 : 46)
        }
        .background {
            // An opaque base under the highlight, so the swipe's pill stays hidden behind the row.
            ZStack {
                theme.color(\.bg)
                theme.color(\.accent).opacity(isPicked ? (theme.isDark ? 0.16 : 0.1) : 0)
                    .animation(PhoneNavigation.pickFade, value: isPicked)
            }
        }
        .swipeToPick(item.path)
        .contextMenu { PhoneFileMenu(model: model, item: item) }
    }

    /// One date, the title, glyphs and place on a line; the place gives way before the title does.
    private var oneLine: some View {
        let done = item.properties.status.isClosed
        let (dates, place, entry): (TaskRow.Dates, String?, AgendaEntry?) = switch meta {
        case let .row(dates, place): (dates, place, nil)
        case let .agenda(entry, place): (.agenda, place, entry)
        case .search: (.elsewhere, nil, nil)
        }
        return HStack(spacing: 8) {
            RowDate(item: item, today: model.today, inAgenda: dates == .agenda, entry: entry, textSize: 15)
            Text(item.title)
                .scaledFont(size: 17)
                .strikethrough(done)
                .foregroundStyle(theme.color(done ? \.muted : \.fg))
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            RowGlyphs(item: item, today: model.today,
                      move: model.index.repeatMove(of: item, today: model.today), iconSize: 14, dropsToFit: false)
            Spacer(minLength: 8)
            if let place {
                Text(place)
                    .scaledFont(size: 15)
                    .foregroundStyle(theme.color(\.muted))
                    .lineLimit(1)
                    .layoutPriority(-1)
                    .accessibilityLabel("In \(place)")
                    .opensParent(of: item, model: model)
            }
        }
        .foregroundStyle(theme.color(\.muted))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Whether the row names its project or area on its line.
    private var hasPlace: Bool {
        switch meta {
        case let .row(_, place): place != nil
        case .agenda: true
        case .search: false
        }
    }

    private func searchBody(words: [String], place: String) -> some View {
        let done = item.properties.status.isClosed
        let fill = theme.color(\.due).opacity(theme.isDark ? 0.3 : 0.25)
        return VStack(alignment: .leading, spacing: 3) {
            Text(item.title.highlighting(words, fill: fill))
                .scaledFont(size: 17)
                .strikethrough(done)
                .foregroundStyle(theme.color(done ? \.muted : \.fg))
                .lineLimit(2)
            Text(place)
                .scaledFont(size: 13)
                .foregroundStyle(theme.color(\.muted))
                .lineLimit(1)
            if let summary = item.summary, words.contains(where: { summary.localizedStandardContains($0) }) {
                Text(summary.highlighting(words, fill: fill))
                    .scaledFont(size: 15)
                    .foregroundStyle(theme.color(\.fg))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open() {
        if nav.isPicking {
            nav.togglePicked(item.path)
        } else {
            nav.push(.file(item.path))
        }
    }

    private func toggle() {
        let wasDone = item.properties.status.isClosed
        nav.play(wasDone ? .pick : .complete)
        Task { await model.toggleCompletion(item) }
    }
}

/// A project in the Tasks tab, on an area's or a tag's screen, on one line: its ring, name, deadline and open-task count,
/// opening its tasks.
struct PhoneProjectRow: View {
    let model: AppModel
    let progress: ProjectProgress
    /// The row's level on the Tasks tab, which pads its icon past the fold column; nil on other screens.
    var depth: Int? = nil
    @Environment(PhoneNavigation.self) private var nav
    @Environment(\.theme) private var theme

    var body: some View {
        let project = progress.project
        let p = project.properties
        VStack(spacing: 0) {
            Button { nav.push(project.isLogged ? .file(project.path) : .project(project.path)) } label: {
                HStack(spacing: 12) {
                    ProgressRing(progress)
                        .scaleEffect(22 / 14)
                        .foregroundStyle(theme.color(\.accent))
                        .frame(width: 24)
                    Text(project.title)
                        .scaledFont(size: 17, weight: depth == nil ? .semibold : .regular)
                        .foregroundStyle(theme.color(p.status.isClosed ? \.muted : depth == nil ? \.strong : \.fg))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let deadline = p.deadline, !p.status.isClosed {
                        let overdue = deadline < model.today
                        HStack(spacing: 4) {
                            Image(systemName: AgendaEntry.Kind.deadline.systemImage)
                                .scaledFont(size: 14)
                                .foregroundStyle(theme.color(\.deadline))
                            Text(deadline.relativeLabel(today: model.today).capitalizedFirst)
                                .scaledFont(size: 15)
                                .foregroundStyle(theme.color(overdue ? \.deadline : \.muted))
                        }
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Deadline \(deadline.relativeLabel(today: model.today))\(overdue ? ", overdue" : "")")
                    }
                    if progress.open > 0 {
                        Text("\(progress.open)")
                            .scaledFont(size: 15)
                            .monospacedDigit()
                            .foregroundStyle(theme.color(\.muted))
                            .accessibilityLabel("^[\(progress.open) open task](inflect: true)")
                    }
                }
                .padding(.leading, PhoneFoldColumn.width(depth: depth))
                .padding(.trailing, 16)
                .scaledMinHeight(46)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .contextMenu { PhoneFileMenu(model: model, item: project) }
    }
}

/// An area on one line: its cube and name, opening its screen. In the Tasks tab its chevron folds the projects under it,
/// and a folded area counts them; on other screens it counts the projects and open tasks filed in it.
struct PhoneAreaRow: View {
    let model: AppModel
    let area: Item
    /// How many projects the Tasks tab lists under it, which puts the fold column before it; nil on other screens.
    var listed: Int? = nil
    @Environment(PhoneNavigation.self) private var nav
    @Environment(\.theme) private var theme

    var body: some View {
        let folds = listed ?? 0 > 0
        HStack(spacing: 0) {
            if folds {
                PhoneFoldColumn(name: area.title, isFolded: model.isAreaFolded(area.path)) {
                    model.toggleAreaFolded(area.path)
                }
            }
            Button { nav.push(.area(area.path)) } label: {
                HStack(spacing: 12) {
                    AreaIcon(size: listed == nil ? 24 : 22).frame(width: 24)
                    Text(area.title)
                        .scaledFont(size: 17, weight: .semibold)
                        .foregroundStyle(theme.color(\.strong))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let counts {
                        Text(counts)
                            .scaledFont(size: 15)
                            .foregroundStyle(theme.color(\.muted))
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                .padding(.leading, folds ? 0 : PhoneFoldColumn.width(depth: listed == nil ? nil : 0))
                .padding(.trailing, 16)
                .scaledMinHeight(46)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .contextMenu { PhoneFileMenu(model: model, item: area) }
    }

    /// The counts at the row's end; nil for none.
    private var counts: String? {
        if let listed {
            return listed > 0 && model.isAreaFolded(area.path) ? projects(listed) : nil
        }
        let open = model.index.tasks(in: area).count { !$0.properties.status.isClosed }
        return "\(projects(model.index.projects(in: area).count)) · \(tasks(open))"
    }

    private func projects(_ count: Int) -> String {
        count == 1 ? "1 project" : "\(count) projects"
    }
}

/// A note in a folder's or a tag's screen or search: its page, title, and subtasks and folder (not in a folder's screen),
/// opening its file.
struct PhoneNoteRow: View {
    let model: AppModel
    let note: Item
    var showsFolder = true
    @Environment(PhoneNavigation.self) private var nav
    @Environment(\.theme) private var theme

    var body: some View {
        let folder = Vault.folder(of: note.path)
        let subtasks = note.subtasks
        let meta = (subtasks.total > 0 ? ["\(subtasks.done)/\(subtasks.total)"] : []) + (showsFolder ? [folder.isEmpty ? "Loose" : folder] : [])
        VStack(spacing: 0) {
            Button { nav.push(.file(note.path)) } label: {
                HStack(spacing: 12) {
                    NoteIcon(size: 22).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(note.title)
                            .scaledFont(size: 17)
                            .foregroundStyle(theme.color(\.fg))
                            .lineLimit(2)
                        if !meta.isEmpty {
                            Text(meta.joined(separator: " · "))
                                .scaledFont(size: 13)
                                .foregroundStyle(theme.color(\.muted))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}

/// An area's heading inside a list: its cube and name over a rule. Its own tasks follow, then its projects' groups.
struct PhoneAreaHeader: View {
    let area: Item
    var isFirst = false
    @Environment(PhoneNavigation.self) private var nav
    @Environment(\.theme) private var theme

    var body: some View {
        Button { if !nav.isPicking { nav.push(.page(of: area)) } } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    AreaIcon(size: 20)
                    Text(area.title).scaledFont(size: 20, weight: .bold).foregroundStyle(theme.color(\.strong)).lineLimit(1)
                }
                Hairline()
            }
            .padding(.horizontal, 16)
            .padding(.top, isFirst ? 6 : 22)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("Opens the area")
    }
}

/// A project's heading inside a list: its ring, name and area over a rule. Under its area's heading (`isUnderArea`)
/// it has no rule.
struct PhoneProjectHeader: View {
    let model: AppModel
    let project: Item
    @Environment(PhoneNavigation.self) private var nav
    @Environment(\.theme) private var theme

    var body: some View {
        let progress = model.index.progress(of: project)
        let isUnderArea = model.index.area(of: project) != nil
        let area = project.properties.area?.title
        Button { if !nav.isPicking { nav.push(.page(of: project)) } } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    ProgressRing(progress)
                        .foregroundStyle(theme.color(\.accent))
                        .scaleEffect(20 / 14)
                        .frame(width: 20, height: 20)
                    Text(project.title)
                        .scaledFont(size: 20, weight: .bold)
                        .foregroundStyle(theme.color(\.strong))
                        .lineLimit(1)
                    if let area, !isUnderArea {
                        Text(area).scaledFont(size: 15).foregroundStyle(theme.color(\.muted)).lineLimit(1)
                    }
                }
                if !isUnderArea { Hairline() }
            }
            .padding(.horizontal, 16)
            .padding(.top, isUnderArea ? 14 : 22)
            .padding(.bottom, isUnderArea ? 4 : 0)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("Opens the project")
    }
}

extension View {
    /// A tap on a row's place opens `item`'s project or area, when it has one, unless the list is picking (then it picks
    /// the row, as the rest of the row does); the row's other taps still open the row.
    func opensParent(of item: Item, model: AppModel) -> some View {
        modifier(OpensParent(item: item, model: model))
    }
}

private struct OpensParent: ViewModifier {
    let item: Item
    let model: AppModel
    @Environment(PhoneNavigation.self) private var nav

    func body(content: Content) -> some View {
        if !nav.isPicking, let parent = model.index.parent(of: item) {
            content
                .contentShape(.rect)
                .onTapGesture { nav.push(.page(of: parent)) }
        } else {
            content
        }
    }
}

/// The menu a press and hold opens on a row: complete and, on a task, Agenda up top; then status, dates, move (to an
/// area for a project), share, select (only in the list on screen) and trash. On an area: its file, share and trash.
struct PhoneFileMenu: View {
    let model: AppModel
    let item: Item
    /// False for a row that isn't in the list on screen, which has no picking to join.
    var canSelect = true
    @Environment(PhoneNavigation.self) private var nav

    var body: some View {
        if item.properties.kind == .area {
            areaItems
        } else {
            fileItems
        }
    }

    @ViewBuilder private var areaItems: some View {
        Button("Area File", systemImage: "doc.text") { nav.push(.file(item.path)) }
        if let url = model.vault?.url(for: item.path) {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            Task { await model.moveToTrash([item.path]) }
        }
    }

    @ViewBuilder private var fileItems: some View {
        let path = item.path
        let isDone = item.properties.status.isClosed
        ControlGroup {
            Button {
                nav.play(isDone ? .pick : .complete)
                Task { await model.toggleCompletion(item) }
            } label: {
                Label(isDone ? "Reopen" : "Complete", systemImage: isDone ? "arrow.uturn.backward.circle" : "checkmark.circle")
            }
            if item.properties.kind == .task {
                Toggle("Agenda", systemImage: "star", isOn: Binding { item.properties.onAgenda } set: { isOn in
                    nav.play(.pick)
                    Task { await model.setAgenda(isOn, of: [path]) }
                })
            }
        }
        let (repeating, move) = RepeatWording.statusContext(of: [item], index: model.index, today: model.today)
        Picker(selection: Binding { item.properties.status } set: { status in
            nav.play(.pick)
            Task { await model.setStatus(status, in: path) }
        }) {
            ForEach(Status.choices(for: item.properties.kind), id: \.self) {
                Text(RepeatWording.statusHelp($0, repeating: repeating, move: move, current: item.properties.status,
                                              today: model.today)).tag($0)
            }
        } label: {
            Label("Status", systemImage: "circle.dashed")
        }
        .pickerStyle(.menu)
        Button("Move", systemImage: "folder") {
            nav.sheet = item.properties.kind == .task ? .move(paths: [path]) : .area(paths: [path])
        }
        Button("Schedule", systemImage: "calendar") { nav.sheet = .date(.due, paths: [path]) }
        Button("Deadline", systemImage: "flag") { nav.sheet = .date(.deadline, paths: [path]) }
        Divider()
        if let url = model.vault?.url(for: path) {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        if canSelect, nav.pickable.contains(path) {
            Button("Select", systemImage: "checkmark.circle") { nav.startPicking(path) }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            if !model.asksBeforeTrashing([path]) { nav.play(.trash) }
            Task { await model.moveToTrash([path]) }
        }
    }
}
#endif
