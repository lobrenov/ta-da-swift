import Foundation

/// How a browser list groups its tasks.
public enum Grouping: String, CaseIterable, Sendable {
    /// By area ▸ project, as `VaultIndex.grouped` does.
    case project = "Project"
    case status = "Status"
    /// Today, Upcoming and Someday by `dueDate` and `deadline` together, then Completed.
    case date = "Date"
    /// Open, then Completed.
    case open = "Open"
    /// Open tasks under each tag they carry, by full path, then No tag, then Completed.
    case tag = "Tag"
}

/// A group of a Status, Date, Open or Tag list.
public struct ListSection: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case status(Status)
        case date(DateGroup)
        case open
        case completed
        case tag(Tag)
        case untagged
    }

    /// Open tasks by their nearer date.
    public enum DateGroup: String, CaseIterable, Sendable {
        /// On the Agenda, or due or at its deadline today or earlier.
        case today = "Today"
        /// A due date or deadline after today, and none by today.
        case upcoming = "Upcoming"
        /// Neither date.
        case someday = "Someday"
    }

    public var kind: Kind
    public var tasks: [Item]

    public init(kind: Kind, tasks: [Item]) {
        self.kind = kind
        self.tasks = tasks
    }

    public var title: String {
        switch kind {
        case .status(let status): status.rawValue
        case .date(let group): group.rawValue
        case .open: "Open"
        case .completed: "Completed"
        case .tag(let tag): "#" + tag.name
        case .untagged: "No tag"
        }
    }

    public var id: String { title }

    /// Status groups' order, top to bottom. Ongoing, a project's status, follows Doing.
    public static let statusOrder: [Status] = [.doing, .ongoing, .blocked, .notStarted, .done, .cancelled]

    /// `tasks` split by `grouping`, keeping their order within each section and leaving empty sections out.
    /// `.project` groups by area ▸ project (`VaultIndex.grouped`); here it gives Open and Completed.
    public static func sections(_ tasks: [Item], by grouping: Grouping, today: LocalDate) -> [ListSection] {
        let open = tasks.filter { !$0.properties.status.isClosed }
        let closed = tasks.filter { $0.properties.status.isClosed }
        let sections: [ListSection]
        switch grouping {
        case .status:
            sections = statusOrder.map { status in ListSection(kind: .status(status), tasks: tasks.filter { $0.properties.status == status }) }
        case .date:
            sections = DateGroup.allCases.map { group in
                ListSection(kind: .date(group), tasks: open.filter { dateGroup(of: $0, today: today) == group })
            } + [ListSection(kind: .completed, tasks: closed)]
        case .tag:
            var tags: [String: Tag] = [:]
            for use in open.flatMap(\.tags) where tags[use.tag.path] == nil { tags[use.tag.path] = use.tag }
            sections = tags.values.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }.map { tag in
                ListSection(kind: .tag(tag), tasks: open.filter { $0.tags.contains { $0.tag.path == tag.path } })
            } + [ListSection(kind: .untagged, tasks: open.filter(\.tags.isEmpty)), ListSection(kind: .completed, tasks: closed)]
        case .open, .project:
            sections = [ListSection(kind: .open, tasks: open), ListSection(kind: .completed, tasks: closed)]
        }
        return sections.filter { !$0.tasks.isEmpty }
    }

    /// Where an open item goes when grouped by date.
    public static func dateGroup(of item: Item, today: LocalDate) -> DateGroup {
        let dates = [item.properties.dueDate, item.properties.deadline].compactMap { $0 }
        if item.properties.onAgenda || dates.contains(where: { $0 <= today }) { return .today }
        return dates.isEmpty ? .someday : .upcoming
    }
}

/// The tags picked to narrow a list. A file passes when it carries a picked tag or a child of one, or carries no tag
/// while `untagged` is picked; with none picked, every file passes.
public struct TagFilter: Hashable, Sendable {
    /// Picked tags' paths, and `untagged` for No tag.
    public var picked: Set<String>

    /// No tag's pick: an empty path, which no tag has.
    public static let untagged = ""

    public init(picked: Set<String> = []) {
        self.picked = picked
    }

    public var isActive: Bool { !picked.isEmpty }

    public func matches(_ item: Item) -> Bool {
        guard isActive else { return true }
        if item.tags.isEmpty { return picked.contains(Self.untagged) }
        return item.tags.contains { use in
            picked.contains(use.tag.path) || picked.contains { use.tag.path.hasPrefix($0 + "/") }
        }
    }

    public func apply(_ items: [Item]) -> [Item] {
        isActive ? items.filter(matches) : items
    }

    /// The tags `items` carry and their parents, each with how many of the items carry it or a child of it, so a
    /// tag's count is what picking it shows. By path, as the tag tree sorts. Each tag keeps its first spelling.
    public static func tags(of items: [Item]) -> [(tag: Tag, count: Int)] {
        var found: [String: (tag: Tag, count: Int)] = [:]
        for item in items {
            var seen: Set<String> = []
            for use in item.tags {
                var node: Tag? = use.tag
                while let tag = node, seen.insert(tag.path).inserted {
                    found[tag.path] = (found[tag.path]?.tag ?? tag, (found[tag.path]?.count ?? 0) + 1)
                    node = tag.parent
                }
            }
        }
        return found.values.sorted { $0.tag.path.localizedStandardCompare($1.tag.path) == .orderedAscending }
    }
}
