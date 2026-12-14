import Foundation

/// Tasks as a tree: Loose tasks, then loose projects by title, then each area by title with its projects. Logged files are
/// left out.
public struct TaskTree: Hashable, Sendable {
    /// A parent and the tasks filed straight under it, by their earliest date, then title. Loose tasks has no parent.
    public struct Branch: Hashable, Sendable, Identifiable {
        public var parent: Item?
        public var open: [Item]
        /// Done and Cancelled tasks that aren't logged.
        public var completed: [Item]
        /// An area's active projects, by title.
        public var projects: [Branch]

        public var id: String { parent?.path ?? "" }

        /// Open tasks here and in its projects.
        public var openCount: Int { open.count + projects.reduce(0) { $0 + $1.openCount } }

        var isEmpty: Bool { open.isEmpty && completed.isEmpty && projects.isEmpty }

        /// Only the tasks `filter` matches, and the projects left with one.
        func pruned(by filter: TagFilter) -> Branch {
            Branch(parent: parent, open: filter.apply(open), completed: filter.apply(completed),
                   projects: projects.map { $0.pruned(by: filter) }.filter { !$0.isEmpty })
        }
    }

    public var loose: Branch
    public var projects: [Branch]
    public var areas: [Branch]

    /// Loose tasks, the loose projects, then the areas.
    public var branches: [Branch] { [loose] + projects + areas }
}

extension VaultIndex {
    /// The task tree. While `filter` is active, it holds only the tasks it matches and the branches that lead to them.
    public func taskTree(filter: TagFilter = TagFilter()) -> TaskTree {
        func branch(_ parent: Item, projects: [Branch] = []) -> Branch {
            let tasks = tasks(in: parent)
            return Branch(parent: parent, open: tasks.filter { !$0.properties.status.isClosed },
                          completed: tasks.filter { $0.properties.status.isClosed }, projects: projects)
        }
        let looseTasks = tasks.filter { $0.properties.kind == .task && parent(of: $0) == nil }.sorted(by: Self.byDate)
        var tree = TaskTree(
            loose: Branch(parent: nil, open: looseTasks.filter { !$0.properties.status.isClosed },
                          completed: looseTasks.filter { $0.properties.status.isClosed }, projects: []),
            projects: looseProjects().map { branch($0.project) },
            areas: areaProjects().map { branch($0.area, projects: $0.projects.map { branch($0.project) }) })
        guard filter.isActive else { return tree }
        tree.loose = tree.loose.pruned(by: filter)
        tree.projects = tree.projects.map { $0.pruned(by: filter) }.filter { !$0.isEmpty }
        tree.areas = tree.areas.map { $0.pruned(by: filter) }.filter { !$0.isEmpty }
        return tree
    }

    private typealias Branch = TaskTree.Branch
}
