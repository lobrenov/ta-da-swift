// Shares waiting for the app: one JSON file per share in the App Group's `Inbox/`, written by the share extension and
// taken by `ShareIntake`. Also a share's title, the task it becomes, and where the extension saves it.
import Foundation
import TaDaCore

nonisolated struct ShareInbox: Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var title: String
        var url: String?
        var sharedAt: Date
    }

    /// Where `save` put a share.
    enum Saved: Equatable {
        case folder(String)
        case inbox
        case nowhere
    }

    /// The open folder's bookmark, in the group's defaults, while the iPhone app has one open.
    static let bookmarkKey = "vaultBookmark"
    /// The Darwin notification the extension posts after a share.
    static let notification = "com.lobrenov.TaDa.share"

    let directory: URL

    /// The App Group's inbox.
    static var group: ShareInbox? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.appGroup)
            .map { ShareInbox(directory: $0.appending(path: "Inbox", directoryHint: .isDirectory)) }
    }

    func write(_ entry: Entry) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(entry).write(to: directory.appending(path: "\(UUID().uuidString).json"), options: .atomic)
    }

    /// The entries, oldest first, with their files. A file that can't be read is left out.
    func entries() -> [(file: URL, entry: Entry)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files.filter { $0.pathExtension == "json" }
            .compactMap { file in (try? Data(contentsOf: file)).flatMap { try? decoder.decode(Entry.self, from: $0) }.map { (file, $0) } }
            .sorted { $0.entry.sharedAt < $1.entry.sharedAt }
    }

    func delete(_ file: URL) {
        try? FileManager.default.removeItem(at: file)
    }

    /// A shared page's title: the page title the sharing app gave, else the URL's host.
    static func title(page: String?, url: URL) -> String {
        let page = singleLine(page ?? "")
        return page.isEmpty ? (url.host() ?? "") : page
    }

    /// Shared text's title: the text with its line breaks as spaces.
    static func title(text: String) -> String {
        singleLine(text)
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// The task `entry` becomes, as Siri's Add Task writes it: the URL on its own line under the frontmatter.
    static func text(_ entry: Entry, today: LocalDate) -> String {
        var draft = QuickEntryDraft()
        draft.title = entry.title
        return draft.text(today: today) + (entry.url.map { $0 + "\n" } ?? "")
    }

    /// Writes `entry` as a task in Loose tasks and returns its path.
    static func addTask(_ entry: Entry, to vault: Vault, today: LocalDate) throws -> String {
        try vault.create(text(entry, today: today), in: Vault.taskFolder, title: entry.title)
    }

    /// Writes `entry` to the folder `bookmark` points at, else to `inbox`; never both.
    static func save(_ entry: Entry, bookmark: Data?, inbox: ShareInbox?, today: LocalDate) -> Saved {
        if let bookmark, let folder = try? Vault.resolve(bookmark).folder {
            let didStart = folder.startAccessingSecurityScopedResource()
            defer { if didStart { folder.stopAccessingSecurityScopedResource() } }
            if let path = try? addTask(entry, to: Vault(root: folder), today: today) { return .folder(path) }
        }
        guard let inbox, (try? inbox.write(entry)) != nil else { return .nowhere }
        return .inbox
    }

    static func post() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(notification as CFString), nil, nil, true)
    }
}
