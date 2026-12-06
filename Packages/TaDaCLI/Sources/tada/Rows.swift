import Foundation
import TaDaCore

/// How files, entries and subtasks read in JSON and in text.
extension Loaded {
    /// A file's fields.
    func json(_ item: Item, today: LocalDate) -> [String: Any] {
        let p = item.properties
        let hasStatus = p.kind == .task || p.kind == .project
        return [
            "path": item.path,
            "title": item.title,
            "kind": p.kind.rawValue,
            "status": hasStatus ? p.status.rawValue : NSNull(),
            "dueDate": orNull(p.dueDate?.description),
            "deadline": orNull(p.deadline?.description),
            "agenda": p.onAgenda,
            "repeat": orNull(p.repeatRule?.text),
            "project": orNull(p.project?.title),
            "area": orNull(p.area?.title),
            "tags": item.tags.map(\.tag.name),
            "overdue": index.isOverdue(item, today: today),
            "completedDate": orNull(p.completedDate?.description),
            "logged": item.isLogged,
            "subtasks": ["done": item.subtasks.done, "total": item.subtasks.total],
        ]
    }

    /// A file on one line: title, status, dates, Agenda, parent, overdue and subtasks.
    func line(_ item: Item, today: LocalDate) -> String {
        let p = item.properties
        var parts = [item.title]
        if p.kind == .task || p.kind == .project { parts.append(p.status.rawValue) }
        if let due = p.dueDate { parts.append("due \(due)") }
        if let deadline = p.deadline { parts.append("deadline \(deadline)") }
        if p.onAgenda { parts.append("on the Agenda") }
        if let parent = p.project ?? p.area { parts.append("in \(parent.title)") }
        if index.isOverdue(item, today: today) { parts.append("overdue") }
        if item.subtasks.total > 0 { parts.append("\(item.subtasks.done)/\(item.subtasks.total) subtasks") }
        if item.isLogged { parts.append("logged") }
        return parts.joined(separator: " · ")
    }

    /// A list of files: the rows (after `--limit`) as JSON and as lines.
    func files(_ items: [Item], in context: Context) -> Output {
        let (rows, truncated) = context.limited(items)
        return Output(data: rows.map { json($0, today: context.today) },
                      text: rows.map { line($0, today: context.today) }.joined(separator: "\n"), vault: path, truncated: truncated)
    }

    /// A list of Agenda entries: each a date, `due` or `deadline`, and its file.
    func entries(_ entries: [AgendaEntry], in context: Context) -> Output {
        let (rows, truncated) = context.limited(entries)
        return Output(data: rows.map { ["date": $0.date.description, "kind": $0.kind.word, "file": json($0.item, today: context.today)] },
                      text: rows.map { "\($0.date) \($0.kind.word): " + line($0.item, today: context.today) }.joined(separator: "\n"),
                      vault: path, truncated: truncated)
    }
}

extension AgendaEntry.Kind {
    var word: String { self == .due ? "due" : "deadline" }
}

/// A file's subtasks: its checkboxes that aren't icons, numbered from 1.
func subtasks(of item: Item) -> [(number: Int, box: Checkbox)] {
    item.checkboxes.filter { $0.state != .icon }.enumerated().map { ($0.offset + 1, $0.element) }
}

func json(_ number: Int, _ box: Checkbox) -> [String: Any] {
    [
        "number": number,
        "marker": String(box.marker),
        "state": box.state.word,
        "title": box.title,
        "due": orNull(box.due?.description),
        "parent": orNull(box.parent),
        "nested": box.isNested,
        "quoted": box.isQuoted,
        "line": box.lineIndex + 1,
    ]
}

func line(_ number: Int, _ box: Checkbox) -> String {
    "\(number). [\(box.marker)] \(box.title)" + (box.due.map { " >\($0)" } ?? "") + (box.parent.map { " @\($0)" } ?? "")
}

extension Checkbox.State {
    var word: String {
        switch self {
        case .open: "open"
        case .done: "done"
        case .cancelled: "cancelled"
        case .icon: "icon"
        }
    }
}

extension Warning {
    /// The words the app shows for it.
    var text: String {
        switch self {
        case let .invalidYAML(problem, line):
            "The frontmatter isn’t valid YAML\(line.map { " (line \($0))" } ?? ""): \(problem). Only `type` was read."
        case .missingStatus: "No `status`, so it reads as Not Started."
        case let .unknownStatus(value): "Unknown status “\(value)”, so it reads as Not Started."
        case let .invalidDate(key, value): "`\(key)` isn’t a YYYY-MM-DD date: “\(value)”."
        case let .invalidRepeat(value): "`repeat` isn’t a rule like “every week on Mon”: “\(value)”, so the task doesn’t repeat."
        case let .invalidProject(value): "`project` isn’t a link like \"[[Project]]\": “\(value)”."
        case let .unexpectedValue(key): "`\(key)` has a list or mapping where Ta Da expects text, or the other way round."
        case let .unresolvedProject(title): "No project is called “\(title)”, so this is a loose task."
        case let .unresolvedArea(title): "No area is called “\(title)”, so this file has no parent."
        case let .areaIgnored(title):
            "The `area` “\(title)” is ignored: a task names its project or its area, and this one has a `project`."
        }
    }
}

extension Context {
    /// A typed date, read as the date menus read one ("fri", "next week", "2026-12-24").
    func date(_ text: String) throws -> LocalDate {
        if let date = LocalDate(text) { return date }
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        let format = formatter.dateFormat ?? ""
        let order: DayOrder = if let day = format.firstIndex(of: "d"), let month = format.firstIndex(of: "M"), month < day {
            .monthDay
        } else {
            .dayMonth
        }
        guard let date = DatePhrase.parse(text, today: today, order: order, firstWeekday: Calendar.current.firstWeekday) else {
            throw CLIError(.invalidArgument, "“\(text)” isn't a date")
        }
        return date
    }
}
