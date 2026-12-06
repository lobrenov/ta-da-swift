/// One file's status to set.
public struct StatusChange: Hashable, Sendable {
    public var path: String
    public var status: Status

    public init(path: String, status: Status) {
        self.path = path
        self.status = status
    }
}

/// Closing a project that still has open tasks: they're closed with it, or nothing changes.
public struct CompletionQuestion: Hashable, Sendable {
    public var project: Item
    /// Done or Cancelled: what the project is set to.
    public var status: Status
    /// The project's open tasks as they were when asked about.
    public var tasks: [Item]

    public init(project: Item, status: Status, tasks: [Item]) {
        self.project = project
        self.status = status
        self.tasks = tasks
    }
}

/// Logged files to put back after the changes: `paths` are moved (`Vault.unlog`), then `doing`, a subset of them or the
/// projects brought back, are set to Doing.
public struct UnlogRequest: Hashable, Sendable {
    public var paths: [String]
    public var doing: [String]

    public init(paths: [String], doing: [String]) {
        self.paths = paths
        self.doing = doing
    }
}

/// The question to ask first, or the files to set in order and the logged files to put back after them.
public enum StatusPlan: Hashable, Sendable {
    case ask(CompletionQuestion)
    case changes([StatusChange], unlog: UnlogRequest?)
}

/// What changing a status does to other files: closing a project that has open tasks asks first, and reopening a Done or
/// Cancelled task reopens its Done or Cancelled project to Doing. Reopening a logged file puts it back out of the Logbook,
/// with its logged project as Doing.
public enum StatusRules {
    /// Setting `status` on `item`. Areas and notes have no status, so they change nothing.
    public static func plan(_ status: Status, for item: Item, in index: VaultIndex) -> StatusPlan {
        let kind = item.properties.kind
        guard kind == .task || kind == .project else { return .changes([], unlog: nil) }
        if kind == .project, status.isClosed {
            let tasks = index.openTasks(in: item)
            if !tasks.isEmpty { return .ask(CompletionQuestion(project: item, status: status, tasks: tasks)) }
        }
        var changes = [StatusChange(path: item.path, status: status)]
        guard !status.isClosed else { return .changes(changes, unlog: nil) }
        let wasClosed = item.properties.status.isClosed || item.isLogged
        var unlog = UnlogRequest(paths: item.isLogged ? [item.path] : [], doing: [])
        let project = kind == .task ? index.project(of: item) : nil
        if let project, project.isLogged {
            if !item.isLogged { unlog.paths.append(project.path) }
            unlog.doing.append(project.path)
        } else if let project, wasClosed, project.properties.status.isClosed {
            changes.append(StatusChange(path: project.path, status: .doing))
        }
        return .changes(changes, unlog: unlog.paths.isEmpty ? nil : unlog)
    }

    /// Done or Cancelled → Not Started, anything else → Done: what a checkbox and Complete do.
    public static func toggle(_ item: Item, in index: VaultIndex) -> StatusPlan {
        plan(item.properties.status.isClosed ? .notStarted : .done, for: item, in: index)
    }

    /// Answering `question` with `tasksAs` (Done or Cancelled): the project is set to the asked status, then the tasks it
    /// has open now are set to `tasksAs`. Nothing for a project that's gone.
    public static func answer(_ question: CompletionQuestion, tasksAs: Status, in index: VaultIndex) -> [StatusChange] {
        guard let project = index[question.project.path] else { return [] }
        var changes: [StatusChange] = []
        if project.properties.status != question.status { changes.append(StatusChange(path: project.path, status: question.status)) }
        changes += index.openTasks(in: project).map { StatusChange(path: $0.path, status: tasksAs) }
        return changes
    }
}
