import ArgumentParser
import Foundation
import TaDaCore

struct VaultCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "vault", abstract: "The folder tada reads, and how it was found.")
    @OptionGroup var global: GlobalOptions

    func output(in context: Context) async throws -> Output {
        let (url, source) = try context.folder()
        return Output(data: ["path": url.path, "source": source], text: "\(url.path) (\(source))", vault: url.path)
    }
}

struct VaultsCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "vaults", abstract: "The folders in ~/.config/ta-da/vaults; the first is the default.")
    @OptionGroup var global: GlobalOptions

    func output(in context: Context) async throws -> Output {
        let rows = context.folderList.entries.enumerated().map { offset, entry in
            (entry, FolderList.isTaDaFolder(entry.path), offset == 0)
        }
        return Output(
            data: rows.map { ["name": $0.0.name, "path": $0.0.path, "exists": $0.1, "default": $0.2] },
            text: rows.map { "\($0.0.name)\t\($0.0.path)" + ($0.2 ? " (default)" : "") + ($0.1 ? "" : " (missing)") }.joined(separator: "\n"))
    }
}

struct TodayCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "today", abstract: "The Agenda's Today.")
    @OptionGroup var global: GlobalOptions

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        return loaded.files(loaded.index.today(context.today), in: context)
    }
}

struct AgendaCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "agenda", abstract: "A day or a week of the Agenda.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "The day, as the date menus read one. Default: today.") var date: String?
    @Option(help: "A day in the week to show.") var week: String?

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        if let week { return loaded.entries(loaded.index.agendaWeek(try context.date(week).isoWeek), in: context) }
        let day = try date.map(context.date) ?? context.today
        return loaded.files(loaded.index.agendaDay(day, today: context.today), in: context)
    }
}

struct UpcomingCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "upcoming", abstract: "Open tasks' dates after today.")
    @OptionGroup var global: GlobalOptions
    @Option(help: "Only the next this many days.") var days: Int?

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        let last = days.map { context.today.adding(days: $0) }
        return loaded.entries(loaded.index.upcoming(after: context.today).filter { last == nil || $0.date <= last! }, in: context)
    }
}

struct TasksCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "tasks", abstract: "Tasks: open ones unless --status says otherwise.")
    @OptionGroup var global: GlobalOptions
    @Option(help: "In this project.") var project: String?
    @Option(help: "In this area, or its projects.") var area: String?
    @Option(help: "Carrying this tag or a child of it.") var tag: String?
    @Option(help: "With this status.") var status: String?
    @Flag(help: "Only Loose tasks.") var loose = false
    @Flag(help: "Include logged tasks.") var logged = false

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        let index = loaded.index
        var tasks: [Item]
        if let project {
            tasks = index.tasks(in: try kind(.project, loaded.item(project)), includingLogged: logged)
        } else if let area {
            let area = try kind(.area, loaded.item(area))
            tasks = index.tasks(in: area, includingLogged: logged)
                + index.projects(in: area, includingLogged: logged).flatMap { index.tasks(in: $0, includingLogged: logged) }
        } else if loose {
            tasks = index.loose()
        } else {
            tasks = index.tasks + (logged ? index.items.values.filter { $0.isLogged && $0.properties.kind == .task } : [])
        }
        if let tag {
            guard let tag = Tag(tag) else { throw CLIError(.invalidArgument, "“\(tag)” isn't a tag") }
            let tagged = Set(index.items(tagged: tag).map(\.path))
            tasks = tasks.filter { tagged.contains($0.path) }
        }
        if let status {
            guard let wanted = Status(reading: status) else {
                throw CLIError(.invalidArgument, "“\(status)” isn't a status", hint: Status.allCases.map(\.rawValue).joined(separator: ", "))
            }
            tasks = tasks.filter { $0.properties.status == wanted }
        } else {
            tasks = tasks.filter { !$0.properties.status.isClosed }
        }
        return loaded.files(tasks.sorted(by: VaultIndex.byDate), in: context)
    }
}

struct ProjectsCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "projects", abstract: "Projects that aren't completed, with their progress.")
    @OptionGroup var global: GlobalOptions
    @Option(help: "In this area.") var area: String?
    @Flag(help: "Include completed projects.") var all = false

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        let index = loaded.index
        let projects = try area.map { index.projects(in: try kind(.area, loaded.item($0))) } ?? index.projects
        let (rows, truncated) = context.limited(projects.filter { all || !$0.properties.status.isClosed }.sorted(by: VaultIndex.byTitle))
        let progress = rows.map { (project: $0, progress: index.progress(of: $0)) }
        return Output(
            data: progress.map { loaded.json($0.project, today: context.today).merging(["progress": ["done": $0.progress.done, "total": $0.progress.total]]) { $1 } },
            text: progress.map { loaded.line($0.project, today: context.today) + " · \($0.progress.done)/\($0.progress.total) done" }.joined(separator: "\n"),
            vault: loaded.path, truncated: truncated)
    }
}

struct AreasCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "areas", abstract: "Areas.")
    @OptionGroup var global: GlobalOptions

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        return loaded.files(loaded.index.areas.sorted(by: VaultIndex.byTitle), in: context)
    }
}

struct TagsCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "tags", abstract: "Tags, nested, with how many files carry each.")
    @OptionGroup var global: GlobalOptions

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        func flat(_ nodes: [TagNode], depth: Int) -> [(node: TagNode, depth: Int)] {
            nodes.flatMap { [($0, depth)] + flat($0.children, depth: depth + 1) }
        }
        let (rows, truncated) = context.limited(flat(loaded.index.tagTree(), depth: 0))
        return Output(data: rows.map { ["tag": $0.node.tag.name, "count": $0.node.count, "depth": $0.depth] },
                      text: rows.map { String(repeating: "  ", count: $0.depth) + "#\($0.node.tag.leaf) (\($0.node.count))" }.joined(separator: "\n"),
                      vault: loaded.path, truncated: truncated)
    }
}

struct ShowCommand: TadaCommand {
    static let configuration = CommandConfiguration(
        commandName: "show",
        abstract: "A file: its properties, revision, subtasks, headings, links, backlinks, warnings and body.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "The file, by path or title.") var file: String
    @Option(help: "The most bytes of body to show.") var maxBytes = 20_000
    @Flag(help: "Leave out the body.") var noBody = false

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        let item = try loaded.item(file)
        let (text, revision) = try loaded.read(item)
        let split = FrontmatterSplitter.split(text)
        let index = loaded.index
        let boxes = subtasks(of: item)
        let headings = item.headings.map { (level: $0.level, text: $0.text, line: split.bodyFirstLineIndex + $0.line + 1) }
        let links = index.links(from: item)
        let backlinks = index.backlinks(to: item)
        let warnings = index.warnings(for: item)
        let bodyBytes = Array(split.body.utf8)
        var cut = min(max(0, maxBytes), bodyBytes.count)
        while cut > 0, cut < bodyBytes.count, bodyBytes[cut] & 0xC0 == 0x80 { cut -= 1 }
        let body = String(decoding: bodyBytes.prefix(cut), as: UTF8.self)
        var data = loaded.json(item, today: context.today)
        data["revision"] = revision
        data["subtaskList"] = boxes.map { json($0.number, $0.box) }
        data["headings"] = headings.map { ["level": $0.level, "text": $0.text, "line": $0.line] }
        data["links"] = links.map { ["title": $0.title, "path": orNull($0.item?.path)] }
        data["backlinks"] = backlinks.map(\.path)
        data["warnings"] = warnings.map(\.text)
        if !noBody {
            data["body"] = body
            data["bodyTruncated"] = bodyBytes.count > maxBytes
        }
        var lines = [loaded.line(item, today: context.today), "path: \(item.path)", "revision: \(revision)"]
        if !boxes.isEmpty { lines += ["", "Subtasks:"] + boxes.map { "  " + line($0.number, $0.box) } }
        if !headings.isEmpty { lines += ["", "Headings:"] + headings.map { "  \($0.line): " + String(repeating: "#", count: $0.level) + " \($0.text)" } }
        if !links.isEmpty { lines += ["", "Links:"] + links.map { "  \($0.title)" + ($0.item == nil ? " (unresolved)" : "") } }
        if !backlinks.isEmpty { lines += ["", "Backlinks:"] + backlinks.map { "  \($0.title)" } }
        if !warnings.isEmpty { lines += ["", "Warnings:"] + warnings.map { "  \($0.text)" } }
        if !noBody, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { lines += ["", "---", body + (bodyBytes.count > maxBytes ? "\n[body cut at \(maxBytes) bytes]" : "")] }
        return Output(data: data, text: lines.joined(separator: "\n"), vault: loaded.path)
    }
}

struct SubtaskCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "subtask", abstract: "A file's subtasks.",
                                                    subcommands: [SubtaskListCommand.self, SubtaskTickCommand.self, SubtaskReopenCommand.self,
                                                                  SubtaskCancelCommand.self, SubtaskStartCommand.self, SubtaskAddCommand.self])
}

struct SubtaskListCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "list", abstract: "A file's subtasks, numbered, and its revision.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "The file, by path or title.") var file: String

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        let item = try loaded.item(file)
        let revision = try loaded.read(item).revision
        let boxes = subtasks(of: item)
        return Output(data: ["path": item.path, "revision": revision, "subtasks": boxes.map { json($0.number, $0.box) }],
                      text: boxes.map { line($0.number, $0.box) }.joined(separator: "\n"), vault: loaded.path)
    }
}

struct DoctorCommand: TadaCommand {
    static let configuration = CommandConfiguration(commandName: "doctor", abstract: "Files with warnings: unreadable values and unresolved parents.")
    @OptionGroup var global: GlobalOptions

    func output(in context: Context) async throws -> Output {
        let loaded = try await context.load()
        let found = loaded.index.items.values.sorted { $0.path < $1.path }
            .map { (item: $0, warnings: loaded.index.warnings(for: $0)) }.filter { !$0.warnings.isEmpty }
        let (rows, truncated) = context.limited(found)
        return Output(data: rows.map { ["path": $0.item.path, "warnings": $0.warnings.map(\.text)] },
                      text: rows.map { ([$0.item.path] + $0.warnings.map { "  \($0.text)" }).joined(separator: "\n") }.joined(separator: "\n"),
                      vault: loaded.path, truncated: truncated)
    }
}
