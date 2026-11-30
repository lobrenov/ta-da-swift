// The iPhone's navigation: the five tabs, each tab's pushed screens, the sheet on top, the rows picked by swiping,
// the rows the move and area sheets list, and the haptic each action plays. Nothing here is iOS-only, so the tests
// run with the Mac's.
import SwiftUI
import TaDaCore

enum PhoneTab: Hashable, Codable {
    case agenda, tasks, tags, notes, other
}

/// A screen pushed onto a tab's stack.
enum PhoneRoute: Hashable, Codable {
    /// A task's or project's file.
    case file(String)
    /// The loose tasks: those with no project or area.
    case loose
    /// A project's tasks.
    case project(String)
    /// An area's projects and tasks.
    case area(String)
    /// Settings, scrolled to a section.
    case settings(SettingsSection)
    /// Settings ▸ Integrations: Calendar and Reminders.
    case integrations
    case logbook
    /// The images in `Ta Da/attachments/`.
    case attachments
    /// One image, by path.
    case attachment(String)
    case trash
    /// A tag's page, by path; nil for Untagged.
    case tag(String?)
    /// A notes folder's notes and subfolders, by path; `""` for Loose, the top level.
    case folder(String)

    /// A task's parent's screen: an area's page, or a project's tasks.
    static func page(of parent: Item) -> PhoneRoute {
        parent.properties.kind == .area ? .area(parent.path) : .project(parent.path)
    }

    /// The file the screen shows, if it shows one.
    var path: String? {
        switch self {
        case let .file(path), let .project(path), let .area(path): path
        case .loose, .settings, .integrations, .logbook, .attachments, .attachment, .trash, .tag, .folder: nil
        }
    }
}

enum SettingsSection: String, Hashable, CaseIterable, Codable {
    case vault, themes, editor, dailyNotes, notifications, haptics, about

    var title: String {
        switch self {
        case .vault: "Vault"
        case .themes: "Themes"
        case .editor: "Editor"
        case .dailyNotes: "Daily notes"
        case .notifications: "Notifications"
        case .haptics: "Haptics"
        case .about: "About"
        }
    }
}

/// A picker over everything: a due date or deadline for one or more files, a project or area for tasks, an area
/// for projects, or a file's tags.
enum PhoneSheet: Identifiable {
    case date(AgendaEntry.Kind, paths: [String])
    case move(paths: [String])
    case area(paths: [String])
    case tags(path: String)

    var id: String {
        switch self {
        case let .date(kind, paths): "\(kind)\(paths)"
        case let .move(paths): "move\(paths)"
        case let .area(paths): "area\(paths)"
        case let .tags(path): "tags\(path)"
        }
    }
}

/// A row of the move sheet (for tasks) or the area sheet (for projects).
enum PhoneMoveRow: Hashable, Identifiable {
    /// Takes the files out of their project or area: Loose tasks, or No area.
    case none
    case project(ProjectProgress)
    case area(Item)
    /// Creates the area the files all name that has no file.
    case createArea(String)

    var id: String {
        switch self {
        case .none: "none"
        case let .project(progress): progress.project.path
        case let .area(area): area.path
        case let .createArea(name): "create \(name)"
        }
    }

    /// The move sheet for `tasks` and what's typed in its search: Create Area when the tasks all name the same area
    /// that has no file; Loose tasks and the active projects without an area; then each area with its active projects.
    /// The tasks' own project is listed when it's done. Typing keeps the rows whose titles contain the text and drops
    /// Create Area and Loose tasks.
    static func moveGroups(index: VaultIndex, tasks: [Item], query: String) -> [[PhoneMoveRow]] {
        let name = query.trimmingCharacters(in: .whitespaces)
        func matches(_ title: String) -> Bool { name.isEmpty || title.localizedStandardContains(name) }
        let current = currentParent(index: index, files: tasks) ?? nil
        func projects(_ projects: [ProjectProgress], in area: Item?) -> [PhoneMoveRow] {
            var projects = projects
            if let current, current.properties.kind == .project, current.properties.status.isClosed,
               index.area(of: current)?.path == area?.path {
                projects = (projects + [index.progress(of: current)]).sorted { VaultIndex.byTitle($0.project, $1.project) }
            }
            return projects.filter { matches($0.project.title) }.map { .project($0) }
        }
        var groups: [[PhoneMoveRow]] = []
        if name.isEmpty, let area = unresolvedArea(index: index, files: tasks) { groups.append([.createArea(area)]) }
        groups.append((name.isEmpty ? [.none] : []) + projects(index.looseProjects(), in: nil))
        for entry in index.areaProjects() {
            groups.append((matches(entry.area.title) ? [.area(entry.area)] : []) + projects(entry.projects, in: entry.area))
        }
        return groups.filter { !$0.isEmpty }
    }

    /// The area sheet for `projects`: Create Area when they all name the same area that has no file; the areas whose
    /// titles contain what's typed; then No area until something's typed.
    static func areaGroups(index: VaultIndex, projects: [Item], query: String) -> [[PhoneMoveRow]] {
        let name = query.trimmingCharacters(in: .whitespaces)
        var groups: [[PhoneMoveRow]] = []
        if name.isEmpty, let area = unresolvedArea(index: index, files: projects) { groups.append([.createArea(area)]) }
        groups.append(index.areas.sorted(by: VaultIndex.byTitle)
            .filter { name.isEmpty || $0.title.localizedStandardContains(name) }.map { .area($0) })
        if name.isEmpty { groups.append([.none]) }
        return groups.filter { !$0.isEmpty }
    }

    /// The parent `files` share: `.some(parent)`, `.some(nil)` when none of them names a project or area, or nil when
    /// they differ or name one that has no file.
    static func currentParent(index: VaultIndex, files: [Item]) -> Item?? {
        let parents = Set(files.map { index.parent(of: $0)?.path })
        guard parents.count == 1, let path = parents.first else { return nil }
        if let path { return .some(index[path]) }
        return files.allSatisfy { $0.properties.project == nil && $0.properties.area == nil } ? .some(nil) : nil
    }

    /// The area title every one of `files` names when no area has it.
    private static func unresolvedArea(index: VaultIndex, files: [Item]) -> String? {
        let names = Set(files.map { file in file.properties.area.flatMap { index.parent(of: file) == nil ? $0.title : nil } })
        return names.count == 1 ? names.first ?? nil : nil
    }
}

/// What the device plays for an action (the canvas's haptics note).
enum Haptic: Equatable {
    /// A task completed.
    case complete
    /// A subtask checked or unchecked.
    case subtask
    /// The floating + pressed, or the pull to search arming.
    case press
    /// A row picked, or a status, date or project picked.
    case pick
    /// Files moved to the trash.
    case trash
    /// Empty Trash confirmed.
    case emptyTrash

    var feedback: SensoryFeedback {
        switch self {
        case .complete: .success
        case .subtask: .impact(weight: .light)
        case .press: .impact(weight: .medium)
        case .pick: .selection
        case .trash: .impact(flexibility: .rigid)
        case .emptyTrash: .warning
        }
    }
}

/// What tapping the tab that's already selected does.
enum PhoneTabReselect: Equatable {
    case popToRoot, showAgendaToday
}

@Observable final class PhoneNavigation {
    var tab = PhoneTab.agenda
    /// Each tab's pushed screens, so a tab keeps its place while another is shown.
    var stacks: [PhoneTab: [PhoneRoute]] = [:]
    var sheet: PhoneSheet?

    /// Rows picked by swiping or Select, in the order they were picked. Picking hides the tab bar for the action bar.
    var picked: [String] = []
    var isPicking = false
    /// The rows of the list being picked from, top to bottom, for Select All.
    var pickable: [String] = []

    /// The last haptic asked for; each new one plays once.
    private(set) var haptic: (Haptic, Int)?
    private var hapticCount = 0

    func play(_ haptic: Haptic) {
        hapticCount += 1
        self.haptic = (haptic, hapticCount)
    }

    func push(_ route: PhoneRoute) {
        stacks[tab, default: []].append(route)
    }

    func pop() {
        _ = stacks[tab]?.popLast()
    }

    /// Points every tab's screens for `route` at `replacement`, as after a rename.
    func replace(_ route: PhoneRoute, with replacement: PhoneRoute) {
        stacks = stacks.mapValues { routes in routes.map { $0 == route ? replacement : $0 } }
    }

    /// Takes the screens for the image at `path` out of every tab, as after it moves to Trash.
    func dropAttachment(_ path: String) {
        stacks = stacks.mapValues { routes in routes.filter { $0 != .attachment(path) } }
    }

    /// Points every tab's screens for the tag at `old`, and its children, at `new`, or takes them out when `new` is nil.
    func followTag(_ old: String, to new: String?) {
        stacks = stacks.mapValues { routes in
            routes.compactMap { route in
                guard case let .tag(path?) = route else { return route }
                return AppModel.followedTagPath(path, from: old, to: new).map { .tag($0) }
            }
        }
    }

    /// Takes the screens for files that are gone out of every tab, as after a delete.
    func dropScreens(where isGone: (String) -> Bool) {
        stacks = stacks.mapValues { routes in routes.filter { $0.path.map { !isGone($0) } ?? true } }
    }

    /// What tapping `tab` does when it's the selected one: pop its pushed screens, else (on the Agenda) go to today.
    func reselection(of tab: PhoneTab, agenda: AppModel.AgendaSelection, today: LocalDate) -> PhoneTabReselect? {
        guard tab == self.tab else { return nil }
        if !(stacks[tab] ?? []).isEmpty { return .popToRoot }
        return tab == .agenda && agenda != .day(today) ? .showAgendaToday : nil
    }

    /// Shows what an intent or Handoff asked for: a task under its project's, area's or Loose's screen, a project or area
    /// on its own, in the Tasks tab (the Logbook's in Other, a note under its folder in Notes); the Agenda, Loose tasks or
    /// the Logbook.
    func show(_ request: AppModel.OpenRequest, in index: VaultIndex) {
        switch request {
        case let .file(path):
            guard let item = index[path] else { return }
            let parent = index.parent(of: item).map(PhoneRoute.page) ?? .loose
            if item.isLogged {
                tab = .other
                stacks[.other] = [.logbook, .file(path)]
            } else if item.properties.kind == .note {
                tab = .notes
                stacks[.notes] = [.folder(Vault.folder(of: path)), .file(path)]
            } else {
                tab = .tasks
                stacks[.tasks] = item.properties.kind == .task ? [parent, .file(path)] : [.page(of: item)]
            }
        case .domain(.loose):
            tab = .tasks
            stacks[.tasks] = [.loose]
        case .domain(.logbook):
            tab = .other
            stacks[.other] = [.logbook]
        case .domain:
            tab = .agenda
            stacks[.agenda] = []
        case .newTask:
            break
        }
    }

    /// A new loose task, as Loose tasks' + makes one, shown with its title ready to type.
    func showNewTask(_ model: AppModel) async {
        model.domain = .loose
        await model.newTask()
        if let path = model.selection { show(.file(path), in: model.index) }
    }

    func stack(_ tab: PhoneTab) -> Binding<[PhoneRoute]> {
        Binding { self.stacks[tab] ?? [] } set: { self.stacks[tab] = $0 }
    }

    // MARK: Picking

    /// The spring every picking change shares: a swiped row's return, its highlight, the circles and the bars.
    static let pickSpring = Animation.spring(duration: 0.25, bounce: 0.3)
    /// How a row's highlight and circle fade in and out over that spring.
    static let pickFade = Animation.easeOut(duration: 0.25)

    func startPicking(_ path: String? = nil) {
        withMotion(Self.pickSpring) {
            isPicking = true
            picked = path.map { [$0] } ?? []
        }
        if path != nil { play(.pick) }
    }

    func endPicking() {
        withMotion(Self.pickSpring) {
            isPicking = false
            picked = []
        }
    }

    /// Picks or unpicks a row; unpicking the last one ends picking.
    func togglePicked(_ path: String) {
        withMotion(Self.pickSpring) {
            if let i = picked.firstIndex(of: path) {
                picked.remove(at: i)
                if picked.isEmpty { isPicking = false }
            } else {
                picked.append(path)
            }
        }
        play(.pick)
    }

    /// Picks or unpicks a row, starting picking if it hasn't started.
    func pick(_ path: String) {
        isPicking ? togglePicked(path) : startPicking(path)
    }

    /// Sets the rows of the list on screen; picked rows it no longer shows are unpicked, and picking ends when that
    /// leaves none.
    func setPickable(_ paths: [String]) {
        pickable = paths
        let shown = Set(paths)
        let kept = picked.filter(shown.contains)
        guard kept.count != picked.count else { return }
        picked = kept
        if kept.isEmpty { endPicking() }
    }

    func pickAll() {
        withMotion(Self.pickSpring) { picked = pickable }
        play(.pick)
    }
}

extension View {
    /// Plays the navigation's haptics, unless Settings ▸ Haptics is off.
    func phoneHaptics(_ nav: PhoneNavigation, enabled: Bool) -> some View {
        sensoryFeedback(trigger: nav.haptic?.1) { _, _ in
            enabled ? nav.haptic?.0.feedback : nil
        }
    }
}

extension AgendaEntry.Kind {
    /// What the date sheet writes: the dates of the kinds the user changed, due date first; nil clears one.
    static func changes(_ changed: Set<Self>, in days: [Self: LocalDate?]) -> [(Self, LocalDate?)] {
        [Self.due, .deadline].filter(changed.contains).map { ($0, days[$0] ?? nil) }
    }
}
