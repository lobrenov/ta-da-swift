import Foundation
import TaDaCore
import Testing
@testable import TaDa

@MainActor
struct TaDaFolderTests {
    private func model(container folder: TestFolder?) -> AppModel {
        let model = AppModel(defaults: folder?.defaults ?? TestSettings())
        model.today = LocalDate("2026-10-03")!
        let url = folder?.url
        model.taDaContainer = { url }
        return model
    }

    @Test func theTaDaFolderMakesDocumentsOpensItAndRemembersIt() async throws {
        let container = try TestFolder([".keep": ""])
        let model = model(container: container)
        await model.useTaDaFolder()
        let documents = container.url.appending(path: "Documents").resolvingSymlinksInPath().path
        #expect(FileManager.default.fileExists(atPath: documents))
        #expect(model.state == .ready)
        #expect(model.vault?.root.resolvingSymlinksInPath().path == documents)
        #expect(model.vaults.map(\.path) == [documents])
    }

    @Test func anExistingTaDaFolderOpensAsItIs() async throws {
        let container = try TestFolder(["Documents/Ta Da/tasks/Pay rent.md": "---\ntype: task\nstatus: Not Started\n---\n"])
        let model = model(container: container)
        await model.useTaDaFolder()
        #expect(model.index["Ta Da/tasks/Pay rent.md"] != nil)
    }

    @Test func withoutAContainerNoFolderOpens() async {
        let model = model(container: nil)
        await model.useTaDaFolder()
        #expect(model.vault == nil)
        #expect(model.state == .failed("Sign in to iCloud to use the Ta Da folder."))
    }

    @Test func theTaDaFolderIsNamedTaDaInICloudDrive() throws {
        let container = try TestFolder(["Library/Mobile Documents/iCloud~com~lobrenov~TaDa/Documents/.keep": ""])
        let documents = container.url.appending(path: "Library/Mobile Documents/iCloud~com~lobrenov~TaDa/Documents")
        let remembered = RememberedVault(bookmark: try Vault.bookmark(for: documents), openPath: nil)
        #expect(remembered.name == "Ta Da")
        #expect(remembered.location == "iCloud Drive")
    }
}
