import Foundation
import Testing
@testable import TaDa

@MainActor @Suite(.serialized)
struct WindowLayoutTests {
    let folder: TestFolder
    let project = "projects/Garden.md"

    init() throws {
        folder = try TestFolder([project: "---\ntype: project\n---\n", "tasks/A.md": "---\ntype: task\n---\n",
                                 "notes/Daily/2026-10-03.md": "# Today\n"])
    }

    @Test func layoutSettingsDefaultToRoomyAndAreKept() async {
        let defaults = TestSettings()
        let model = AppModel(defaults: defaults)
        #expect(model.layout == .roomy && model.agendaPlacement == .left && model.notesLayout == .tree && model.agendaPanelOpen)
        #expect(model.tasksLayout == .twoPane)
        model.layout = .compact
        model.agendaPlacement = .right
        model.notesLayout = .twoPane
        model.tasksLayout = .tree
        model.agendaPanelOpen = false
        let reopened = AppModel(defaults: defaults)
        #expect(reopened.layout == .compact && reopened.agendaPlacement == .right && reopened.notesLayout == .twoPane)
        #expect(reopened.tasksLayout == .tree)
        #expect(!reopened.agendaPanelOpen)
    }

    @Test func taskTreeFoldsSurviveARelaunchAndFollowARenameAndAMove() async {
        let model = await folder.model()
        #expect(model.isTaskParentFolded("") && model.isTaskParentFolded(project), "everything starts folded")
        model.toggleTaskParentFolded(project)
        model.toggleTaskParentFolded(project, completed: true)
        #expect(!model.isTaskParentFolded(project) && !model.isTaskParentFolded(project, completed: true))
        #expect(model.isTaskParentFolded(""))
        let reopened = AppModel(defaults: folder.defaults)
        #expect(!reopened.isTaskParentFolded(project) && !reopened.isTaskParentFolded(project, completed: true), "survives a relaunch")

        await model.rename(project, to: "Yard")
        #expect(!model.isTaskParentFolded("projects/Yard.md") && !model.isTaskParentFolded("projects/Yard.md", completed: true))
        #expect(model.isTaskParentFolded(project))

        await model.renameFolder("projects", to: "plans")
        #expect(!model.isTaskParentFolded("plans/Yard.md") && !model.isTaskParentFolded("plans/Yard.md", completed: true))
    }

    @Test func onlyTheRailLayoutsHaveARail() {
        #expect(!WindowLayout.roomy.hasRail && WindowLayout.comfortable.hasRail && WindowLayout.compact.hasRail)
    }

    @Test func eachDomainHasItsRailSection() {
        #expect(AppModel.railSection(for: .agenda) == .agenda)
        #expect(AppModel.railSection(for: .loose) == .tasks && AppModel.railSection(for: .project("p")) == .tasks)
        #expect(AppModel.railSection(for: .area("a")) == .tasks && AppModel.railSection(for: .tag(nil)) == .tags)
        #expect(AppModel.railSection(for: .folder("")) == .notes && AppModel.railSection(for: .attachments) == .files)
        #expect(AppModel.railSection(for: .logbook) == .logbook && AppModel.railSection(for: .trash) == .trash)
    }

    @Test func tasksStepsFromItsRootIntoAProjectAndBack() async {
        let model = await folder.model()
        model.layout = .comfortable
        model.pick(.tasks)
        #expect(model.railSection == .tasks && model.listAtRoot)
        model.pickProjectOrArea(.project(project))
        #expect(model.domain == .project(project) && model.railSection == .tasks && !model.listAtRoot)
        model.backToRoot()
        #expect(model.listAtRoot && model.domain == .project(project))
        model.pickProjectOrArea(.project(project))
        model.pick(.tasks)
        #expect(model.listAtRoot, "picking Tasks again goes back to the root")
    }

    @Test func railPicksShowTheirPages() async {
        let model = await folder.model()
        model.layout = .compact
        model.pick(.files)
        #expect(model.domain == .attachments && model.railSection == .files)
        model.pick(.trash)
        #expect(model.domain == .trash && model.railSection == .trash)
        model.searchText = "garden"
        model.pick(.notes)
        #expect(model.searchText.isEmpty && model.railSection == .notes && model.listAtRoot)
        let requests = model.searchFocusRequest
        model.pick(.search)
        #expect(model.railSection == .search && model.searchFocusRequest == requests + 1)
    }

    @Test func railPicksShowTheirSectionWhenItsDomainIsAlreadyOpen() async {
        let model = await folder.model()
        model.layout = .comfortable
        model.show(.agenda)
        model.pick(.tasks)
        model.pick(.agenda)
        #expect(model.railSection == .agenda)
        model.show(.trash)
        model.pick(.notes)
        model.pick(.trash)
        #expect(model.railSection == .trash)
    }

    @Test func theAgendaInItsPanelOpensThePanel() async {
        let model = await folder.model()
        model.layout = .comfortable
        model.show(.loose)
        model.agendaPlacement = .right
        model.agendaPanelOpen = false
        model.show(.agenda)
        #expect(model.agendaPanelOpen && model.domain == .loose)
        model.layout = .roomy
        model.show(.agenda)
        #expect(model.domain == .agenda, "Roomy has no panel")
    }

    @Test func theAgendaSectionGivesWayToTasksOnceItsAPanel() async {
        let model = await folder.model()
        model.layout = .compact
        model.pick(.agenda)
        #expect(model.railSection == .agenda)
        model.agendaPlacement = .right
        #expect(model.railSection == .tasks && model.listAtRoot)
    }
}
