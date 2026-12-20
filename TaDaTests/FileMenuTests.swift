import AppKit
import CoreTransferable
import Foundation
import Testing
import UniformTypeIdentifiers
import TaDaCore
@testable import TaDa

@MainActor
struct FileMenuTests {
    let folder: TestFolder

    init() throws {
        folder = try TestFolder([
            "Ta Da/projects/Ta Da MVP.md": "---\ntype: project\nstatus: Doing\n---\n",
            "Ta Da/tasks/One.md": "---\ntype: task\nstatus: Doing\n---\n",
            "Ta Da/tasks/Two.md": "---\ntype: task\nstatus: Doing\n---\n",
            "Ta Da/tasks/Three.md": "---\ntype: task\nstatus: Doing\n---\n",
        ])
    }

    private func titles(_ path: String, _ model: AppModel) -> [String] {
        FileMenuAction.actions(for: path, model: model).map(\.title)
    }

    @Test func everyFileCanBeRevealedInFinderWithoutAShortcut() async {
        let model = await folder.model()
        #expect(titles("Ta Da/tasks/One.md", model) == ["New Tab", "New Background Tab", "Move", "Schedule", "Deadline", "Tags", "Convert", "Copy", "Reveal in Finder", "Delete"])
        #expect(titles("Ta Da/projects/Ta Da MVP.md", model) == ["New Tab", "New Background Tab", "New Task in Ta Da MVP", "Move", "Schedule", "Deadline", "Tags", "Copy", "Reveal in Finder", "Delete"])

        let paths = ["Ta Da/tasks/One.md", "Ta Da/tasks/Two.md", "Ta Da/tasks/Three.md"]
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: paths, allowsMultipleSelection: true)
        model.selection = paths[0]
        model.extendSelection(to: paths[2])
        #expect(titles(paths[1], model) == ["Move", "Schedule", "Deadline", "Copy", "Reveal in Finder", "Delete"])
        #expect(model.picked == Set(paths), "the menu bar's Reveal in Finder shows the picked tasks")

        await model.moveToTrash(["Ta Da/tasks/One.md"])
        model.show(.trash)
        let actions = FileMenuAction.actions(for: ".trash/One.md", model: model)
        #expect(actions.map(\.title) == ["Restore", "Copy", "Reveal in Finder", "Delete Forever"])
        #expect(actions.first { $0.title == "Reveal in Finder" }?.shortcut == "")
    }

    @Test func theTasksListBackgroundAndLooseRowMakeFiles() async {
        let model = await folder.model()
        #expect(FileMenuAction.newTaskFiles(model: model).map(\.title) == ["New Area", "New Project", "New Task"])
        #expect(FileMenuAction.newLooseTask(model: model).title == "New Task")
        let project = model.index["Ta Da/projects/Ta Da MVP.md"]
        #expect(project.map { FileMenuAction.newTask(in: $0, model: model).title } == "New Task in Ta Da MVP")
    }

    @Test func aLooseTaskFromTheMenuIgnoresThePickedTasksProject() async throws {
        let model = await folder.model()
        model.selection = "Ta Da/tasks/One.md"
        FileMenuAction.newLooseTask(model: model).run()
        for _ in 0..<100 where model.index.tasks.count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.domain == .loose)
        let made = try #require(model.selection.flatMap { model.index[$0] })
        #expect(made.title == "Untitled" && made.properties.project == nil && made.properties.area == nil)
    }

    @Test func aProjectsMenuMakesATaskInIt() async throws {
        let model = await folder.model()
        let project = try #require(model.index["Ta Da/projects/Ta Da MVP.md"])
        FileMenuAction.newTask(in: project, model: model).run()
        for _ in 0..<100 where model.index.tasks.count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.domain == .project(project.path))
        let made = try #require(model.selection.flatMap { model.index[$0] })
        #expect(model.index.parent(of: made)?.path == project.path)
    }

    @Test func aTasksConvertMenuMakesAProjectOrANote() async throws {
        let model = await folder.model()
        let actions = FileMenuAction.actions(for: "Ta Da/tasks/One.md", model: model)
        let convert = try #require(actions.first { $0.title == "Convert" })
        #expect(convert.startsGroup && convert.submenu.flatMap(\.items).map(\.title) == ["Project", "Note"])
        let copy = try #require(actions.first { $0.title == "Copy" })
        #expect(copy.submenu.flatMap(\.items).map(\.title) == ["markdown link", "path from vault folder", "path from system root"])
        #expect(copy.submenu.flatMap(\.items).map(\.shortcut) == ["⇧⌘C", "", ""])
        convert.submenu[0].items[1].run()
        for _ in 0..<100 where model.index["One.md"] == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.index["One.md"]?.properties.kind == .note && model.index["Ta Da/tasks/One.md"] == nil)
    }

    @Test func aNotesMenuConvertsMovesAndTrashes() async throws {
        try folder.write("A note\n", "Meetings/Ark.md")
        let model = await folder.model()
        let row = FileMenuAction.noteActions(for: "Meetings/Ark.md", model: model, onRow: true, at: .zero, in: NSWindow())
        #expect(row.map(\.title) == ["New Tab", "New Background Tab", "Convert", "Tags", "Move to Folder",
                                     "Copy", "Reveal in Finder", "Delete"])
        let page = FileMenuAction.noteActions(for: "Meetings/Ark.md", model: model, onRow: false, at: nil, in: nil)
        #expect(page.map(\.title) == ["Convert", "Copy", "Reveal in Finder", "Delete"])
        let targets = page[0].submenu.flatMap(\.items)
        #expect(targets.map(\.title) == ["Task", "Project", "Area"])
        #expect(targets.map(\.shortcut) == ["Ta Da/tasks/", "Ta Da/projects/", "Ta Da/areas/"])
        targets[1].run()
        #expect(model.convertRequest?.path == "Meetings/Ark.md" && model.convertRequest?.kind == .project)
        page[3].run()
        for _ in 0..<100 where model.trash.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.index["Meetings/Ark.md"] == nil && model.trash.map(\.id) == [".trash/Meetings/Ark.md"])
    }

    @Test func aNotesMenuMovesToFoldersAndActsOnPickedNotes() async throws {
        try folder.write("A\n", "Meetings/Ark.md")
        try folder.write("B\n", "Meetings/Budget.md")
        try folder.write("C\n", "Loose.md")
        let model = await folder.model()
        let window = NSWindow()
        let row = FileMenuAction.noteActions(for: "Meetings/Ark.md", model: model, onRow: true, at: .zero, in: window)
        #expect(row.map(\.title).contains("Move to Folder"))
        #expect(FileMenuAction.moveTargets(for: "Meetings/Ark.md", model: model).map(\.path) == [""])
        #expect(FileMenuAction.moveTargets(for: "Loose.md", model: model).map(\.path) == ["Meetings"])
        #expect(!titles("Meetings/Ark.md", model).contains("Move to Folder"), "VoiceOver's actions have no point to open it at")

        model.show(.folder("Meetings"))
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: ["Meetings/Ark.md", "Meetings/Budget.md"], allowsMultipleSelection: true)
        model.selection = "Meetings/Ark.md"
        model.extendSelection(to: "Meetings/Budget.md")
        #expect(titles("Meetings/Ark.md", model) == ["Copy", "Reveal in Finder", "Delete"])
    }

    @Test func tagsWithoutAPointOpensTheNote() async throws {
        try folder.write("A\n", "Meetings/Ark.md")
        let model = await folder.model()
        FileMenuAction.actions(for: "Meetings/Ark.md", model: model).first { $0.title == "Tags" }?.run()
        #expect(model.selection == "Meetings/Ark.md" && model.propertyMenuRequest?.onChip == true)
    }

    @Test func tagsOpensTheMenuForTheOneFileTheMenuActsOn() async {
        let model = await folder.model()
        let tags = FileMenuAction.actions(for: "Ta Da/tasks/One.md", model: model).first { $0.title == "Tags" }
        #expect(tags?.shortcut == "⌘T")
        tags?.run()
        #expect(model.propertyMenuRequest?.menu == .tags)
        #expect(model.propertyMenuRequest?.paths == ["Ta Da/tasks/One.md"] && model.propertyMenuRequest?.onChip == false)
    }

    @Test func anAreasMenuMakesFilesInItOpensItAndDeletes() async throws {
        try folder.write("---\ntype: area\n---\n", "Ta Da/areas/Home.md")
        let model = await folder.model()
        #expect(titles("Ta Da/areas/Home.md", model) == ["New Tab", "New Background Tab", "New Task in Home", "New Project in Home", "Area File", "Tags", "Copy", "Reveal in Finder", "Delete"])
        FileMenuAction.actions(for: "Ta Da/areas/Home.md", model: model).first { $0.title == "Area File" }?.run()
        #expect(model.domain == .area("Ta Da/areas/Home.md") && model.selection == "Ta Da/areas/Home.md")
    }

    @Test func aDraggedTaskIsItsFile() async throws {
        let model = await folder.model()
        let url = try #require(model.vault?.url(for: "Ta Da/tasks/One.md"))
        let file = TaskFile(path: "Ta Da/tasks/One.md", url: url)
        #expect(file.exportedContentTypes().contains(.fileURL))
        #expect(model.vault?.path(of: url) == "Ta Da/tasks/One.md", "a drop finds the task again")
    }
}
