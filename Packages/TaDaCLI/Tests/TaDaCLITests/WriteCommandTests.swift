import Foundation
import Testing
@testable import TaDaCLI
import TaDaCore

private let fixtures = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../../TaDaCore/Tests/TaDaCoreTests/Fixtures").standardized
private let today = LocalDate("2026-10-02")!

/// A temporary copy of a fixture folder, removed after `body`.
private func withCopy(of fixture: String, _ body: (String) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "tada-write-\(UUID().uuidString)").standardized
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.copyItem(at: fixtures.appending(path: fixture), to: folder)
    try await body(folder.path)
}

/// A temporary folder holding `files` (path to text), removed after `body`.
private func withVault(_ files: [String: String], _ body: (String) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "tada-write-\(UUID().uuidString)").standardized
    defer { try? FileManager.default.removeItem(at: folder) }
    for (path, text) in files {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    try await body(folder.path)
}

private func run(_ arguments: [String], in folder: String) async -> RunResult {
    await Tada.run(arguments + ["--vault", folder, "--today", today.description, "--json"],
                   in: Environment(workingDirectory: "/", variables: [:], home: "/nonexistent", isTerminal: false))
}

private func object(_ result: RunResult) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])
}

private func data(_ result: RunResult) throws -> [String: Any] {
    try #require(try object(result)["data"] as? [String: Any], "\(result.stdout)")
}

private func failure(_ result: RunResult) throws -> [String: Any] {
    try #require(try object(result)["error"] as? [String: Any], "\(result.stdout)")
}

private func written(_ result: RunResult) throws -> [String] {
    try #require(try data(result)["written"] as? [[String: Any]]).compactMap { $0["path"] as? String }
}

/// The paths a run of `arguments` wrote.
private func writes(_ arguments: [String], in folder: String) async throws -> [String] {
    try written(await run(arguments, in: folder))
}

private func read(_ path: String, in folder: String) throws -> String {
    try String(contentsOf: URL(filePath: folder).appending(path: path), encoding: .utf8)
}

/// Every markdown file's text, by path.
private func snapshot(_ folder: String) -> [String: String] {
    let vault = Vault(root: URL(filePath: folder))
    return Dictionary(uniqueKeysWithValues: vault.markdownPaths().map { ($0, (try? vault.read($0)) ?? "") })
}

private func revision(_ path: String, in folder: String) async throws -> String {
    try #require(try data(await run(["show", path, "--no-body"], in: folder))["revision"] as? String)
}

private let timesheet = "Ta Da/tasks/Submit timesheet.md"
private let physio = "Ta Da/tasks/Shift my physio appointment.md"
private let claude = "Ta Da/tasks/Update my claude.md files.md"

@Suite("tada writes properties") struct PropertyWriteTests {
    @Test func eachWriteIsTheAppsSplice() async throws {
        let cases: [(arguments: [String], path: String, splice: (String) -> String)] = [
            (["schedule", timesheet, "2026-10-09"], timesheet, { FrontmatterEditor.set("dueDate", to: .date(LocalDate("2026-10-09")!), in: $0) }),
            (["schedule", timesheet, "none"], timesheet, { FrontmatterEditor.clear("dueDate", in: $0) }),
            (["deadline", physio, "2026-10-20"], physio, { FrontmatterEditor.set("deadline", to: .date(LocalDate("2026-10-20")!), in: $0) }),
            (["agenda-on", timesheet], timesheet, { FrontmatterEditor.set("agenda", to: .bool(true), in: $0) }),
            (["move", timesheet, "Ta Da MVP"], timesheet, { Parent.set(.project("Ta Da MVP"), in: $0) }),
            (["tag", timesheet, "+work", "+#admin/pay"], timesheet, {
                FrontmatterEditor.addTag(Tag("admin/pay")!, in: FrontmatterEditor.addTag(Tag("work")!, in: $0))
            }),
        ]
        for c in cases {
            try await withCopy(of: "DesignVault") { folder throws in
                let before = try read(c.path, in: folder)
                let result = await run(c.arguments, in: folder)
                #expect(result.code == 0, "\(c.arguments) \(result.stdout)")
                #expect(try written(result) == [c.path], "\(c.arguments)")
                #expect(try read(c.path, in: folder) == c.splice(before), "\(c.arguments)")
            }
        }
    }

    @Test func agendaOffMoveNoneAndTagRemovalSplice() async throws {
        try await withVault(["Ta Da/tasks/T.md": "---\ntype: task\nstatus: Doing\nagenda: true\narea: \"[[A]]\"\ntags: [home, work]\n---\n",
                             "Ta Da/areas/A.md": "---\ntype: area\n---\n", "Ta Da/areas/B.md": "---\ntype: area\n---\n"]) { folder throws in
            let before = try read("Ta Da/tasks/T.md", in: folder)
            #expect(await run(["move", "T", "B"], in: folder).code == 0)
            #expect(try read("Ta Da/tasks/T.md", in: folder) == Parent.set(.area("B"), in: before))
            for arguments in [["agenda-off", "T"], ["move", "T", "none"], ["tag", "T", "-home"]] {
                #expect(await run(arguments, in: folder).code == 0)
            }
            let expected = FrontmatterEditor.removeTag(Tag("home")!, in: Parent.set(nil, in: FrontmatterEditor.remove("agenda", in: before)))
            #expect(try read("Ta Da/tasks/T.md", in: folder) == expected)
        }
    }

    @Test func filesAlreadySoAreNotWritten() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            #expect(try await writes(["move", claude, "none"], in: folder) == [claude])
            let before = snapshot(folder)
            let due = try #require(try data(await run(["show", timesheet], in: folder))["dueDate"] as? String)
            #expect(try await writes(["schedule", timesheet, due], in: folder).isEmpty)
            #expect(try await writes(["move", claude, "none"], in: folder).isEmpty)
            #expect(try await writes(["agenda-off", timesheet], in: folder).isEmpty)
            #expect(snapshot(folder) == before)
        }
    }

    @Test func addMakesTheQuickEntryFile() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let result = await run(["add", "Try tada", "--project", "Ta Da MVP", "--due", "2026-10-05", "--tag", "work",
                                    "--subtask", "One", "--subtask", "Two"], in: folder)
            #expect(try written(result) == ["Ta Da/tasks/Try tada.md"])
            var draft = QuickEntryDraft()
            draft.title = "Try tada"
            draft.parent = .project("Ta Da MVP")
            draft.dueDate = LocalDate("2026-10-05")
            draft.tags = [Tag("work")!]
            #expect(try read("Ta Da/tasks/Try tada.md", in: folder) == draft.text(today: today) + "- [ ] One\n- [ ] Two\n")
            #expect(try await writes(["add", "Try tada"], in: folder) == ["Ta Da/tasks/Try tada 2.md"])
        }
    }

    @Test func lineEndingsAndOtherBytesAreKept() async throws {
        let text = "---\r\ntype: task\r\nstatus: Doing\r\ndueDate: 2026-10-01\r\n---\r\nBody ✓\r\n- [ ] One\r\n"
        try await withVault(["Ta Da/tasks/T.md": text]) { folder throws in
            #expect(await run(["schedule", "T", "2026-10-09"], in: folder).code == 0)
            #expect(await run(["subtask", "tick", "T", "1"], in: folder).code == 0)
            #expect(await run(["subtask", "add", "T", "Two"], in: folder).code == 0)
            #expect(try read("Ta Da/tasks/T.md", in: folder)
                == "---\r\ntype: task\r\nstatus: Doing\r\ndueDate: 2026-10-09\r\n---\r\nBody ✓\r\n- [x] One\r\n- [ ] Two\r\n")
        }
    }

    @Test func aStaleRevisionIsAConflictAndWritesNothing() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let current = try await revision(timesheet, in: folder)
            let before = snapshot(folder)
            let result = await run(["schedule", timesheet, "2026-10-09", "--revision", "sha256:stale"], in: folder)
            #expect(result.code == 4)
            #expect(try failure(result)["code"] as? String == "CONFLICT")
            #expect(try failure(result)["currentRevision"] as? String == current)
            #expect(snapshot(folder) == before)
            let ok = await run(["schedule", timesheet, "2026-10-09", "--revision", current], in: folder)
            #expect(try #require(try data(ok)["written"] as? [[String: Any]]).first?["revision"] as? String
                == (try await revision(timesheet, in: folder)))
            #expect(await run(["schedule", timesheet, physio, "none", "--revision", current], in: folder).code == 2)
        }
    }

    @Test func aFileChangedDuringTheWriteIsAConflictAndNothingIsWritten() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let context = try Context(options: GlobalOptions.parse(["--vault", folder]), environment: .current)
            var edits = Edits(try await context.load(), try WriteOptions.parse([]), today: today)
            try edits.edit(timesheet) { FrontmatterEditor.clear("dueDate", in: $0) }
            try edits.edit(physio) { FrontmatterEditor.clear("dueDate", in: $0) }
            try (try read(physio, in: folder) + "changed\n").write(toFile: folder + "/" + physio, atomically: true, encoding: .utf8)
            let before = snapshot(folder)
            #expect { try edits.commit() } throws: { ($0 as? CLIError)?.code == .conflict }
            #expect(snapshot(folder) == before)
        }
    }

    @Test func aDryRunPrintsTheWritesDiffAndWritesNothing() async throws {
        for arguments in [["schedule", timesheet, "2026-10-09"], ["complete", "Ta Da MVP", "--tasks", "done"],
                          ["subtask", "add", claude, "Last step"], ["add", "New one"]] {
            try await withCopy(of: "DesignVault") { folder throws in
                let before = snapshot(folder)
                let dry = try #require(try data(await run(arguments + ["--dry-run"], in: folder))["written"] as? [[String: Any]])
                #expect(snapshot(folder) == before)
                let wrote = try await writes(arguments, in: folder)
                let after = snapshot(folder)
                #expect(dry.compactMap { $0["path"] as? String } == wrote, "\(arguments)")
                for (row, path) in zip(dry, wrote) {
                    let expected = unifiedDiff(before[path] ?? "", after[path]!, path: path, isNew: before[path] == nil)
                    #expect(row["diff"] as? String == expected, "\(arguments)")
                }
            }
        }
    }
}

@Suite("tada writes statuses") struct StatusWriteTests {
    /// Every task and project, set to each status, writes what `StatusRules` plans, through `Completion.setStatus`.
    @Test(arguments: ["DesignVault", "Conformance/LoggingVault"])
    func theCommandAppliesStatusRules(fixture: String) async throws {
        let paths = await Vault(root: fixtures.appending(path: fixture)).loadIndex().items.values
            .filter { $0.properties.kind == .task || $0.properties.kind == .project }.map(\.path).sorted()
        for path in paths {
            for status in [Status.done, .cancelled, .notStarted, .doing] {
                try await withCopy(of: fixture) { folder throws in
                    let index = await Vault(root: URL(filePath: folder)).loadIndex()
                    let item = try #require(index[path])
                    var changes: [StatusChange] = [], doing: [String] = []
                    switch StatusRules.plan(status, for: item, in: index) {
                    case let .ask(question): changes = StatusRules.answer(question, tasksAs: .done, in: index)
                    case let .changes(planned, unlog): changes = planned; doing = unlog?.doing ?? []
                    }
                    changes = changes.filter {
                        index[$0.path]?.properties.status != $0.status || (index[$0.path]?.isLogged == true && !$0.status.isClosed)
                    }
                    doing = doing.filter { index[$0]?.properties.status != .doing }
                    let before = snapshot(folder)
                    let result = await run(["status", path, status.rawValue, "--tasks", "done"], in: folder)
                    #expect(result.code == 0, "\(path) \(status) \(result.stdout)")
                    let moved = try #require(try data(result)["moved"] as? [String: String])
                    let after = snapshot(folder)
                    for change in changes {
                        #expect(after[moved[change.path] ?? change.path] == Completion.setStatus(change.status, in: before[change.path]!, today: today),
                                "\(path) \(status) \(change.path)")
                    }
                    for doingPath in doing {
                        #expect(after[moved[doingPath] ?? doingPath] == Completion.setStatus(.doing, in: before[doingPath]!, today: today))
                    }
                    if moved.isEmpty {
                        let touched = Set(changes.map(\.path) + doing)
                        #expect(after.filter { !touched.contains($0.key) } == before.filter { !touched.contains($0.key) }, "\(path) \(status)")
                    }
                }
            }
        }
    }

    @Test func aProjectWithOpenTasksNeedsAnAnswer() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let before = snapshot(folder)
            let result = await run(["complete", "Ta Da MVP"], in: folder)
            #expect(result.code == 4)
            #expect(try failure(result)["code"] as? String == "NEEDS_ANSWER")
            #expect(snapshot(folder) == before)
            let kept = await run(["complete", "Ta Da MVP", "--tasks", "keep"], in: folder)
            #expect(try written(kept) == ["Ta Da/projects/Ta Da MVP.md"])
        }
    }

    @Test func reopeningALoggedTaskPutsItBack() async throws {
        try await withCopy(of: "Conformance/LoggingVault") { folder throws in
            let result = await run(["reopen", "Ta Da/logbook/2026-09/Old errand.md"], in: folder)
            let moved = try #require(try data(result)["moved"] as? [String: String])
            let path = try #require(moved["Ta Da/logbook/2026-09/Old errand.md"])
            #expect(try written(result) == [path])
            #expect(try read(path, in: folder).contains("status: Not Started"))
        }
    }
}

@Suite("tada writes subtasks") struct SubtaskWriteTests {
    private let note = """
        ---
        type: task
        status: Doing
        ---
        - [ ] Plain
        - [!] An icon
          - [ ] Nested
        > - [ ] Quoted
        - [x] Done one
        - [ ] Another plain

        Text after.

        """

    @Test func eachMarkerChangesOneByteAsSetMarkerDoes() async throws {
        for (command, marker) in [("tick", Character("x")), ("reopen", " "), ("cancel", "-"), ("start", "/")] {
            try await withVault(["Ta Da/tasks/T.md": note]) { folder throws in
                let item = try #require(await Vault(root: URL(filePath: folder)).loadIndex()["Ta Da/tasks/T.md"])
                let boxes = subtasks(of: item)
                for (number, box) in boxes where box.marker != marker {
                    let before = try read("Ta Da/tasks/T.md", in: folder)
                    #expect(try await writes(["subtask", command, "T", "\(number)"], in: folder) == ["Ta Da/tasks/T.md"])
                    let after = try read("Ta Da/tasks/T.md", in: folder)
                    #expect(after == ChecklistEditor.setMarker(marker, of: box, in: before), "\(command) \(number)")
                    #expect(zip(before.utf8, after.utf8).count { $0 != $1 } == 1 && before.utf8.count == after.utf8.count)
                }
                for number in boxes.map(\.number) {
                    #expect(try await writes(["subtask", command, "T", "\(number)"], in: folder).isEmpty)
                }
            }
        }
    }

    @Test func nestedAndQuotedBoxesKeepTheirPrefix() async throws {
        try await withVault(["Ta Da/tasks/T.md": note]) { folder throws in
            #expect(await run(["subtask", "tick", "T", "nested", "quoted"], in: folder).code == 0)
            let text = try read("Ta Da/tasks/T.md", in: folder)
            #expect(text.contains("\n  - [x] Nested\n> - [x] Quoted\n"))
        }
    }

    @Test func iconsAreNotNumberedOrNamed() async throws {
        try await withVault(["Ta Da/tasks/T.md": note]) { folder throws in
            let listed = try #require(try data(await run(["subtask", "list", "T"], in: folder))["subtasks"] as? [[String: Any]])
            #expect(listed.compactMap { $0["title"] as? String } == ["Plain", "Nested", "Quoted", "Done one", "Another plain"])
            #expect(await run(["subtask", "tick", "T", "icon"], in: folder).code == 3)
            #expect(await run(["subtask", "tick", "T", "6"], in: folder).code == 3)
        }
    }

    @Test func aTextMatchingTwoSubtasksIsAmbiguous() async throws {
        try await withVault(["Ta Da/tasks/T.md": note]) { folder throws in
            let before = try read("Ta Da/tasks/T.md", in: folder)
            let result = await run(["subtask", "tick", "T", "plain"], in: folder)
            #expect(result.code == 2)
            #expect(try failure(result)["code"] as? String == "AMBIGUOUS")
            #expect(try read("Ta Da/tasks/T.md", in: folder) == before)
        }
    }

    @Test func aNumberWithAStaleRevisionIsAConflict() async throws {
        try await withVault(["Ta Da/tasks/T.md": note]) { folder throws in
            let stale = try await revision("Ta Da/tasks/T.md", in: folder)
            #expect(await run(["subtask", "add", "T", "New"], in: folder).code == 0)
            let before = try read("Ta Da/tasks/T.md", in: folder)
            #expect(await run(["subtask", "tick", "T", "1", "--revision", stale], in: folder).code == 4)
            #expect(try read("Ta Da/tasks/T.md", in: folder) == before)
        }
    }

    @Test func addGoesAfterTheLastBoxAtItsIndent() async throws {
        try await withVault(["Ta Da/tasks/T.md": note,
                             "Ta Da/tasks/Nested last.md": "---\ntype: task\n---\n- [ ] A\n  - [ ] B\nText\n",
                             "Ta Da/tasks/None.md": "---\ntype: task\n---\nJust text"]) { folder throws in
            #expect(await run(["subtask", "add", "T", "Next", "After", "--due", "2026-10-09"], in: folder).code == 0)
            let due = try #require(SubtaskLine.setDue(LocalDate("2026-10-09"), in: "- [ ] Next\n", line: 0))
            #expect(try read("Ta Da/tasks/T.md", in: folder)
                == note.replacingOccurrences(of: "- [ ] Another plain\n", with: "- [ ] Another plain\n\(due)- [ ] After >2026-10-09\n"))
            #expect(await run(["subtask", "add", "Nested last", "C"], in: folder).code == 0)
            #expect(try read("Ta Da/tasks/Nested last.md", in: folder) == "---\ntype: task\n---\n- [ ] A\n  - [ ] B\n  - [ ] C\nText\n")
            #expect(await run(["subtask", "add", "None", "First"], in: folder).code == 0)
            #expect(try read("Ta Da/tasks/None.md", in: folder) == "---\ntype: task\n---\nJust text\n- [ ] First\n")
        }
    }

    @Test func aNotesSubtaskTicksTheSameWay() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let path = "Periodic Notes/Daily Notes/2026-10-02.md"
            let before = try read(path, in: folder)
            #expect(try await writes(["subtask", "tick", path, "roadworthy"], in: folder) == [path])
            #expect(try read(path, in: folder) == before.replacingOccurrences(of: "- [ ] Book", with: "- [x] Book"))
        }
    }
}

@Suite("tada review fixes") struct ReviewFixTests {
    @Test func aPathThatIsntThereIsNotFoundNotATitleMatch() async throws {
        try await withVault(["Ta Da/logbook/2026-09/Book dentist.md": "---\ntype: task\nstatus: Done\ncompletedDate: 2026-09-02\n---\n"]) { folder throws in
            let before = snapshot(folder)
            let result = await run(["reopen", "Ta Da/tasks/Book dentist.md"], in: folder)
            #expect(result.code == 3)
            #expect(snapshot(folder) == before)
            #expect(await run(["show", "Book dentist"], in: folder).code == 0)
            #expect(await run(["show", "Ta Da/logbook/2026-09/Book dentist"], in: folder).code == 0)
        }
    }

    @Test func tagRejectsUnknownOptionsAndUnreadableTags() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let before = snapshot(folder)
            #expect(await run(["tag", timesheet, "+work", "--dryrun"], in: folder).code == 2)
            #expect(await run(["tag", timesheet, "+foo bar"], in: folder).code == 2)
            #expect(await run(["tag", timesheet, "-dry-run"], in: folder).code == 2)
            #expect(snapshot(folder) == before)
            #expect(try await writes(["tag", timesheet, "-#h"], in: folder).isEmpty)
        }
    }

    @Test func completingALoggedDoneFileAgainWritesNothing() async throws {
        try await withCopy(of: "Conformance/LoggingVault") { folder throws in
            let before = snapshot(folder)
            #expect(try await writes(["complete", "Ta Da/logbook/2026-09/Call bank.md"], in: folder).isEmpty)
            #expect(snapshot(folder) == before)
        }
    }

    @Test func writesCheckTheFilesKind() async throws {
        try await withVault(["Ta Da/tasks/T.md": "---\ntype: task\nstatus: Doing\n---\n",
                             "Ta Da/projects/P.md": "---\ntype: project\nstatus: Doing\n---\n",
                             "Ta Da/projects/Q.md": "---\ntype: project\nstatus: Doing\n---\n",
                             "Ta Da/areas/A.md": "---\ntype: area\n---\n"]) { folder throws in
            let before = snapshot(folder)
            for arguments in [["status", "T", "ongoing"], ["status", "A", "done"], ["schedule", "A", "2026-10-09"],
                              ["deadline", "A", "none"], ["agenda-on", "P"], ["move", "A", "P"], ["move", "P", "Q"]] {
                let result = await run(arguments, in: folder)
                #expect(result.code == 2, "\(arguments) \(result.stdout)")
            }
            #expect(snapshot(folder) == before)
            #expect(try await writes(["status", "P", "ongoing"], in: folder) == ["Ta Da/projects/P.md"])
        }
    }

    @Test func aFileChangedMidWritePutsBackTheFilesAlreadyWritten() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let context = try Context(options: GlobalOptions.parse(["--vault", folder]), environment: .current)
            var edits = Edits(try await context.load(), try WriteOptions.parse([]), today: today)
            try edits.edit(timesheet) { FrontmatterEditor.clear("dueDate", in: $0) }
            try edits.edit(physio) { FrontmatterEditor.clear("dueDate", in: $0) }
            let changed = try read(physio, in: folder) + "changed\n"
            edits.willWrite = { path in
                if path == physio { try changed.write(toFile: folder + "/" + physio, atomically: true, encoding: .utf8) }
            }
            var expected = snapshot(folder)
            expected[physio] = changed
            #expect { try edits.commit() } throws: { error in
                (error as? CLIError)?.code == .conflict && (error as? CLIError)?.message.contains("nothing was written") == true
            }
            #expect(snapshot(folder) == expected)
        }
    }

    @Test func aFileThatCantBePutBackIsNamed() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let context = try Context(options: GlobalOptions.parse(["--vault", folder]), environment: .current)
            var edits = Edits(try await context.load(), try WriteOptions.parse([]), today: today)
            try edits.edit(timesheet) { FrontmatterEditor.clear("dueDate", in: $0) }
            try edits.edit(physio) { FrontmatterEditor.clear("dueDate", in: $0) }
            edits.willWrite = { path in
                guard path == physio else { return }
                for changed in [timesheet, physio] {
                    try (try read(changed, in: folder) + "changed\n").write(toFile: folder + "/" + changed, atomically: true, encoding: .utf8)
                }
            }
            #expect { try edits.commit() } throws: { error in
                (error as? CLIError)?.message.contains("these stay written: \(timesheet)") == true
            }
        }
    }

    @Test func aDryRunListsEveryMoveTheWriteMakes() async throws {
        try await withCopy(of: "Conformance/LoggingVault") { folder throws in
            let arguments = ["reopen", "Ta Da/logbook/2026-09/Old plan step.md"]
            let planned = try #require(try data(await run(arguments + ["--dry-run"], in: folder))["moved"] as? [String: String])
            let moved = try #require(try data(await run(arguments, in: folder))["moved"] as? [String: String])
            #expect(planned.count == 2)
            #expect(planned == moved)
        }
    }

    @Test func aDryRunDiffSplitsCRLFLines() async throws {
        try await withVault(["Ta Da/tasks/T.md": "---\r\ntype: task\r\nstatus: Doing\r\ndueDate: 2026-10-01\r\n---\r\nBody\r\n"]) { folder throws in
            let dry = try #require(try data(await run(["schedule", "T", "2026-10-09", "--dry-run"], in: folder))["written"] as? [[String: Any]])
            #expect(dry.first?["diff"] as? String == """
                --- a/Ta Da/tasks/T.md
                +++ b/Ta Da/tasks/T.md
                @@ -1,6 +1,6 @@
                 ---
                 type: task
                 status: Doing
                -dueDate: 2026-10-01
                +dueDate: 2026-10-09
                 ---
                 Body
                """)
        }
    }

    @Test func subtaskAddKeepsTheLastBoxsIndentedLines() async throws {
        try await withVault(["Ta Da/tasks/T.md": "---\ntype: task\n---\n- [ ] A\n  - detail of A\nAfter\n"]) { folder throws in
            #expect(await run(["subtask", "add", "T", "New"], in: folder).code == 0)
            #expect(try read("Ta Da/tasks/T.md", in: folder) == "---\ntype: task\n---\n- [ ] A\n  - detail of A\n- [ ] New\nAfter\n")
        }
    }

    @Test func aSubtaskNamedTwiceIsTickedOnceAndAnUppercaseXIsDone() async throws {
        try await withVault(["Ta Da/tasks/T.md": "---\ntype: task\n---\n- [ ] Plain\n- [X] Shouted\n"]) { folder throws in
            #expect(try await writes(["subtask", "tick", "T", "1", "1", "plain"], in: folder) == ["Ta Da/tasks/T.md"])
            #expect(try read("Ta Da/tasks/T.md", in: folder) == "---\ntype: task\n---\n- [x] Plain\n- [X] Shouted\n")
            #expect(try await writes(["subtask", "tick", "T", "2"], in: folder).isEmpty)
        }
    }

    @Test func showCutsTheBodyOnACharacter() async throws {
        try await withVault(["Ta Da/tasks/T.md": "---\ntype: task\n---\n✓✓"]) { folder throws in
            let shown = try data(await run(["show", "T", "--max-bytes", "4"], in: folder))
            #expect(shown["body"] as? String == "✓")
            #expect(shown["bodyTruncated"] as? Bool == true)
        }
    }

    @Test func aWritesRevisionIsShowsRevision() async throws {
        try await withCopy(of: "DesignVault") { folder throws in
            let wrote = try #require(try data(await run(["subtask", "tick", claude, "3"], in: folder))["written"] as? [[String: Any]])
            #expect(wrote.first?["revision"] as? String == (try await revision(claude, in: folder)))
        }
    }
}
