import Foundation
import Testing
@testable import TaDa

@MainActor @Suite(.serialized)
struct BackForwardTests {
    let folder: TestFolder
    let project = "projects/P.md"

    init() throws {
        folder = try TestFolder(["tasks/A.md": TabTests.task, "projects/P.md": "---\ntype: project\n---\n"])
    }

    @Test func backAndForwardRevisitTheBrowserPages() async {
        let model = await folder.model()
        #expect(model.backPages.isEmpty && model.forwardPages.isEmpty, "opening a folder starts with no history")
        model.show(.loose)
        model.show(.project(project))
        model.goBack()
        #expect(model.domain == .loose && model.forwardPages == [.project(project)])
        model.goBack()
        #expect(model.domain == .agenda && model.backPages.isEmpty)
        model.goForward()
        model.goForward()
        #expect(model.domain == .project(project) && model.forwardPages.isEmpty)
    }

    @Test func showingAPageDropsForward() async {
        let model = await folder.model()
        model.show(.loose)
        model.goBack()
        model.show(.trash)
        #expect(model.forwardPages.isEmpty && model.backPages == [.agenda])
    }

    @Test func aPageWhoseFileIsGoneLeavesTheHistory() async throws {
        let model = await folder.model()
        model.show(.project(project))
        model.show(.loose)
        try FileManager.default.removeItem(at: folder.url.appending(path: project))
        await model.refresh()
        model.goBack()
        #expect(model.domain == .agenda)
    }
}
