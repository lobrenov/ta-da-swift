import Foundation
import TaDaCore
import Testing
@testable import TaDa

@MainActor
struct WidgetSnapshotTests {
    let folder: TestFolder

    init() throws {
        folder = try TestFolder([
            "Ta Da/tasks/Pay rent.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-01\n---\n",
            "Ta Da/tasks/Buy milk.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-03\n---\n",
            "Ta Da/tasks/File taxes.md": "---\ntype: task\nstatus: Doing\ndeadline: 2026-10-03\n---\n",
            "Ta Da/tasks/Walk dog.md": "---\ntype: task\nstatus: Done\ndueDate: 2026-10-03\ncompletedDate: 2026-10-03\n---\n",
            "Ta Da/tasks/Call mum.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-04\n---\n",
            "Ta Da/tasks/Book flights.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-06\ndeadline: 2026-10-08\n---\n",
            "Ta Da/tasks/Renew passport.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-20\n---\n",
            "Ta Da/tasks/Someday.md": "---\ntype: task\nstatus: Not Started\n---\n",
        ])
    }

    /// A row whose task is due on `date` unless `due` or `deadline` say otherwise.
    private func row(_ title: String, _ date: String, overdue: Bool = false, doing: Bool = false, due: String?? = nil,
                     deadline: String? = nil) -> WidgetSnapshot.Row {
        WidgetSnapshot.Row(title: title, path: "Ta Da/tasks/\(title).md", date: date, isOverdue: overdue, isDoing: doing,
                           due: due ?? date, deadline: deadline)
    }

    @Test func todayListsOpenTasksInTheAgendasOrderWithItsCounts() async {
        let snapshot = await folder.model().widgetSnapshot
        #expect(snapshot.hasFolder)
        #expect(snapshot.today == "2026-10-03")
        #expect(snapshot.todayRows == [row("Pay rent", "2026-10-01", overdue: true), row("Buy milk", "2026-10-03"),
                                       row("File taxes", "2026-10-03", doing: true, due: .some(nil), deadline: "2026-10-03")])
        #expect(snapshot.openCount == 3)
        #expect(snapshot.overdueCount == 1)
        #expect(snapshot.doneTodayCount == 1)
    }

    @Test func theNextDaysHoldTheSevenDaysAfterTodayAndTheNextTaskIsTheFirstAfterToday() async {
        let snapshot = await folder.model().widgetSnapshot
        #expect(snapshot.days == [
            WidgetSnapshot.Day(date: "2026-10-04", rows: [row("Call mum", "2026-10-04")]),
            WidgetSnapshot.Day(date: "2026-10-06", rows: [row("Book flights", "2026-10-06", deadline: "2026-10-08")]),
            WidgetSnapshot.Day(date: "2026-10-08", rows: [row("Book flights", "2026-10-08", due: "2026-10-06", deadline: "2026-10-08")]),
        ])
        #expect(snapshot.next == row("Call mum", "2026-10-04"))
    }

    @Test func withNoFolderTheSnapshotSaysSoAndKeepsTheColours() {
        let model = AppModel(defaults: TestSettings())
        let snapshot = model.widgetSnapshot
        #expect(!snapshot.hasFolder)
        #expect(snapshot.todayRows.isEmpty && snapshot.days.isEmpty && snapshot.next == nil)
        #expect(snapshot.openCount == 0)
        #expect(snapshot.light == WidgetSnapshot.Colors(theme: model.shownLightScheme))
    }

    @Test func theColoursAreTheShownLightAndDarkSchemes() async throws {
        let model = await folder.model()
        model.choose(try #require(ThemeSet.named("Ayu")))
        let snapshot = model.widgetSnapshot
        #expect(snapshot.light == WidgetSnapshot.Colors(accent: "#3096dc", link: "#9e75c7", due: "#b88435", deadline: "#e56a6b", done: "#5ba038",
                                                        doing: "#3ca07f", muted: "#686868", text: "#5c6166", strong: "#333538",
                                                        background: "#f8f9fa"))
        #expect(snapshot.dark.accent == "#6dcbfa")
    }

    @Test func atMidnightTheNextDaysTasksJoinTodayAndYesterdaysCountAsOverdue() async {
        let snapshot = await folder.model().widgetSnapshot
        let rolled = snapshot.rolled(to: "2026-10-04")
        #expect(rolled.today == "2026-10-04")
        #expect(rolled.todayRows == [row("Pay rent", "2026-10-01", overdue: true), row("Buy milk", "2026-10-03", overdue: true),
                                     row("File taxes", "2026-10-03", overdue: true, doing: true, due: .some(nil), deadline: "2026-10-03"), row("Call mum", "2026-10-04")])
        #expect(rolled.openCount == 4)
        #expect(rolled.overdueCount == 3)
        #expect(rolled.doneTodayCount == 0)
        #expect(rolled.days.map(\.date) == ["2026-10-06", "2026-10-08"])
        #expect(rolled.next == row("Book flights", "2026-10-06", deadline: "2026-10-08"))
        #expect(snapshot.rolled(to: "2026-10-03") == snapshot)
    }

    @Test func rollingSeveralDaysJoinsEachDayAndAnEarlierDayChangesNothing() async {
        let snapshot = await folder.model().widgetSnapshot
        let rolled = snapshot.rolled(to: "2026-10-06")
        #expect(rolled.todayRows.map(\.title) == ["Pay rent", "Buy milk", "File taxes", "Call mum", "Book flights"])
        #expect(rolled.overdueCount == 4)
        #expect(rolled.days.map(\.date) == ["2026-10-08"])
        #expect(rolled.next == row("Book flights", "2026-10-08", due: "2026-10-06", deadline: "2026-10-08"))
        #expect(snapshot.rolled(to: "2026-10-01") == snapshot)
    }

    @Test func tasksJoiningTodayOnOneDaySortByTitle() async throws {
        let folder = try TestFolder([
            "Ta Da/tasks/Zed.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-04\n---\n",
            "Ta Da/tasks/Abe.md": "---\ntype: task\nstatus: Not Started\ndeadline: 2026-10-04\n---\n",
        ])
        let rolled = await folder.model().widgetSnapshot.rolled(to: "2026-10-04")
        #expect(rolled.todayRows.map(\.title) == ["Abe", "Zed"])
    }

    @Test func theNextTaskPastTheWeekJoinsTodayWhenItsDayComes() async throws {
        let folder = try TestFolder(["Ta Da/tasks/Renew passport.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-20\n---\n"])
        let snapshot = await folder.model().widgetSnapshot
        #expect(snapshot.days.isEmpty)
        let rolled = snapshot.rolled(to: "2026-10-20")
        #expect(rolled.todayRows.map(\.title) == ["Renew passport"])
        #expect(rolled.next == nil)
    }
}

@MainActor
struct WidgetSyncTests {
    let folder: TestFolder

    init() throws {
        folder = try TestFolder(["Ta Da/tasks/Buy milk.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-03\n---\n"])
    }

    final class Record: WidgetStore {
        var written: [WidgetSnapshot] = []
        var reloads = 0
        func write(_ snapshot: WidgetSnapshot) throws { written.append(snapshot) }
        func reloadTimelines() { reloads += 1 }
    }

    @Test func startingWritesNothingUntilTheFolderOpensThenATickWritesOnce() async throws {
        let today = LocalDate("2026-10-03")!
        AppModel.setLastLogged(folder.url, to: today, in: folder.defaults)
        let model = AppModel(defaults: folder.defaults)
        model.today = today
        let record = Record()
        let sync = WidgetSync(model: model, store: record)
        sync.start()
        #expect(record.written.isEmpty)
        await model.choose(folder.url)
        try await Task.sleep(for: .seconds(1.5))
        #expect(record.written.map(\.hasFolder) == [true])
        try await CompleteWidgetTaskIntent.complete("Ta Da/tasks/Buy milk.md", in: model, sync: sync)
        try await Task.sleep(for: .seconds(1.5))
        #expect(record.written.map(\.openCount) == [1, 0])
        #expect(record.reloads == 2)
    }

    @Test func aSyncWritesAndReloadsOnlyWhenTheSnapshotChanged() async {
        let model = await folder.model()
        let record = Record()
        let sync = WidgetSync(model: model, store: record)
        sync.sync()
        #expect(record.written.map(\.openCount) == [1])
        #expect(record.reloads == 1)

        sync.sync()
        #expect(record.written.count == 1)
        #expect(record.reloads == 1)

        await model.setStatus(.done, in: "Ta Da/tasks/Buy milk.md")
        sync.sync()
        #expect(record.written.map(\.doneTodayCount) == [0, 1])
        #expect(record.reloads == 2)
    }
}

struct WidgetLinkTests {
    @Test func aLinkReadsBackAsItself() {
        let file = WidgetLink.file("Ta Da/tasks/Buy milk.md")
        #expect(file.url.absoluteString == "taDa://file/Ta%20Da/tasks/Buy%20milk.md")
        for link in [file, .file("Ta Da/tasks/#1? 50% done; maybe.md"), .agenda, .newTask] {
            #expect(WidgetLink(url: link.url) == link)
        }
        #expect(WidgetLink(url: URL(string: "taDa://elsewhere")!) == nil)
        #expect(WidgetLink(url: URL(string: "https://file/a.md")!) == nil)
    }
}

@MainActor
struct WidgetIntentTests {
    let folder: TestFolder

    init() throws {
        folder = try TestFolder([
            "Ta Da/tasks/Buy milk.md": "---\ntype: task\nstatus: Not Started\ndueDate: 2026-10-03\n---\n",
            "Ta Da/tasks/Walk dog.md": "---\ntype: task\nstatus: Cancelled\ndueDate: 2026-10-03\ncompletedDate: 2026-10-03\n---\n",
        ])
    }

    @Test func completingFromAWidgetSetsDoneAndWritesTheSnapshotOnce() async throws {
        let model = await folder.model()
        let record = WidgetSyncTests.Record()
        let sync = WidgetSync(model: model, store: record)
        sync.sync()
        try await CompleteWidgetTaskIntent.complete("Ta Da/tasks/Buy milk.md", in: model, sync: sync)
        #expect(model.index["Ta Da/tasks/Buy milk.md"]?.properties.status == .done)
        #expect(try folder.read("Ta Da/tasks/Buy milk.md").contains("status: Done"))
        #expect(record.written.map(\.doneTodayCount) == [0, 1])
        #expect(record.written.last?.todayRows.isEmpty == true)
        sync.sync()
        #expect(record.written.count == 2)
        #expect(record.reloads == 2)
    }

    @Test func aClosedTaskStaysAsItIs() async throws {
        let model = await folder.model()
        let record = WidgetSyncTests.Record()
        try await CompleteWidgetTaskIntent.complete("Ta Da/tasks/Walk dog.md", in: model, sync: WidgetSync(model: model, store: record))
        #expect(model.index["Ta Da/tasks/Walk dog.md"]?.properties.status == .cancelled)
        #expect(record.written.count == 1)
    }

    @Test func aLinkShowsItsTaskTheAgendaOnTodayOrAsksForANewTask() async {
        let model = await folder.model()
        model.reveal(link: .file("Ta Da/tasks/Buy milk.md"))
        #expect(model.selection == "Ta Da/tasks/Buy milk.md")
        model.agendaSelection = .day(LocalDate("2026-10-09")!)
        model.domain = .loose
        model.reveal(link: .agenda)
        #expect(model.domain == .agenda)
        #expect(model.agendaSelection == .day(model.today))
        model.reveal(link: .newTask)
        #expect(model.openRequest == .newTask)
    }

    @Test func onIPhoneANewTaskOpensInLooseTasksReadyToType() async throws {
        let model = await folder.model()
        let nav = PhoneNavigation()
        await nav.showNewTask(model)
        let path = try #require(model.selection)
        #expect(model.index[path]?.properties.dueDate == nil)
        #expect(model.titleFocus == path)
        #expect(nav.tab == .tasks)
        #expect(nav.stacks[.tasks] == [.loose, .file(path)])
    }
}

struct WidgetChipTests {
    private func chip(_ date: String, due: String? = nil, deadline: String? = nil) -> WidgetSnapshot.Chip? {
        WidgetSnapshot.Row(title: "T", path: "T.md", date: date, isOverdue: date < "2026-10-03", isDoing: false, due: due,
                           deadline: deadline).chip(today: "2026-10-03")
    }

    @Test func aTodayRowShowsItsDeadlineElseAnOverdueDueDateAsTheAgendaDoes() {
        #expect(chip("2026-10-01", due: "2026-10-01", deadline: "2026-10-10") == .init(text: "7 days left", isLate: false))
        #expect(chip("2026-10-03", due: "2026-10-03", deadline: "2026-10-05") == .init(text: "2 days left", isLate: false))
        #expect(chip("2026-10-03", deadline: "2026-10-03") == .init(text: "Today", isLate: true))
        #expect(chip("2026-10-01", due: "2026-10-01") == .init(text: "1 Oct", isLate: true))
        #expect(chip("2026-10-03", due: "2026-10-03") == nil)
    }

    @Test func aComingDaysRowShowsThatDay() {
        #expect(chip("2026-10-06", due: "2026-10-06", deadline: "2026-10-08") == .init(text: "Tue", isLate: false))
        #expect(chip("2026-10-08", due: "2026-10-06", deadline: "2026-10-08") == .init(text: "5 days left", isLate: false))
    }
}
