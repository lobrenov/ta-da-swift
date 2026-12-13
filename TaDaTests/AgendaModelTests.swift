import Foundation
import Testing
import TaDaCore
@testable import TaDa

/// The Agenda's selection, its lists and settings, and the daily and week notes it opens or creates.
@MainActor
struct AgendaModelTests {
    let folder: TestFolder

    init() throws {
        folder = try TestFolder([
            "tasks/Due today.md": "---\ntype: task\nstatus: Doing\ndueDate: 2026-10-02\n---\n",
            "tasks/Due Monday.md": "---\ntype: task\nstatus: Doing\ndueDate: 2026-10-05\n---\n",
            "periodic notes/daily notes/2026-10-02.md": "- [ ] Call\n",
            "Templates/Daily.md": "---\ntype: note\n---\n## Plan\n- [ ] \n",
        ])
    }

    @Test func opensOnTodayAndFollowsANewDay() async {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        #expect(model.domain == .agenda && model.agendaSelection == .day(LocalDate("2026-10-02")!) && !model.agendaMonthOpen)

        model.today = LocalDate("2026-10-03")!
        #expect(model.agendaSelection == .day(LocalDate("2026-10-03")!), "it was on the old today")

        model.agendaSelection = .day(LocalDate("2026-10-10")!)
        model.today = LocalDate("2026-10-04")!
        #expect(model.agendaSelection == .day(LocalDate("2026-10-10")!), "another day stays")
        model.agendaSelection = .week(LocalDate("2026-10-10")!.isoWeek)
        model.today = LocalDate("2026-10-05")!
        #expect(model.agendaSelection == .week(LocalDate("2026-10-10")!.isoWeek))
    }

    @Test func searchTextNamesADayOrAWeek() {
        let today = LocalDate("2026-10-02")!
        func period(_ text: String, weekNotes: Bool = true) -> AppModel.AgendaSelection? {
            AppModel.searchPeriod(text, today: today, weekNotes: weekNotes, order: .dayMonth, firstWeekday: 2)
        }
        #expect(period("tomorrow") == .day(LocalDate("2026-10-03")!))
        #expect(period("25/12") == .day(LocalDate("2026-12-25")!))
        #expect(period("next week") == .week(ISOWeek(year: 2026, week: 41)!))
        #expect(period("w50") == .week(ISOWeek(year: 2026, week: 50)!))
        #expect(period("next week", weekNotes: false) == .day(LocalDate("2026-10-05")!), "without week notes, a day phrase")
        #expect(period("w50", weekNotes: false) == nil)
        #expect(period("groceries") == nil)
    }

    @Test func aSearchedDayShowsInTheAgendaAndOpensItsNote() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        model.show(.loose)
        model.searchText = "today"
        await model.openSearchPeriod(try #require(model.searchPeriod))
        #expect(model.searchText.isEmpty && model.domain == .agenda)
        #expect(model.agendaSelection == .day(LocalDate("2026-10-02")!))
        #expect(model.selection == "periodic notes/daily notes/2026-10-02.md")
    }

    #if os(macOS)
    @Test func aSearchedWeekOpensInANewTabMadeFirst() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        model.show(.loose)
        model.searchText = "next week"
        await model.openSearchPeriodInNewTab(try #require(model.searchPeriod), background: true)
        let path = try #require(model.note(for: .week(ISOWeek(year: 2026, week: 41)!))?.path, "made")
        #expect(model.tabs.contains(path) && model.selection != path && model.searchText == "next week" && model.domain == .loose)
    }
    #endif

    @Test func steppingMovesADayOrAWeek() async {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        model.stepAgenda(by: -3)
        #expect(model.agendaSelection == .day(LocalDate("2026-09-29")!))
        model.stepAgenda(by: 5)
        #expect(model.agendaSelection == .day(LocalDate("2026-10-04")!))
        model.showAgendaToday()
        #expect(model.agendaSelection == .day(LocalDate("2026-10-02")!))

        model.agendaSelection = .week(LocalDate("2026-12-28")!.isoWeek)
        model.stepAgenda(by: 1)
        #expect(model.agendaSelection == .week(LocalDate("2027-01-04")!.isoWeek))
        model.stepAgenda(by: -2)
        #expect(model.agendaSelection == .week(LocalDate("2026-12-21")!.isoWeek))
    }

    @Test func theListsAndMarksFollowTheSelection() async {
        let model = await folder.model(today: LocalDate("2026-10-01")!)
        #expect(model.agendaTasks.isEmpty)

        model.agendaSelection = .day(LocalDate("2026-10-02")!)
        #expect(model.agendaTasks.map(\.title) == ["Due today"])
        #expect(model.agendaMarks[LocalDate("2026-10-02")!]?.hasOpenTasks == true && model.agendaMarks[LocalDate("2026-10-02")!]?.hasNote == true)

        model.agendaSelection = .week(LocalDate("2026-10-02")!.isoWeek)
        #expect(model.agendaTasks.isEmpty && model.agendaWeekEntries.map(\.item.title) == ["Due today"], "Monday the 5th is the next week")
        #expect(model.agendaMarks[LocalDate("2026-10-05")!]?.hasOpenTasks == true, "the next week is marked for the swipe")
        #expect(model.agendaMarks[LocalDate("2026-10-12")!] == nil, "two weeks on")

        model.agendaMonthOpen = true
        #expect(model.agendaMarks[LocalDate("2026-10-05")!]?.hasOpenTasks == true && model.agendaMarks[LocalDate("2026-10-05")!]?.hasNote == false)
    }

    @Test func repeatingTasksListTheirComingOccurrencesOnDaysAfterTheirDate() async throws {
        let folder = try TestFolder([
            "tasks/Weekly.md": "---\ntype: task\nstatus: Doing\ndueDate: 2026-10-05\nrepeat: every week\n---\n",
            "tasks/Monthly.md": "---\ntype: task\nstatus: Doing\ndeadline: 2026-10-07\nrepeat: every 2 weeks when done\n---\n",
            "tasks/Plain.md": "---\ntype: task\nstatus: Doing\ndueDate: 2026-10-12\n---\n",
        ])
        let model = await folder.model(today: LocalDate("2026-10-03")!)
        let (fifth, twelfth, nineteenth) = (LocalDate("2026-10-05")!, LocalDate("2026-10-12")!, LocalDate("2026-10-19")!)

        model.agendaSelection = .day(fifth)
        #expect(model.agendaOccurrences.isEmpty, "a task's own date lists the task itself")
        model.agendaSelection = .day(twelfth)
        #expect(model.agendaOccurrences.map(\.item.title) == ["Weekly"] && model.agendaTasks.map(\.title) == ["Plain"])
        #expect(model.agendaMarks[twelfth]?.hasOpenTasks == true)
        model.agendaSelection = .day(LocalDate("2026-10-21")!)
        let monthly = try #require(model.agendaOccurrences.first)
        #expect(monthly.item.title == "Monthly" && monthly.kind == .deadline && monthly.estimated)

        model.agendaSelection = .week(twelfth.isoWeek)
        let occurrences = model.agendaOccurrences
        #expect(occurrences.map(\.date) == [twelfth], "the week of the 12th")
        #expect(model.agendaDaySummary(twelfth, entries: model.agendaWeekEntries, occurrences: occurrences) == "1 due · 1 repeat")
        #expect(model.firstRepeat(on: twelfth, entries: model.agendaWeekEntries, occurrences: occurrences) == nil, "a task is due that day")
        #expect(model.agendaDaySummary(LocalDate("2026-10-14")!, entries: model.agendaWeekEntries, occurrences: occurrences).isEmpty)

        model.agendaSelection = .week(nineteenth.isoWeek)
        #expect(model.agendaDaySummary(nineteenth, entries: [], occurrences: model.agendaOccurrences) == "1 repeat")
        #expect(model.firstRepeat(on: LocalDate("2026-10-21")!, entries: [], occurrences: model.agendaOccurrences)?.title == "Monthly")
    }

    @Test func anOverdueRepeatingTaskWithADeadlineListsNothingTodayAndItsNextDatesFromTomorrow() async throws {
        let folder = try TestFolder([
            "tasks/Overdue.md": "---\ntype: task\nstatus: Doing\ndueDate: 2026-10-21\ndeadline: 2026-10-24\nrepeat: every day\n---\n",
        ])
        let model = await folder.model(today: LocalDate("2026-10-26")!)
        #expect(model.agendaOccurrences.isEmpty)
        model.agendaSelection = .day(LocalDate("2026-10-29")!)
        #expect(model.agendaOccurrences.map(\.kind) == [.due])
        model.agendaSelection = .day(LocalDate("2026-10-30")!)
        #expect(model.agendaOccurrences.map(\.kind) == [.due, .deadline])
    }

    @Test func editingARepeatOrADueDateRefreshesTheOccurrences() async throws {
        let folder = try TestFolder(["tasks/Task.md": "---\ntype: task\nstatus: Doing\ndueDate: 2026-10-05\n---\n"])
        let model = await folder.model(today: LocalDate("2026-10-03")!)
        let (path, twelfth) = ("tasks/Task.md", LocalDate("2026-10-12")!)
        model.agendaSelection = .day(twelfth)
        #expect(model.agendaOccurrences.isEmpty)
        await model.setProperty("repeat", to: .text("every week"), in: path)
        #expect(model.agendaOccurrences.map(\.date) == [twelfth])
        await model.setProperty("dueDate", to: .date(LocalDate("2026-10-06")!), in: path)
        #expect(model.agendaOccurrences.isEmpty)
        await model.setProperty("dueDate", to: .date(LocalDate("2026-10-05")!), in: path)
        #expect(model.agendaOccurrences.map(\.date) == [twelfth])
        await model.setProperty("repeat", to: nil, in: path)
        #expect(model.agendaOccurrences.isEmpty)
    }

    @Test func movingTodayForwardMovesTheOccurrences() async throws {
        let folder = try TestFolder(["tasks/Task.md": "---\ntype: task\nstatus: Doing\ndueDate: 2026-10-05\nrepeat: every week\n---\n"])
        let model = await folder.model(today: LocalDate("2026-10-03")!)
        model.agendaSelection = .day(LocalDate("2026-10-12")!)
        #expect(model.agendaOccurrences.map(\.date) == [LocalDate("2026-10-12")!])
        model.today = LocalDate("2026-10-12")!
        #expect(model.agendaOccurrences.isEmpty, "the task is overdue by then, and lists itself")
        model.agendaSelection = .day(LocalDate("2026-10-19")!)
        #expect(model.agendaOccurrences.map(\.date) == [LocalDate("2026-10-19")!])
    }

    @Test func aNewTaskIsDueOnTheSelectedDayOrTodayForAWeek() async throws {
        let model = await folder.model(today: LocalDate("2026-10-03")!)
        model.agendaSelection = .day(LocalDate("2026-10-09")!)
        await model.newTask()
        let first = try #require(model.selection.flatMap { model.index[$0] })
        #expect(model.domain == .agenda && first.properties.dueDate == LocalDate("2026-10-09"))

        model.agendaSelection = .week(LocalDate("2026-10-09")!.isoWeek)
        await model.newTask()
        let second = try #require(model.selection.flatMap { model.index[$0] })
        #expect(second.properties.dueDate == LocalDate("2026-10-03"))

        model.agendaSelection = .day(LocalDate("2026-10-12")!)
        await model.makeDueOnAgendaDay([first.path])
        #expect(model.index[first.path]?.properties.dueDate == LocalDate("2026-10-12"))
    }

    @Test func newFilesFollowTheAgendaPanelWhenItsListHasTheKeyboard() async throws {
        let panel = try TestFolder([
            "Ta Da/areas/Home.md": "---\ntype: area\n---\n",
            "Ta Da/projects/P.md": "---\ntype: project\nstatus: Doing\narea: \"[[Home]]\"\n---\n",
            "Ta Da/projects/Q.md": "---\ntype: project\nstatus: Doing\n---\n",
            "Ta Da/tasks/Q1.md": "---\ntype: task\nstatus: Not Started\nproject: \"[[Q]]\"\ndueDate: 2026-10-02\n---\n",
        ])
        let model = await panel.model(today: LocalDate("2026-10-02")!)
        model.layout = .comfortable
        model.agendaPlacement = .right
        model.agendaPanelOpen = true
        model.show(.project("Ta Da/projects/P.md"))
        model.selection = "Ta Da/tasks/Q1.md"
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: ["Ta Da/tasks/Q1.md"], isAgendaPanel: true)

        await model.newTaskOrNote()
        let fromPanel = try #require(model.selection.flatMap { model.index[$0] })
        #expect(fromPanel.properties.dueDate == LocalDate("2026-10-02") && fromPanel.properties.project?.title == "Q")
        #expect(model.domain == .project("Ta Da/projects/P.md"), "the list panel stays")

        model.show(.area("Ta Da/areas/Home.md"))
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: [], isAgendaPanel: true)
        await model.newProject()
        let project = try #require(model.selection.flatMap { model.index[$0] })
        #expect(project.properties.kind == .project && project.properties.area == nil)

        model.show(.project("Ta Da/projects/P.md"))
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: [])
        await model.newTaskOrNote()
        let fromList = try #require(model.selection.flatMap { model.index[$0] })
        #expect(fromList.properties.project?.title == "P" && fromList.properties.dueDate == nil)

        model.agendaPanelOpen = false
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: [], isAgendaPanel: true)
        await model.newTaskOrNote()
        let panelClosed = try #require(model.selection.flatMap { model.index[$0] })
        #expect(panelClosed.properties.project?.title == "P", "a closed panel has no keyboard")
    }

    @Test func settingsStartAtTheirDefaultsAndAreKeptInTheFolder() async {
        let model = await folder.model()
        #expect(model.dailyNoteNames == DailyNoteNames(dailyFolder: "Periodic Notes/Daily Notes", weekFolder: "Periodic Notes/Weekly Notes"))
        #expect(model.weekNotes && model.dailyTemplate == nil && model.weekTemplate == nil)

        model.dailyFolder = "Journal"
        model.weekFolder = ""
        model.weekNotes = false
        model.dailyTemplate = "Templates/Daily.md"
        await model.finishSavingSettings()
        let reopened = await folder.model()
        #expect(reopened.dailyNoteNames == DailyNoteNames(dailyFolder: "Journal", weekFolder: ""))
        #expect(!reopened.weekNotes && reopened.dailyTemplate == "Templates/Daily.md" && reopened.weekTemplate == nil)
    }

    @Test func openingADaysNoteFindsItInAFolderOfAnotherCase() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        await model.openOrCreateNote(for: .day(LocalDate("2026-10-02")!))
        #expect(model.selection == "periodic notes/daily notes/2026-10-02.md")
        #expect(!FileManager.default.fileExists(atPath: folder.url.appending(path: "Periodic Notes/Daily Notes/2026-10-02 2.md").path))
    }

    @Test func aMissingNoteIsCreatedOnceWithTheTemplateAndItsFolders() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        model.dailyFolder = "Journal/Days"
        model.dailyTemplate = "Templates/Daily.md"
        let day = LocalDate("2026-10-03")!
        await model.openOrCreateNote(for: .day(day))
        #expect(model.selection == "Journal/Days/2026-10-03.md")
        #expect(try folder.read("Journal/Days/2026-10-03.md") == NewFile.dailyNote(template: "---\ntype: note\n---\n## Plan\n- [ ] \n", today: model.today))
        #expect(try folder.read("Journal/Days/2026-10-03.md").hasSuffix("## Plan\n- [ ] \n"))
        #expect(model.index.dailyNote(for: day, names: model.dailyNoteNames) != nil)

        model.selection = nil
        await model.openOrCreateNote(for: .day(day))
        #expect(model.selection == "Journal/Days/2026-10-03.md")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.appending(path: "Journal/Days").path) == ["2026-10-03.md"])
    }

    @Test func aWeekNoteUsesItsOwnFolderAndTemplate() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        model.weekTemplate = "Templates/Missing.md"
        let week = LocalDate("2026-10-02")!.isoWeek
        await model.openOrCreateNote(for: .week(week))
        #expect(model.selection == "periodic notes/Weekly Notes/2026-W40.md")
        #expect(try folder.read("Periodic Notes/Weekly Notes/2026-W40.md") == NewFile.dailyNote(template: nil, today: model.today),
                "a template that can't be read is left out")
    }

    @Test func aNameTakenOnDiskButNotIndexedIsSelectedNotNumbered() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        try folder.write("Typed elsewhere\n", "Periodic Notes/Daily Notes/2026-10-04.md")
        await model.openOrCreateNote(for: .day(LocalDate("2026-10-04")!))
        #expect(model.selection == "periodic notes/daily notes/2026-10-04.md", "the file as the folder is on disk")
        #expect(try folder.read("Periodic Notes/Daily Notes/2026-10-04.md") == "Typed elsewhere\n")
    }

    @Test func aNewNoteGoesInTheExistingFolderInItsOwnCase() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        // Only "periodic notes/daily notes" exists, in lower case.
        await model.openOrCreateNote(for: .day(LocalDate("2026-10-03")!))
        #expect(model.selection == "periodic notes/daily notes/2026-10-03.md")
        #expect(model.index["periodic notes/daily notes/2026-10-03.md"] != nil)

        model.weekFolder = "PERIODIC NOTES/Weekly Notes"
        await model.openOrCreateNote(for: .week(LocalDate("2026-10-02")!.isoWeek))
        #expect(model.selection == "periodic notes/Weekly Notes/2026-W40.md", "the folder that exists keeps its case, the rest is as set")
        await model.refresh()
        #expect(model.index.items.keys.filter { $0.lowercased().hasSuffix("2026-w40.md") }.count == 1)
    }

    @Test func aDayShowsItsWeekNoteWhileItHasCheckboxes() async throws {
        let model = await folder.model(today: LocalDate("2026-10-02")!)
        let day = LocalDate("2026-10-02")!
        #expect(model.weekNote(on: day) == nil, "no week note")
        try folder.write("Plan\n", "periodic notes/Weekly Notes/2026-W40.md")
        await model.refresh()
        #expect(model.weekNote(on: day) == nil, "no checkboxes")
        try folder.write("- [x] Plan\n", "periodic notes/Weekly Notes/2026-W40.md")
        await model.refresh()
        #expect(model.weekNote(on: day)?.path == "periodic notes/Weekly Notes/2026-W40.md")
        #expect(model.weekNote(on: LocalDate("2026-10-05")!) == nil, "another week")
        model.weekNotes = false
        #expect(model.weekNote(on: day) == nil, "week notes off")
    }

    @Test func tickingABoxInADailyNoteUpdatesItsDot() async throws {
        let folder = try TestFolder(["periodic notes/daily notes/2026-10-03.md": "- [ ] Call\n"])
        let day = LocalDate("2026-10-03")!
        let model = await folder.model(today: day)
        model.selection = "periodic notes/daily notes/2026-10-03.md"
        await model.loading?.value
        let document = try #require(model.document)
        #expect(model.agendaMarks[day]?.hasOpenTasks == true && model.agendaMarks[day]?.hasNote == true)
        document.text = "- [x] Call\n"
        #expect(model.agendaMarks[day]?.hasOpenTasks == false && model.agendaMarks[day]?.hasNote == true, "the note's dot stays")
        document.text = "- [x] Call\n- [ ] Write\n"
        #expect(model.agendaMarks[day]?.hasOpenTasks == true && model.agendaMarks[day]?.hasNote == true)
    }
}

struct DailyNotesSettingsTests {
    @Test func typedFoldersLoseWhitespaceAndOuterSlashes() {
        #expect(AppModel.cleanedFolder("  /Periodic Notes/Daily/ ") == "Periodic Notes/Daily")
        #expect(AppModel.cleanedFolder("Journal") == "Journal")
        #expect(AppModel.cleanedFolder(" / ") == "")
        #expect(AppModel.cleanedFolder("") == "")
    }

    @Test func aTemplateIsMissingWhenItsNoteIsGone() {
        let paths = ["Templates/Daily.md"]
        #expect(AppModel.missingTemplate(nil, among: paths) == nil)
        #expect(AppModel.missingTemplate("Templates/Daily.md", among: paths) == nil)
        #expect(AppModel.missingTemplate("Templates/Old.md", among: paths) == "Templates/Old.md")
        #expect("Templates/Old.md".missingTemplateLabel == "Old (missing)")
    }
}
