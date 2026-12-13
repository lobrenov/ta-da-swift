import Testing
@testable import TaDaCore

private let today = LocalDate("2026-10-02")!

private let items = [
    makeItem("tasks/Due today.md", "type: task\nstatus: Not Started\ndueDate: 2026-10-02"),
    makeItem("tasks/Agenda undated.md", "type: task\nstatus: Doing\nagenda: true"),
    makeItem("tasks/Agenda later.md", "type: task\nstatus: Doing\nagenda: TRUE\ndueDate: 2026-10-09\ndeadline: 2026-10-12"),
    makeItem("tasks/Agenda overdue.md", "type: task\nstatus: Doing\nagenda: true\ndeadline: 2026-09-30"),
    makeItem("tasks/Agenda done.md", "type: task\nstatus: Done\nagenda: true\ncompletedDate: 2026-10-01"),
    makeItem("tasks/Agenda false.md", "type: task\nstatus: Doing\nagenda: false"),
    makeItem("projects/Agenda project.md", "type: project\nstatus: Doing\nagenda: true"),
]
private let index = VaultIndex(items)

@Test func agendaReadsTrueOnTasksOnly() {
    #expect(items.filter(\.properties.onAgenda).map(\.title) == ["Agenda undated", "Agenda later", "Agenda overdue", "Agenda done"])
}

@Test func todayListsOpenTasksOnTheAgendaWhateverTheirDates() {
    #expect(index.today(today).map(\.title) == ["Agenda overdue", "Agenda later", "Agenda undated", "Due today"])
    #expect(index.agendaDay(LocalDate("2026-10-03")!, today: today).isEmpty)
    #expect(index.agendaDay(LocalDate("2026-10-09")!, today: today).map(\.title) == ["Agenda later"])
}

@Test func onTheAgendaIsntOverdue() {
    #expect(items.filter { index.isOverdue($0, today: today) }.map(\.title) == ["Agenda overdue"])
}

@Test func badgeCountsTasksOnTheAgendaFromToday() {
    let plan = index.badgePlan(today: today)
    #expect(plan.count == 4)
    #expect(plan.changes.isEmpty)
}

@Test func agendaMarksTodayAndGroupsAsToday() {
    let marks = index.dayMarks(from: LocalDate("2026-10-01")!, through: LocalDate("2026-10-31")!, today: today)
    #expect(marks.keys.sorted().map(\.description) == ["2026-09-30", "2026-10-02", "2026-10-09", "2026-10-12"].filter { $0 >= "2026-10-01" })
    let undated = items.first { $0.title == "Agenda undated" }!
    #expect(ListSection.dateGroup(of: undated, today: today) == .today)
}

@Test func agendaIsWrittenAsTrue() {
    #expect(FrontmatterEditor.set("agenda", to: .bool(true), in: "---\ntype: task\n---\n") == "---\ntype: task\nagenda: true\n---\n")
}

@Test func movingForwardTakesATaskOffTheAgenda() {
    let text = "---\ntype: task\nstatus: Done\nagenda: true\ndueDate: 2026-09-28\ncompletedDate: 2026-10-01\nrepeat: every week\n---\n"
    #expect(Recurrence.moveForward(text, path: "Ta Da/tasks/Water.md", today: today, projectClosed: false)
        == "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-05\ncompletedDate:\nrepeat: every week\n---\n")
}

@Test func convertingToANoteRemovesAgenda() {
    #expect(NoteConversion.noteText("---\ntype: task\nagenda: true\ntags: []\n---\n") == "---\ntags: []\n---\n")
}

@Test func draftWritesAgendaForATask() {
    var draft = QuickEntryDraft()
    draft.onAgenda = true
    #expect(draft.text(today: today).contains("agenda: true\n"))
    #expect(!draft.changingKind(to: .project).text(today: today).contains("agenda"))
}

@Test(arguments: [("agenda", true), ("Agenda", true), ("ag", true), ("agen", true), ("on agenda", true),
                  ("on the agenda", true), ("on the ag", true), ("a", false), ("agendas", false), ("on", false), ("today", false)])
func agendaPhrase(_ text: String, _ expected: Bool) {
    #expect(DatePhrase.isAgenda(text) == expected)
}

@Test(arguments: [("clear", true), ("Clear", true), ("cl", true), ("cle", true), ("none", true), ("non", true),
                  ("c", false), ("no", false), ("nov", false), ("clears", false), ("nones", false), ("today", false)])
func clearPhrase(_ text: String, _ expected: Bool) {
    #expect(DatePhrase.isClear(text) == expected)
}
