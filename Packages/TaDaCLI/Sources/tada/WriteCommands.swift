import ArgumentParser
import Foundation
import TaDaCore

struct AddCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "add", abstract: "A new task, made as Quick Entry makes one.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "Its title, which is its filename.") var title: String
    @Option(help: "In this project.") var project: String?
    @Option(help: "In this area.") var area: String?
    @Option(help: "Its due date.") var due: String?
    @Option(help: "Its deadline.") var deadline: String?
    @Option(name: .customLong("tag"), help: "A tag. Repeat for more.") var tags: [String] = []
    @Option(name: .customLong("subtask"), help: "A subtask. Repeat for more.") var subtasks: [String] = []

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        var edits = Edits(loaded, write, today: context.today)
        try edits.checkRevision([])
        var draft = QuickEntryDraft()
        draft.title = title
        switch (project, area) {
        case let (project?, nil): draft.parent = .project(try kind(.project, loaded.item(project)).title)
        case let (nil, area?): draft.parent = .area(try kind(.area, loaded.item(area)).title)
        case (nil, nil): break
        case (_?, _?): throw CLIError(.invalidArgument, "A task has a project or an area, not both")
        }
        draft.dueDate = try due.map(context.date)
        draft.deadline = try deadline.map(context.date)
        draft.tags = try tags.map(tag)
        let lines = try subtasks.map { try subtaskLine($0, due: nil) }
        edits.create(draft.text(today: context.today) + lines.map { $0 + "\n" }.joined(), in: draft.folder, title: title)
        return try edits.commit()
    }
}

struct StatusCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "status", abstract: "Sets files' status, with the app's rules.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The files, by path or title, then the status.") var arguments: [String]
    @Option(help: "What completing or cancelling a project does to its open tasks: done, cancelled or keep.") var tasks: TasksAnswer?

    func output(in context: Context) async throws -> Output {
        guard arguments.count >= 2 else { throw CLIError(.invalidArgument, "Name the files, then the status") }
        guard let status = Status(reading: arguments.last!) else {
            throw CLIError(.invalidArgument, "“\(arguments.last!)” isn't a status", hint: Status.allCases.map(\.rawValue).joined(separator: ", "))
        }
        return try await setStatus(status, of: arguments.dropLast(), tasks: tasks, write: write, in: context)
    }
}

struct CompleteCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "complete", abstract: "status Done.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The files, by path or title.") var files: [String]
    @Option(help: "What completing a project does to its open tasks: done, cancelled or keep.") var tasks: TasksAnswer?

    func output(in context: Context) async throws -> Output {
        try await setStatus(.done, of: files, tasks: tasks, write: write, in: context)
    }
}

struct CancelCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "cancel", abstract: "status Cancelled.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The files, by path or title.") var files: [String]
    @Option(help: "What cancelling a project does to its open tasks: done, cancelled or keep.") var tasks: TasksAnswer?

    func output(in context: Context) async throws -> Output {
        try await setStatus(.cancelled, of: files, tasks: tasks, write: write, in: context)
    }
}

struct ReopenCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "reopen", abstract: "status Not Started.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The files, by path or title.") var files: [String]

    func output(in context: Context) async throws -> Output {
        try await setStatus(.notStarted, of: files, tasks: nil, write: write, in: context)
    }
}

enum TasksAnswer: String, ExpressibleByArgument {
    case done, cancelled, keep
}

/// Sets `status` on `files` by `StatusRules`. A project with open tasks needs `tasks`; a file already at `status` isn't written.
private func setStatus(_ status: Status, of files: some Collection<String>, tasks: TasksAnswer?, write: WriteOptions,
                       in context: Context) async throws -> Output {
    let loaded = try await context.load()
    let index = loaded.index
    let items = try files.map(loaded.item)
    var edits = Edits(loaded, write, today: context.today)
    try edits.checkRevision(items)
    var changes: [StatusChange] = []
    var doing: [String] = []
    for item in items {
        try requireTaskOrProject(item)
        guard Status.choices(for: item.properties.kind).contains(status) else {
            throw CLIError(.invalidArgument, "A \(item.properties.kind.rawValue) can't be \(status.rawValue)")
        }
        switch StatusRules.plan(status, for: item, in: index) {
        case let .ask(question):
            guard let tasks else {
                throw CLIError(.needsAnswer, "“\(question.project.title)” has open tasks: " + question.tasks.map(\.title).joined(separator: ", "),
                               hint: "Pass --tasks done, cancelled or keep.")
            }
            let answered: [StatusChange] = switch tasks {
            case .done: StatusRules.answer(question, tasksAs: .done, in: index)
            case .cancelled: StatusRules.answer(question, tasksAs: .cancelled, in: index)
            case .keep: [StatusChange(path: question.project.path, status: question.status)]
            }
            changes += answered
        case let .changes(planned, unlog):
            changes += planned
            edits.unlog += unlog?.paths ?? []
            doing += unlog?.doing ?? []
        }
    }
    for change in changes where index[change.path]?.properties.status != change.status
        || (index[change.path]?.isLogged == true && !change.status.isClosed) {
        try edits.edit(change.path) { Completion.setStatus(change.status, in: $0, today: context.today) }
    }
    for path in doing where index[path]?.properties.status != .doing {
        try edits.edit(path) { Completion.setStatus(.doing, in: $0, today: context.today) }
    }
    return try edits.commit()
}

struct ScheduleCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "schedule", abstract: "Sets files' due date, or empties it with none.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The files, by path or title, then the date or none.") var arguments: [String]

    func output(in context: Context) async throws -> Output {
        try await setDate(.due, arguments, write: write, in: context)
    }
}

struct DeadlineCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "deadline", abstract: "Sets files' deadline, or empties it with none.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The files, by path or title, then the date or none.") var arguments: [String]

    func output(in context: Context) async throws -> Output {
        try await setDate(.deadline, arguments, write: write, in: context)
    }
}

/// Sets `kind`'s date on the files named before the last argument, the date or `none`. Files already on it aren't written.
private func setDate(_ kind: AgendaEntry.Kind, _ arguments: [String], write: WriteOptions, in context: Context) async throws -> Output {
    guard arguments.count >= 2 else { throw CLIError(.invalidArgument, "Name the files, then the date or none") }
    let date = arguments.last!.lowercased() == "none" ? nil : try context.date(arguments.last!)
    let key = kind == .due ? "dueDate" : "deadline"
    let loaded = try await context.load()
    let items = try arguments.dropLast().map(loaded.item)
    var edits = Edits(loaded, write, today: context.today)
    try edits.checkRevision(items)
    try items.forEach(requireTaskOrProject)
    for item in items where (kind == .due ? item.properties.dueDate : item.properties.deadline) != date {
        try edits.edit(item.path) { text in date.map { FrontmatterEditor.set(key, to: .date($0), in: text) } ?? FrontmatterEditor.clear(key, in: text) }
    }
    return try edits.commit()
}

struct AgendaOnCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "agenda-on", abstract: "Puts tasks on the Agenda.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The tasks, by path or title.") var files: [String]

    func output(in context: Context) async throws -> Output {
        try await setAgenda(true, files, write: write, in: context)
    }
}

struct AgendaOffCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "agenda-off", abstract: "Takes tasks off the Agenda.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The tasks, by path or title.") var files: [String]

    func output(in context: Context) async throws -> Output {
        try await setAgenda(false, files, write: write, in: context)
    }
}

/// Sets or removes `agenda: true` on tasks. Other files, and tasks already so, aren't written.
private func setAgenda(_ on: Bool, _ files: [String], write: WriteOptions, in context: Context) async throws -> Output {
    let loaded = try await context.load()
    let items = try files.map(loaded.item)
    var edits = Edits(loaded, write, today: context.today)
    try edits.checkRevision(items)
    for item in items { _ = try kind(.task, item) }
    for item in items where item.properties.onAgenda != on {
        try edits.edit(item.path) { on ? FrontmatterEditor.set("agenda", to: .bool(true), in: $0) : FrontmatterEditor.remove("agenda", in: $0) }
    }
    return try edits.commit()
}

struct MoveCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "move", abstract: "Files tasks and projects under a project or area, or none.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The files, by path or title, then the project or area, or none.") var arguments: [String]

    func output(in context: Context) async throws -> Output {
        guard arguments.count >= 2 else { throw CLIError(.invalidArgument, "Name the files, then the project or area, or none") }
        let loaded = try await context.load()
        let index = loaded.index
        let parent = arguments.last!.lowercased() == "none" ? nil : try loaded.item(arguments.last!)
        let target: Parent? = switch parent?.properties.kind {
        case .project: .project(parent!.title)
        case .area: .area(parent!.title)
        case nil: nil
        case .task, .note: throw CLIError(.invalidArgument, "“\(parent!.title)” isn't a project or an area")
        }
        let items = try arguments.dropLast().map(loaded.item)
        var edits = Edits(loaded, write, today: context.today)
        try edits.checkRevision(items)
        for item in items {
            try requireTaskOrProject(item)
            if item.properties.kind == .project, case .project = target {
                throw CLIError(.invalidArgument, "A project goes in an area, not in “\(parent!.title)”")
            }
        }
        for item in items {
            if let parent {
                guard index.parent(of: item)?.path != parent.path else { continue }
            } else {
                guard item.properties.project != nil || item.properties.area != nil else { continue }
            }
            try edits.edit(item.path) { Parent.set(target, in: $0) }
        }
        return try edits.commit()
    }
}

struct TagCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "tag", abstract: "Adds (+tag) and removes (-tag) tags in files' tags:.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(parsing: .allUnrecognized, help: "The files, by path or title, and +tag or -tag for each change.") var arguments: [String]

    func output(in context: Context) async throws -> Output {
        let options = ["dry-run", "revision", "vault", "today", "format", "json", "limit", "help"]
        if let option = arguments.first(where: { $0.hasPrefix("--") || ($0.hasPrefix("-") && options.contains(String($0.dropFirst()))) }) {
            throw CLIError(.invalidArgument, "Unknown option \(option)", hint: "Write -#\(option.drop { $0 == "-" }) to remove that tag.")
        }
        let changes = try arguments.filter { $0.hasPrefix("+") || $0.hasPrefix("-") }.map { (add: $0.hasPrefix("+"), tag: try tag(String($0.dropFirst()))) }
        let files = arguments.filter { !$0.hasPrefix("+") && !$0.hasPrefix("-") }
        guard !files.isEmpty, !changes.isEmpty else { throw CLIError(.invalidArgument, "Name the files, then +tag or -tag") }
        let loaded = try await context.load()
        let items = try files.map(loaded.item)
        var edits = Edits(loaded, write, today: context.today)
        try edits.checkRevision(items)
        for item in items {
            try edits.edit(item.path) { text in
                changes.reduce(text) { $1.add ? FrontmatterEditor.addTag($1.tag, in: $0) : FrontmatterEditor.removeTag($1.tag, in: $0) }
            }
        }
        return try edits.commit()
    }
}

// MARK: Subtasks

struct SubtaskMarkArguments: ParsableArguments {
    @Argument(help: "The file, by path or title.") var file: String
    @Argument(help: "The subtasks, by number or by text.") var subtasks: [String]
}

struct SubtaskTickCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "tick", abstract: "Ticks subtasks ([x]).")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @OptionGroup var arguments: SubtaskMarkArguments

    func output(in context: Context) async throws -> Output { try await mark("x", arguments, write: write, in: context) }
}

struct SubtaskReopenCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "reopen", abstract: "Reopens subtasks ([ ]).")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @OptionGroup var arguments: SubtaskMarkArguments

    func output(in context: Context) async throws -> Output { try await mark(" ", arguments, write: write, in: context) }
}

struct SubtaskCancelCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "cancel", abstract: "Cancels subtasks ([-]).")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @OptionGroup var arguments: SubtaskMarkArguments

    func output(in context: Context) async throws -> Output { try await mark("-", arguments, write: write, in: context) }
}

struct SubtaskStartCommand: WriteCommand {
    static let configuration = CommandConfiguration(commandName: "start", abstract: "Starts subtasks ([/], open and in progress).")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @OptionGroup var arguments: SubtaskMarkArguments

    func output(in context: Context) async throws -> Output { try await mark("/", arguments, write: write, in: context) }
}

/// Sets `marker` in each named subtask's box. A box already at it isn't written.
private func mark(_ marker: Character, _ arguments: SubtaskMarkArguments, write: WriteOptions, in context: Context) async throws -> Output {
    let loaded = try await context.load()
    let item = try loaded.item(arguments.file)
    var edits = Edits(loaded, write, today: context.today)
    try edits.checkRevision([item])
    let read = Item(parsing: try edits.text(of: item.path), path: item.path) ?? item
    let boxes = subtasks(of: read)
    var named: Set<Int> = []
    for reference in arguments.subtasks {
        let box = try subtask(reference, in: boxes, of: read)
        guard named.insert(box.lineIndex).inserted else { continue }
        guard marker == "x" ? box.state != .done : box.marker != marker else { continue }
        try edits.edit(item.path) { text in
            guard let edited = ChecklistEditor.setMarker(marker, of: box, in: text) else {
                throw CLIError(.conflict, "“\(item.title)” changed while tada was writing it; nothing was written", hint: "Read it again with tada show.")
            }
            return edited
        }
    }
    return try edits.commit()
}

/// The subtask `reference` names: its number, else the one whose title contains it, ignoring case.
private func subtask(_ reference: String, in boxes: [(number: Int, box: Checkbox)], of item: Item) throws -> Checkbox {
    if let number = Int(reference) {
        guard let found = boxes.first(where: { $0.number == number }) else {
            throw CLIError(.notFound, "“\(item.title)” has no subtask \(number)", hint: "It has \(boxes.count).")
        }
        return found.box
    }
    let matches = boxes.filter { $0.box.title.localizedCaseInsensitiveContains(reference) }
    switch matches.count {
    case 0: throw CLIError(.notFound, "No subtask of “\(item.title)” has “\(reference)”")
    case 1: return matches[0].box
    default:
        throw CLIError(.ambiguous, "More than one subtask of “\(item.title)” has “\(reference)”: " + matches.map { line($0.number, $0.box) }.joined(separator: ", "),
                       hint: "Name it by number.")
    }
}

struct SubtaskAddCommand: WriteCommand {
    static let configuration = CommandConfiguration(
        commandName: "add", abstract: "Adds subtasks after the file's last checkbox and the lines indented under it, at its indent, or at the body's end.")
    @OptionGroup var global: GlobalOptions
    @OptionGroup var write: WriteOptions
    @Argument(help: "The file, by path or title.") var file: String
    @Argument(help: "Each subtask's text.") var texts: [String]
    @Option(help: "Their due date.") var due: String?

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        let item = try loaded.item(file)
        var edits = Edits(loaded, write, today: context.today)
        try edits.checkRevision([item])
        let due = try due.map(context.date)
        let lines = try texts.map { try subtaskLine($0, due: due) }
        let read = Item(parsing: try edits.text(of: item.path), path: item.path) ?? item
        try edits.edit(item.path) { ChecklistEditor.insert(lines, after: read.checkboxes.last, in: $0) }
        return try edits.commit()
    }
}

/// `- [ ] text`, with `>YYYY-MM-DD` when there's a due date.
private func subtaskLine(_ text: String, due: LocalDate?) throws -> String {
    guard !text.trimmingCharacters(in: .whitespaces).isEmpty, !text.contains(where: \.isNewline) else {
        throw CLIError(.invalidArgument, "A subtask is one line of text")
    }
    let line = "- [ ] " + text
    return due.flatMap { SubtaskLine.settingDue($0, inLine: line) } ?? line
}

/// A tag as typed, with or without `#`; `INVALID_ARGUMENT` unless the inline parser would read it as one tag.
private func tag(_ text: String) throws -> Tag {
    guard let tag = Tag(text), Tag.isValidName(tag.name) else { throw CLIError(.invalidArgument, "“\(text)” isn't a tag") }
    return tag
}

/// `INVALID_ARGUMENT` unless `item` is a task or a project, the files with a status, dates and a parent.
private func requireTaskOrProject(_ item: Item) throws {
    guard item.properties.kind == .task || item.properties.kind == .project else {
        throw CLIError(.invalidArgument, "“\(item.title)” is a \(item.properties.kind.rawValue); only tasks and projects have this")
    }
}

/// `item`, or `INVALID_ARGUMENT` when it isn't of `kind`.
func kind(_ kind: Item.Kind, _ item: Item) throws -> Item {
    guard item.properties.kind == kind else { throw CLIError(.invalidArgument, "“\(item.title)” isn't a \(kind.rawValue)") }
    return item
}
