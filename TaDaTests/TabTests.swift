import AppKit
import Foundation
import Testing
@testable import TaDa

@MainActor @Suite(.serialized)
struct TabTests {
    let folder: TestFolder
    static let task = "---\ntype: task\n---\n"
    let a = "tasks/A.md", b = "tasks/B.md", c = "tasks/C.md"

    init() throws {
        folder = try TestFolder(["tasks/A.md": Self.task, "tasks/B.md": Self.task, "tasks/C.md": Self.task,
                                 "tasks/D.md": Self.task, "tasks/E.md": Self.task])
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

    @Test func backgroundTabsOpenInTheOrderTheyWereOpened() async {
        let model = await model(tabs: [a, b], front: 0)
        model.openInNewTab(c, background: true)
        model.openInNewTab("tasks/D.md", background: true)
        #expect(model.tabs == [a, c, "tasks/D.md", b] && model.selection == a)
        model.selection = b
        model.openInNewTab("tasks/E.md", background: true)
        #expect(model.tabs == [a, c, "tasks/D.md", b, "tasks/E.md"], "a new foreground tab starts again after itself")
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

    @Test func commandWClosesTheForegroundTabUntilThereIsNone() async {
        let model = await model(tabs: [a, b], front: 1)
        #expect(model.closeForegroundTab())
        #expect(model.tabs == [a] && model.selection == a)
        #expect(model.closeForegroundTab())
        #expect(model.tabs.isEmpty && model.selection == nil)
        #expect(!model.closeForegroundTab(), "with no tab it leaves it to the window")
    }

    @Test func closeAllTabsLeavesNone() async {
        let model = await model(tabs: [a, b, c], front: 1)
        model.closeAllTabs()
        #expect(model.tabs.isEmpty && model.selection == nil && model.frontTab == nil)
        model.selection = b
        #expect(model.tabs == [b] && model.frontTab == 0, "a plain open takes a new tab")
    }

    @Test func closingABackgroundTabLeavesTheForegroundOne() async {
        let model = await model(tabs: [a, b, c], front: 2)
        model.closeTab(at: 0)
        #expect(model.tabs == [b, c] && model.selection == c && model.frontTab == 1)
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

    @Test func movingATabKeepsTheForegroundTabAndIsRestoredOnRelaunch() async {
        let model = await model(tabs: [a, b, c], front: 1)
        model.moveTab(from: 2, to: 0)
        #expect(model.tabs == [c, a, b] && model.selection == b && model.frontTab == 2)
        model.moveTab(from: 2, to: 1)
        #expect(model.tabs == [c, b, a] && model.selection == b && model.frontTab == 1)
        let relaunched = await folder.model()
        #expect(relaunched.tabs == [c, b, a] && relaunched.frontTab == 1)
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

/// What each click opens.
@MainActor @Suite(.serialized)
struct TabClickTests {
    let folder: TestFolder
    let a = "tasks/A.md", b = "tasks/B.md", c = "tasks/C.md"

    init() throws {
        folder = try TestFolder(["tasks/A.md": TabTests.task, "tasks/B.md": TabTests.task, "tasks/C.md": TabTests.task,
                                 "projects/P.md": "---\ntype: project\n---\n"])
    }

    private func model() async -> AppModel {
        let model = await folder.model()
        model.show(.loose)
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: [a, b, c], allowsMultipleSelection: true)
        return model
    }

    @Test func aPlainClickOpensInTheForegroundTab() async {
        let model = await model()
        model.click(a, modifiers: [])
        model.click(b, modifiers: [])
        #expect(model.tabs == [b] && model.selection == b)
    }

    @Test func commandClickOpensABackgroundTabAndShiftCommandClickAForegroundOne() async {
        let model = await model()
        model.click(a, modifiers: [])
        model.click(b, modifiers: .command)
        #expect(model.tabs == [a, b] && model.selection == a && model.multiSelection.isEmpty, "no longer adds to the picked rows")
        model.click(c, modifiers: [.command, .shift])
        #expect(model.tabs == [a, c, b] && model.selection == c)
    }

    @Test func shiftClickAndCommandAStillPickSeveral() async {
        let model = await model()
        model.click(a, modifiers: [])
        model.click(c, modifiers: .shift)
        #expect(model.multiSelection == [a, b, c] && model.selection == nil)
        #expect(model.tabs == [a], "picking leaves the tabs")
        model.click(b, modifiers: [])
        model.pickAllInList()
        #expect(model.multiSelection == [a, b, c])
        model.click(c, modifiers: [])
        #expect(model.tabs == [c] && model.selection == c, "a plain click after picking fills the foreground tab")
    }

    @Test func commandClickInTrashStillAddsARow() async {
        let model = await model()
        await model.moveToTrash([a, b])
        model.show(.trash)
        model.arrowKeyList = AppModel.ArrowKeyList(id: UUID(), paths: [".trash/A.md", ".trash/B.md"], allowsMultipleSelection: true)
        model.click(".trash/A.md", modifiers: [])
        model.click(".trash/B.md", modifiers: .command)
        #expect(model.trashSelection == [".trash/A.md", ".trash/B.md"] && model.tabs.isEmpty)
    }

    @Test func commandClickingAProjectOpensItsFileInATab() async {
        let model = await model()
        model.click(a, modifiers: [])
        #expect(model.opensInTab("projects/P.md", modifiers: .command))
        #expect(model.tabs == [a, "projects/P.md"] && model.domain == .loose && model.selection == a)
        #expect(!model.opensInTab("projects/P.md", modifiers: []), "a plain click shows its page")
    }

    @Test func thePlusOpensTheQuickSwitchersPickInANewTab() async {
        let model = await model()
        model.click(a, modifiers: [])
        model.showQuickSwitcher(inNewTab: true)
        model.openFromQuickSwitcher(b)
        #expect(model.tabs == [a, b] && model.selection == b)
        model.showQuickSwitcher(inNewTab: false)
        model.openFromQuickSwitcher(c)
        #expect(model.tabs == [a, c] && model.selection == c, "⌘O opens in the foreground tab")
    }

    @Test func aNewTaskFromThePlusOpensInANewTab() async {
        let model = await model()
        model.click(a, modifiers: [])
        await model.newTask(titled: "Fresh", inNewTab: true)
        #expect(model.tabs.count == 2 && model.tabs[0] == a && model.selection == model.tabs[1])
    }

    @Test func theFileMenuOpensInANewTab() async {
        let model = await model()
        model.click(a, modifiers: [])
        let actions = FileMenuAction.actions(for: b, model: model)
        actions.first { $0.title == "New Background Tab" }?.run()
        #expect(model.tabs == [a, b] && model.selection == a)
        FileMenuAction.actions(for: c, model: model).first { $0.title == "New Tab" }?.run()
        #expect(model.tabs == [a, c, b] && model.selection == c)
    }
}
