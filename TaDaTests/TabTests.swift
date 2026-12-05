import Foundation
import Testing
@testable import TaDa

@MainActor
struct TabTests {
    let folder: TestFolder
    static let task = "---\ntype: task\n---\n"
    let a = "tasks/A.md", b = "tasks/B.md", c = "tasks/C.md"

    init() throws {
        folder = try TestFolder(["tasks/A.md": Self.task, "tasks/B.md": Self.task, "tasks/C.md": Self.task])
    }

    /// A model with tabs on `paths`, the one at `front` in front.
    private func model(tabs paths: [String], front: Int) async -> AppModel {
        let model = await folder.model(selecting: paths[0])
        for path in paths.dropFirst() { model.openInNewTab(path, background: false) }
        model.selection = paths[front]
        return model
    }

    @Test func aPlainOpenFillsTheForegroundTab() async {
        let model = await folder.model()
        #expect(model.tabs.isEmpty)
        model.selection = a
        #expect(model.tabs == [a] && model.frontTab == 0)
        model.selection = b
        #expect(model.tabs == [b] && model.frontTab == 0)
    }

    @Test func aFileWithATabTakesItForward() async {
        let model = await model(tabs: [a, b], front: 0)
        model.selection = b
        #expect(model.tabs == [a, b] && model.frontTab == 1)
    }

    @Test func newTabsOpenAfterTheForegroundOne() async {
        let model = await folder.model(selecting: a)
        model.openInNewTab(b, background: true)
        #expect(model.tabs == [a, b] && model.selection == a && model.frontTab == 0)
        model.openInNewTab(c, background: false)
        #expect(model.tabs == [a, c, b] && model.selection == c && model.frontTab == 1)
        model.openInNewTab(b, background: false)
        #expect(model.tabs == [a, c, b] && model.selection == b, "a file has one tab")
        model.openInNewTab(a, background: true)
        #expect(model.selection == b, "a background open leaves the foreground tab")
    }

    @Test func aBackgroundTabWithNothingOpenStaysBehind() async {
        let model = await folder.model()
        model.openInNewTab(a, background: true)
        #expect(model.tabs == [a] && model.selection == nil)
    }

    @Test func closingTheForegroundTabShowsTheNextOrElseThePrevious() async {
        let model = await model(tabs: [a, b, c], front: 1)
        model.closeTab(at: 1)
        #expect(model.tabs == [a, c] && model.selection == c && model.frontTab == 1)
        model.closeTab(at: 1)
        #expect(model.tabs == [a] && model.selection == a && model.frontTab == 0)
        model.closeTab(at: 0)
        #expect(model.tabs.isEmpty && model.selection == nil && model.frontTab == nil)
    }

    @Test func closingABackgroundTabLeavesTheForegroundOne() async {
        let model = await model(tabs: [a, b, c], front: 2)
        model.closeTab(at: 0)
        #expect(model.tabs == [b, c] && model.selection == c && model.frontTab == 1)
    }

    @Test func commandWClosesTheForegroundTabUntilTheLastOne() async {
        let model = await model(tabs: [a, b], front: 1)
        #expect(model.closeForegroundTab())
        #expect(model.tabs == [a] && model.selection == a)
        #expect(!model.closeForegroundTab(), "the last tab leaves it to the window")
        #expect(model.tabs == [a])
    }

    @Test func steppingTabsWrapsAtTheEnds() async {
        let model = await model(tabs: [a, b, c], front: 0)
        model.stepTab(by: -1)
        #expect(model.selection == c)
        model.stepTab(by: 1)
        #expect(model.selection == a)
        model.stepTab(by: 1)
        #expect(model.selection == b && model.frontTab == 1)
    }

    @Test func tabsAreRestoredOnRelaunch() async {
        let model = await model(tabs: [a, b, c], front: 1)
        model.closeTab(at: 2)
        let relaunched = await folder.model()
        #expect(relaunched.tabs == [a, b] && relaunched.selection == b && relaunched.frontTab == 1)
    }

    @Test func aTabWhoseFileIsGoneClosesAndStaysClosedOnRelaunch() async throws {
        let model = await model(tabs: [a, b, c], front: 0)
        try FileManager.default.removeItem(at: folder.url.appending(path: b))
        await model.refresh()
        #expect(model.tabs == [a, c] && model.selection == a && model.frontTab == 0)
        try FileManager.default.removeItem(at: folder.url.appending(path: c))
        let relaunched = await folder.model()
        #expect(relaunched.tabs == [a])
    }

    @Test func aTrashedForegroundFileLeavesItsTab() async {
        let model = await model(tabs: [a, b], front: 1)
        await model.moveToTrash([b])
        #expect(!model.tabs.contains(b))
        #expect(model.selection.map { model.tabs.contains($0) } ?? true)
    }

    @Test func aRenamedFileKeepsItsTab() async {
        let model = await model(tabs: [a, b], front: 0)
        await model.rename(b, to: "Bee")
        #expect(model.tabs == [a, "tasks/Bee.md"] && model.selection == a)
        await model.rename(a, to: "Ay")
        #expect(model.tabs == ["tasks/Ay.md", "tasks/Bee.md"] && model.selection == "tasks/Ay.md")
    }
}
