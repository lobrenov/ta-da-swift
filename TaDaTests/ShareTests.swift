import Foundation
import TaDaCore
import Testing
@testable import TaDa

@MainActor
@Suite(.serialized) final class ShareTests {
    let inbox = ShareInbox(directory: FileManager.default.temporaryDirectory.appending(path: "TaDaInbox-\(UUID().uuidString)"))
    let today = LocalDate("2026-10-03")!
    let seed: KeyValuePairs<String, String> = ["Ta Da/tasks/Pay rent.md": "---\ntype: task\nstatus: Not Started\n---\n"]

    deinit {
        try? FileManager.default.removeItem(at: inbox.directory)
    }

    private func entry(_ title: String, _ url: String? = nil, at seconds: TimeInterval = 0) -> ShareInbox.Entry {
        ShareInbox.Entry(title: title, url: url, sharedAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds))
    }

    private func until(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aURLShareWritesItsTitleAndTheLinkInTheBody() throws {
        let folder = try TestFolder()
        let path = try ShareInbox.addTask(entry("Example Domain", "https://example.com"), to: Vault(root: folder.url), today: today)
        #expect(path == "Ta Da/tasks/Example Domain.md")
        #expect(try folder.read(path) ==
                "---\ntype: task\nstatus: Not Started\ncreatedDate: 2026-10-03\n---\nhttps://example.com\n")
    }

    @Test func aTextShareHasNoBody() throws {
        let folder = try TestFolder()
        let path = try ShareInbox.addTask(entry("Ring the plumber"), to: Vault(root: folder.url), today: today)
        #expect(try folder.read(path) == "---\ntype: task\nstatus: Not Started\ncreatedDate: 2026-10-03\n---\n")
    }

    @Test func aSecondShareOfTheSameTitleGetsTheNextFreeName() throws {
        let folder = try TestFolder()
        let vault = Vault(root: folder.url)
        _ = try ShareInbox.addTask(entry("Example Domain", "https://example.com"), to: vault, today: today)
        #expect(try ShareInbox.addTask(entry("Example Domain", "https://example.com"), to: vault, today: today)
                == "Ta Da/tasks/Example Domain 2.md")
    }

    @Test func aPageIsTitledByItsTitleOnOneLineElseByItsHost() {
        let url = URL(string: "https://example.com/page")!
        #expect(ShareInbox.title(page: " Example\nDomain ", url: url) == "Example Domain")
        #expect(ShareInbox.title(page: nil, url: url) == "example.com")
        #expect(ShareInbox.title(page: "  ", url: url) == "example.com")
        #expect(ShareInbox.title(text: "Ring\nthe plumber\r\n") == "Ring the plumber")
    }

    @Test func aShareGoesToTheBookmarkedFolderOnly() throws {
        let folder = try TestFolder(seed)
        let saved = ShareInbox.save(entry("Example Domain", "https://example.com"), bookmark: try Vault.bookmark(for: folder.url),
                                    inbox: inbox, today: today)
        #expect(saved == .folder("Ta Da/tasks/Example Domain.md"))
        #expect(inbox.entries().isEmpty)
    }

    @Test func withoutAFolderItCanReachAShareGoesToTheInboxOnly() throws {
        #expect(ShareInbox.save(entry("Ring the plumber"), bookmark: nil, inbox: inbox, today: today) == .inbox)
        #expect(ShareInbox.save(entry("Ring the plumber"), bookmark: Data("gone".utf8), inbox: inbox, today: today) == .inbox)
        #expect(inbox.entries().count == 2)
    }

    @Test func theInboxGivesEntriesOldestFirst() throws {
        try inbox.write(entry("Second", at: 2))
        try inbox.write(entry("First", at: 1))
        #expect(inbox.entries().map(\.entry.title) == ["First", "Second"])
    }

    @Test func intakeWritesEachEntryAsTheDirectWriteWouldOnceAndDeletesIt() async throws {
        let direct = try TestFolder()
        let directPath = try ShareInbox.addTask(entry("Example Domain", "https://example.com"), to: Vault(root: direct.url), today: today)
        let folder = try TestFolder(seed)
        let model = await folder.model(today: today)
        try inbox.write(entry("Example Domain", "https://example.com", at: 1))
        try inbox.write(entry("Ring the plumber", at: 2))
        let intake = ShareIntake(model: model, inbox: inbox, bookmarks: nil)
        async let first: Void = intake.intake()
        async let second: Void = intake.intake()
        _ = await (first, second)
        await intake.intake()
        #expect(try folder.read(directPath) == direct.read(directPath))
        #expect(model.index["Ta Da/tasks/Ring the plumber.md"] != nil)
        #expect(!FileManager.default.fileExists(atPath: folder.url.appending(path: "Ta Da/tasks/Example Domain 2.md").path))
        #expect(inbox.entries().isEmpty)
    }

    @Test func anEntryWhoseTaskIsntWrittenStays() async throws {
        let folder = try TestFolder(["Ta Da/tasks": "not a folder", "Note.md": "A note\n"])
        let model = await folder.model(today: today)
        #expect(model.state == .ready)
        try inbox.write(entry("Ring the plumber"))
        await ShareIntake(model: model, inbox: inbox, bookmarks: nil).intake()
        #expect(inbox.entries().count == 1)
    }

    @Test func withNoFolderEntriesWaitUntilOneOpens() async throws {
        let folder = try TestFolder(seed)
        let model = AppModel(defaults: folder.defaults)
        model.today = today
        try inbox.write(entry("Ring the plumber"))
        let intake = ShareIntake(model: model, inbox: inbox, bookmarks: nil)
        await intake.intake()
        #expect(inbox.entries().count == 1)
        intake.start()
        await model.choose(folder.url)
        await until { inbox.entries().isEmpty }
        #expect(inbox.entries().isEmpty)
        #expect(model.index["Ta Da/tasks/Ring the plumber.md"] != nil)
    }

    @Test func theGroupBookmarkFollowsTheOpenFolderAndIsRemovedWithoutOne() async throws {
        let bookmarks = TestSettings()
        bookmarks.set(Data("stale".utf8), forKey: ShareInbox.bookmarkKey)
        let first = try TestFolder(seed), second = try TestFolder(seed)
        let model = AppModel(defaults: first.defaults)
        let intake = ShareIntake(model: model, inbox: inbox, bookmarks: bookmarks)
        intake.start()
        #expect(bookmarks.data(forKey: ShareInbox.bookmarkKey) == nil)
        func bookmarked() -> String? {
            bookmarks.data(forKey: ShareInbox.bookmarkKey).flatMap { try? Vault.resolve($0).folder.resolvingSymlinksInPath().path }
        }
        await model.choose(first.url)
        await until { bookmarked() == first.url.resolvingSymlinksInPath().path }
        #expect(bookmarked() == first.url.resolvingSymlinksInPath().path)
        await model.choose(second.url)
        await until { bookmarked() == second.url.resolvingSymlinksInPath().path }
        #expect(bookmarked() == second.url.resolvingSymlinksInPath().path)
        await model.choose(FileManager.default.temporaryDirectory.appending(path: "Missing-\(UUID().uuidString)"))
        await until { bookmarks.data(forKey: ShareInbox.bookmarkKey) == nil }
        #expect(bookmarks.data(forKey: ShareInbox.bookmarkKey) == nil)
    }
}
