import Foundation
import Testing
@testable import TaDaCLI
import TaDaCore

/// The design's data, frozen, in TaDaCore's fixtures.
private let designVault = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../../TaDaCore/Tests/TaDaCoreTests/Fixtures/DesignVault").standardized.path
/// Tagged files: nested, frontmatter-only, body-only, both, untagged, logged and trashed.
private let tagVault = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../../TaDaCore/Tests/TaDaCoreTests/Fixtures/TagVault").standardized.path
private let goldenFolder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Golden")
private let today = "2026-10-02"

/// An environment outside any Ta Da folder, with an empty home.
private func environment(home: String = "/nonexistent", workingDirectory: String = "/", variables: [String: String] = [:]) -> Environment {
    Environment(workingDirectory: workingDirectory, variables: variables, home: home, isTerminal: false)
}

/// Runs `arguments` on DesignVault, or `vault`, with today fixed.
private func run(_ arguments: [String], vault: String = designVault) async -> RunResult {
    await Tada.run(arguments + ["--vault", vault, "--today", today], in: environment())
}

/// The JSON a run printed.
private func object(_ result: RunResult) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])
}

private func data(_ result: RunResult) throws -> [[String: Any]] {
    try #require(try object(result)["data"] as? [[String: Any]])
}

/// Compares `text` with `Golden/<name>`, the vault's path written as `<vault>`. `TADA_UPDATE_GOLDEN=1` rewrites the file.
private func expectGolden(_ text: String, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let text = text.replacingOccurrences(of: designVault, with: "<vault>").replacingOccurrences(of: tagVault, with: "<vault>")
    let url = goldenFolder.appending(path: name)
    if ProcessInfo.processInfo.environment["TADA_UPDATE_GOLDEN"] == "1" {
        try Data(text.utf8).write(to: url)
        return
    }
    #expect(text == (try String(contentsOf: url, encoding: .utf8)), "\(name)", sourceLocation: sourceLocation)
}

@Suite("tada reads") struct ReadGoldenTests {
    @Test(arguments: [
        ("today", ["today"]),
        ("agenda-day", ["agenda", "2026-10-05"]),
        ("agenda-week", ["agenda", "--week", "2026-10-02"]),
        ("upcoming", ["upcoming", "--days", "14"]),
        ("tasks", ["tasks"]),
        ("tasks-project", ["tasks", "--project", "Ta Da MVP", "--status", "done"]),
        ("tasks-loose", ["tasks", "--loose"]),
        ("tasks-logged", ["tasks", "--logged", "--status", "Done"]),
        ("projects", ["projects"]),
        ("projects-all", ["projects", "--all"]),
        ("areas", ["areas"]),
        ("show", ["show", "Update my claude.md files"]),
        ("subtask-list", ["subtask", "list", "Update my claude.md files"]),
        ("doctor", ["doctor", "--limit", "5"]),
    ])
    func matchesItsGolden(name: String, arguments: [String]) async throws {
        let json = await run(arguments)
        #expect(json.code == 0, "\(json.stdout)")
        try expectGolden(json.stdout, "\(name).json")
        let text = await run(arguments + ["--format", "text"])
        #expect(text.code == 0)
        try expectGolden(text.stdout, "\(name).txt")
    }

    @Test(arguments: [
        ("tags", ["tags"]),
        ("tasks-tag", ["tasks", "--tag", "home"]),
    ])
    func matchesItsGoldenOnTheTagVault(name: String, arguments: [String]) async throws {
        let json = await run(arguments, vault: tagVault)
        #expect(json.code == 0, "\(json.stdout)")
        try expectGolden(json.stdout, "\(name).json")
        try expectGolden(await run(arguments + ["--format", "text"], vault: tagVault).stdout, "\(name).txt")
    }
}

@Suite("tada reads agree with TaDaCore") struct ReadAgreementTests {
    @Test func todayAndProjectsMatchTheDesignCounts() async throws {
        #expect(try data(await run(["today"])).count == 7)
        let mvp = try #require(try data(await run(["projects"])).first { $0["title"] as? String == "Ta Da MVP" })
        #expect(mvp["progress"] as? [String: Int] == ["done": 2, "total": 8])
        let upcoming = try data(await run(["upcoming"]))
        #expect((upcoming.first?["file"] as? [String: Any])?["title"] as? String == "Update 2DS before the next session")
        #expect(try data(await run(["tasks", "--loose"])).compactMap { $0["title"] as? String } == [
            "Message Max about a coat and a jacket", "Resolve the cabin payback", "Shift my physio appointment",
            "Submit timesheet", "Update my claude.md files", "Update 2DS before the next session",
        ])
    }

    @Test func agendaOnTodayIsToday() async throws {
        let today = try data(await run(["today"])).compactMap { $0["path"] as? String }
        #expect(try data(await run(["agenda"])).compactMap { $0["path"] as? String } == today)
    }

    @Test func subtaskNumbersMatchTheSubtaskCountsAndLeaveOutIcons() async throws {
        let index = await Vault(root: URL(filePath: designVault)).loadIndex()
        for item in index.items.values where !item.checkboxes.isEmpty {
            let listed = try #require(try object(await run(["subtask", "list", item.path]))["data"] as? [String: Any])
            let subtasks = try #require(listed["subtasks"] as? [[String: Any]])
            #expect(subtasks.compactMap { $0["number"] as? Int } == subtasks.indices.map { $0 + 1 })
            #expect(subtasks.allSatisfy { $0["state"] as? String != "icon" })
            #expect(subtasks.count { $0["state"] as? String != "cancelled" } == item.subtasks.total, "\(item.path)")
        }
    }

    @Test func showsRevisionIsTheFilesSHA256() async throws {
        let shown = try #require(try object(await run(["show", "Update my claude.md files"]))["data"] as? [String: Any])
        let revision = try #require(shown["revision"] as? String)
        #expect(revision.hasPrefix("sha256:") && revision.count == 7 + 64)
    }

    @Test func limitCutsAListAndSaysSo() async throws {
        let result = try object(await run(["today", "--limit", "2"]))
        #expect((result["data"] as? [Any])?.count == 2)
        #expect((result["meta"] as? [String: Any])?["truncated"] as? Bool == true)
    }
}

@Suite("tada errors and folders") struct ReadErrorTests {
    @Test func aMissingFileIsNotFound() async throws {
        let result = await run(["show", "No such file"])
        #expect(result.code == 3)
        #expect((try object(result)["error"] as? [String: Any])?["code"] as? String == "NOT_FOUND")
    }

    @Test func aTitleTwoFilesHaveIsAmbiguous() async throws {
        try await withVault(["Ta Da/tasks/Same.md": "---\ntype: task\n---\n", "Notes/Same.md": "note\n"]) { folder in
            let result = await Tada.run(["show", "Same", "--vault", folder], in: environment())
            #expect(result.code == 2)
            let error = try #require(try object(result)["error"] as? [String: Any])
            #expect(error["code"] as? String == "AMBIGUOUS")
            #expect((error["message"] as? String)?.contains("Ta Da/tasks/Same.md") == true)
        }
    }

    @Test func badArgumentsAreInvalid() async throws {
        #expect(await run(["agenda", "not a date at all"]).code == 2)
        #expect(await run(["tasks", "--status", "Someday"]).code == 2)
        #expect(await run(["tasks", "--project", "Submit timesheet"]).code == 2)
        let unknown = await Tada.run(["frobnicate"], in: environment())
        #expect(unknown.code == 2)
        #expect((try object(unknown)["error"] as? [String: Any])?["code"] as? String == "INVALID_ARGUMENT")
    }

    @Test func textErrorsGoToStandardError() async {
        let result = await run(["show", "No such file", "--format", "text"])
        #expect(result.stdout.isEmpty)
        #expect(result.stderr == "error: No file is called “No such file”\n")
    }

    @Test func noFolderIsNoVault() async {
        #expect(await Tada.run(["today"], in: environment()).code == 5)
        #expect(await Tada.run(["today", "--vault", "Nowhere"], in: environment()).code == 5)
    }

    @Test func theFolderIsFoundInOrder() async throws {
        try await withVault(["Ta Da/tasks/A.md": "---\ntype: task\n---\n"]) { other in
            let home = FileManager.default.temporaryDirectory.appending(path: "tada-home-\(UUID().uuidString)").path
            defer { try? FileManager.default.removeItem(atPath: home) }
            try FileManager.default.createDirectory(atPath: home + "/.config/ta-da", withIntermediateDirectories: true)
            try "# folders\n\(designVault)\tDesign\n\(other)\n".write(toFile: home + "/.config/ta-da/vaults", atomically: true, encoding: .utf8)
            func found(_ arguments: [String], in directory: String = "/", variables: [String: String] = [:]) async throws -> [String: String] {
                let result = await Tada.run(["vault"] + arguments, in: environment(home: home, workingDirectory: directory, variables: variables))
                return try #require(try object(result)["data"] as? [String: String])
            }
            #expect(try await found([]) == ["path": designVault, "source": "list"])
            #expect(try await found(["--vault", "design"]) == ["path": designVault, "source": "flag"])
            #expect(try await found(["--vault", URL(filePath: other).lastPathComponent]) == ["path": other, "source": "flag"])
            #expect(try await found(["--vault", other]) == ["path": other, "source": "flag"])
            #expect(try await found([], variables: ["TADA_VAULT": other]) == ["path": other, "source": "env"])
            #expect(try await found([], in: other + "/Ta Da/tasks") == ["path": other, "source": "directory"])
            let vaults = try #require(try object(await Tada.run(["vaults"], in: environment(home: home)))["data"] as? [[String: Any]])
            #expect(vaults.compactMap { $0["name"] as? String } == ["Design", URL(filePath: other).lastPathComponent])
            #expect(vaults.compactMap { $0["default"] as? Bool } == [true, false])
        }
    }

    @Test func helpAndTheCommandListAreSuccesses() async {
        let help = await Tada.run(["--help"], in: environment())
        #expect(help.code == 0)
        #expect(help.stdout.contains("SUBCOMMANDS"))
        let dump = await Tada.run(["--experimental-dump-help"], in: environment())
        #expect(dump.code == 0)
        #expect(dump.stdout.contains("\"subcommands\""))
        for arguments in [["add", "--help"], ["help", "add"]] {
            let result = await Tada.run(arguments, in: environment())
            #expect(result.code == 0)
            #expect(result.stdout.contains("USAGE: tada add"))
        }
        let tick = await Tada.run(["subtask", "tick", "-h"], in: environment())
        #expect(tick.stdout.contains("USAGE: tada subtask tick"))
        let group = await Tada.run(["subtask"], in: environment())
        #expect(group.stdout.contains("USAGE: tada subtask"))
    }
}

/// A temporary folder holding `files` (path to text), removed after `body`.
private func withVault(_ files: [String: String], _ body: (String) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "tada-\(UUID().uuidString)").standardized
    defer { try? FileManager.default.removeItem(at: folder) }
    for (path, text) in files {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    try await body(folder.path)
}
