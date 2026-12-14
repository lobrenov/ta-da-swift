// The Mac window's layouts (Settings ▸ Appearance): Roomy, the sidebar beside the workspace; Comfortable, a labelled
// rail; Compact, an icon rail. With a rail, one list panel shows the picked section, and Tasks, Tags and two-pane Notes
// step from their root list into a page and back.
import Foundation

enum WindowLayout: String, CaseIterable, Identifiable {
    case roomy, comfortable, compact

    var id: Self { self }

    var title: String { rawValue.capitalized }

    /// Comfortable and Compact: a rail and one list panel.
    var hasRail: Bool { self != .roomy }
}

/// Where the Agenda sits with a rail: a rail section, or a panel at the window's right.
enum AgendaPlacement: String, CaseIterable, Identifiable {
    case left, right

    var id: Self { self }

    var title: String { self == .left ? "Left sidebar" : "Right sidebar" }
}

/// Notes with a rail: the folder tree with its notes inline, or the folder tree then a folder's page.
enum NotesLayout: String, CaseIterable, Identifiable {
    case tree, twoPane

    var id: Self { self }

    var title: String { self == .tree ? "Tree" : "Two-pane" }
}

/// Tasks with a rail: Loose tasks, projects and areas as a tree with their tasks inline, or the hierarchy then a page.
enum TasksLayout: String, CaseIterable, Identifiable {
    case tree, twoPane

    var id: Self { self }

    var title: String { self == .tree ? "Tree" : "Two-pane" }
}

/// A rail's sections, top to bottom.
enum RailSection: Hashable {
    case search, agenda, tasks, tags, notes, logbook, files, trash
}

extension AppModel {
    /// The rail section that shows `domain`.
    static func railSection(for domain: Domain) -> RailSection {
        switch domain {
        case .agenda: .agenda
        case .loose, .project, .area: .tasks
        case .tag: .tags
        case .folder: .notes
        case .logbook: .logbook
        case .attachments: .files
        case .trash: .trash
        }
    }

    /// The Agenda is a panel at the window's right, not a rail section.
    var agendaInSidePanel: Bool { layout.hasRail && agendaPlacement == .right }

    /// A rail pick: Search; the Agenda, Logbook, Files and Trash show their page; Tasks, Tags and Notes show their root
    /// list, also when picked again from a page.
    func pick(_ section: RailSection) {
        switch section {
        case .search:
            railSection = .search
            searchFocusRequest += 1
        case .agenda, .logbook, .files, .trash:
            let domain: Domain = switch section {
            case .agenda: .agenda
            case .logbook: .logbook
            case .files: .attachments
            default: .trash
            }
            show(domain)
            if !(section == .agenda && agendaInSidePanel) { railSection = section }
        case .tasks, .tags, .notes:
            searchText = ""
            railSection = section
            listAtRoot = true
        }
    }

    /// ‹ Tasks, ‹ Tags or ‹ Notes: from a page back to the section's root list.
    func backToRoot() {
        listAtRoot = true
    }

    /// A layout or Agenda placement change: the Agenda section, once it's a panel, gives way to Tasks.
    func fitRailToLayout() {
        guard agendaInSidePanel, railSection == .agenda else { return }
        railSection = .tasks
        listAtRoot = true
    }
}
