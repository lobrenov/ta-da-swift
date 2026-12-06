import Testing
@testable import TaDaCore

private func project(_ status: String) -> Item { makeItem("Ta Da/projects/Kombi.md", "type: project\nstatus: \(status)") }
private func task(_ name: String, _ status: String, parent: String = "project: \"[[Kombi]]\"") -> Item {
    makeItem("Ta Da/tasks/\(name).md", "type: task\nstatus: \(status)\n\(parent)")
}
private func logged(_ name: String, _ status: String) -> Item {
    makeItem("Ta Da/logbook/2026-09/\(name).md", "type: task\nstatus: \(status)\nproject: \"[[Kombi]]\"")
}
private let loggedProject = makeItem("Ta Da/logbook/2026-09/Kombi.md", "type: project\nstatus: Done")
private func change(_ path: String, _ status: Status) -> StatusChange { StatusChange(path: path, status: status) }
private let kombi = "Ta Da/projects/Kombi.md"

@Suite("StatusRules.plan") struct StatusPlanTests {
    @Test func setsOneFileWhenNothingElseFollows() {
        let a = task("A", "Doing")
        #expect(StatusRules.plan(.done, for: a, in: VaultIndex([project("Doing"), a])) == .changes([change(a.path, .done)], unlog: nil))
    }

    @Test func asksBeforeClosingAProjectWithOpenTasks() {
        let p = project("Doing"), open = task("A", "Doing")
        #expect(StatusRules.plan(.done, for: p, in: VaultIndex([p, open, task("B", "Done")]))
                == .ask(CompletionQuestion(project: p, status: .done, tasks: [open])))
        #expect(StatusRules.plan(.cancelled, for: p, in: VaultIndex([p, open]))
                == .ask(CompletionQuestion(project: p, status: .cancelled, tasks: [open])))
    }

    @Test func closesAProjectWithoutOpenTasksOrOpensOneWithoutAsking() {
        let p = project("Doing")
        #expect(StatusRules.plan(.done, for: p, in: VaultIndex([p, task("B", "Done")])) == .changes([change(p.path, .done)], unlog: nil))
        #expect(StatusRules.plan(.blocked, for: p, in: VaultIndex([p, task("A", "Doing")])) == .changes([change(p.path, .blocked)], unlog: nil))
    }

    @Test(arguments: ["Done", "Cancelled"]) func reopensAClosedProjectWithAReopenedTask(closed: String) {
        let t = task("A", "Done")
        #expect(StatusRules.plan(.notStarted, for: t, in: VaultIndex([project(closed), t]))
                == .changes([change(t.path, .notStarted), change(kombi, .doing)], unlog: nil))
    }

    @Test func leavesAnOpenProjectALooseTaskAndATaskThatWasntClosedAlone() {
        let closed = task("A", "Cancelled")
        #expect(StatusRules.plan(.doing, for: closed, in: VaultIndex([project("Blocked"), closed])) == .changes([change(closed.path, .doing)], unlog: nil))
        let loose = task("L", "Done", parent: "")
        #expect(StatusRules.plan(.doing, for: loose, in: VaultIndex([project("Done"), loose])) == .changes([change(loose.path, .doing)], unlog: nil))
        let open = task("O", "Doing")
        #expect(StatusRules.plan(.blocked, for: open, in: VaultIndex([project("Done"), open])) == .changes([change(open.path, .blocked)], unlog: nil))
        let stillClosed = task("C", "Done")
        #expect(StatusRules.plan(.cancelled, for: stillClosed, in: VaultIndex([project("Done"), stillClosed]))
                == .changes([change(stillClosed.path, .cancelled)], unlog: nil))
    }

    @Test func changesNothingForAnAreaOrANote() {
        let area = makeItem("Ta Da/areas/Home.md", "type: area")
        let note = makeItem("Notes/Idea.md", "tags: []")
        #expect(StatusRules.plan(.done, for: area, in: VaultIndex([area])) == .changes([], unlog: nil))
        #expect(StatusRules.plan(.done, for: note, in: VaultIndex([note])) == .changes([], unlog: nil))
    }
}

@Suite("StatusRules.plan on logged files") struct StatusPlanLoggedTests {
    @Test func putsAReopenedLoggedTaskBackWithItsLoggedProjectAsDoing() {
        let t = logged("A", "Done")
        #expect(StatusRules.plan(.notStarted, for: t, in: VaultIndex([loggedProject, t]))
                == .changes([change(t.path, .notStarted)], unlog: UnlogRequest(paths: [t.path], doing: [loggedProject.path])))
    }

    @Test func putsBackALoggedProjectForAnOpenTaskThatsLive() {
        let t = task("A", "Doing")
        #expect(StatusRules.plan(.blocked, for: t, in: VaultIndex([loggedProject, t]))
                == .changes([change(t.path, .blocked)], unlog: UnlogRequest(paths: [loggedProject.path], doing: [loggedProject.path])))
    }

    @Test func putsBackALoggedTaskUnderALiveDoneProjectAndReopensTheProject() {
        let t = logged("A", "Cancelled")
        #expect(StatusRules.plan(.doing, for: t, in: VaultIndex([project("Done"), t]))
                == .changes([change(t.path, .doing), change(kombi, .doing)], unlog: UnlogRequest(paths: [t.path], doing: [])))
    }

    @Test func putsBackALoggedProjectAloneAndNothingForAFileClosedAgain() {
        #expect(StatusRules.plan(.doing, for: loggedProject, in: VaultIndex([loggedProject]))
                == .changes([change(loggedProject.path, .doing)], unlog: UnlogRequest(paths: [loggedProject.path], doing: [])))
        let t = logged("A", "Done")
        #expect(StatusRules.plan(.cancelled, for: t, in: VaultIndex([loggedProject, t])) == .changes([change(t.path, .cancelled)], unlog: nil))
    }
}

@Suite("StatusRules.toggle and answer") struct StatusToggleAnswerTests {
    @Test func completesAnOpenTaskAndReopensAClosedOneWithItsProject() {
        let open = task("A", "Blocked")
        #expect(StatusRules.toggle(open, in: VaultIndex([open])) == .changes([change(open.path, .done)], unlog: nil))
        let done = task("B", "Done")
        #expect(StatusRules.toggle(done, in: VaultIndex([project("Done"), done]))
                == .changes([change(done.path, .notStarted), change(kombi, .doing)], unlog: nil))
    }

    @Test func asksForAProjectWithOpenTasksAndReopensOneToNotStarted() {
        let p = project("Doing")
        guard case .ask = StatusRules.toggle(p, in: VaultIndex([p, task("A", "Doing")])) else { Issue.record("no question"); return }
        let done = project("Done")
        #expect(StatusRules.toggle(done, in: VaultIndex([done])) == .changes([change(done.path, .notStarted)], unlog: nil))
    }

    @Test func answerSetsTheProjectThenTheTasksItHasOpenNow() {
        let p = project("Doing"), first = task("A", "Doing")
        guard case .ask(let question) = StatusRules.plan(.done, for: p, in: VaultIndex([p, first])) else {
            Issue.record("no question"); return
        }
        let later = VaultIndex([p, first, task("B", "Blocked"), task("C", "Done")])
        #expect(StatusRules.answer(question, tasksAs: .cancelled, in: later)
                == [change(p.path, .done), change("Ta Da/tasks/A.md", .cancelled), change("Ta Da/tasks/B.md", .cancelled)])
    }

    @Test func answerDoesntSetAProjectAlreadyAtTheAskedStatusOrOneThatsGone() {
        let question = CompletionQuestion(project: project("Doing"), status: .done, tasks: [task("A", "Doing")])
        #expect(StatusRules.answer(question, tasksAs: .done, in: VaultIndex([project("Done"), task("A", "Doing")]))
                == [change("Ta Da/tasks/A.md", .done)])
        #expect(StatusRules.answer(question, tasksAs: .done, in: VaultIndex([])).isEmpty)
    }
}
