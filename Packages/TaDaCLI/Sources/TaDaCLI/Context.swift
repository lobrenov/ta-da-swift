import Foundation
import TaDaCore

/// What a command runs with: the options, the environment and today. The folder is found and read on request.
struct Context {
    let options: GlobalOptions
    let environment: Environment
    let today: LocalDate

    init(options: GlobalOptions, environment: Environment) throws {
        self.options = options
        self.environment = environment
        if let text = options.today {
            guard let date = LocalDate(text) else { throw CLIError(.invalidArgument, "--today isn't a YYYY-MM-DD date: \(text)") }
            today = date
        } else {
            today = LocalDate(Date())
        }
    }

    /// The folder list, `~/.config/ta-da/vaults`.
    var folderList: FolderList { FolderList(home: environment.home) }

    /// The folder: `--vault` (a path, or a listed name), `TADA_VAULT`, the nearest parent of the working directory with a
    /// top-level `Ta Da/`, or the list's first folder. `source` says which.
    func folder() throws -> (url: URL, source: String) {
        if let named = options.vault {
            if FolderList.isTaDaFolder(named) { return (URL(filePath: named).standardized, "flag") }
            guard let entry = folderList.entry(named: named) else {
                throw CLIError(.noVault, "No Ta Da folder named or at \(named)", hint: "tada vaults lists the folders by name.")
            }
            guard FolderList.isTaDaFolder(entry.path) else { throw CLIError(.noVault, "\(entry.path) has no Ta Da/ folder") }
            return (URL(filePath: entry.path).standardized, "flag")
        }
        if let path = environment.variables["TADA_VAULT"], !path.isEmpty {
            guard FolderList.isTaDaFolder(path) else { throw CLIError(.noVault, "TADA_VAULT \(path) has no Ta Da/ folder") }
            return (URL(filePath: path).standardized, "env")
        }
        var directory = URL(filePath: environment.workingDirectory).standardized
        while true {
            if FolderList.isTaDaFolder(directory.path) { return (directory, "directory") }
            let parent = directory.deletingLastPathComponent()
            if parent.path == directory.path { break }
            directory = parent
        }
        if let first = folderList.entries.first {
            guard FolderList.isTaDaFolder(first.path) else { throw CLIError(.noVault, "\(first.path) has no Ta Da/ folder") }
            return (URL(filePath: first.path).standardized, "list")
        }
        throw CLIError(.noVault, "No Ta Da folder above \(environment.workingDirectory), and no folder in \(folderList.url.path)",
                       hint: "Pass --vault, set TADA_VAULT, or list folders in \(folderList.url.path).")
    }

    /// The folder read into an index, as the app reads it.
    func load() async throws -> Loaded {
        let (url, source) = try folder()
        let vault = Vault(root: url)
        let items = await vault.load(vault.markdownPaths()).items
        return Loaded(vault: vault, source: source, index: VaultIndex(items))
    }

    /// The first `--limit` of `rows`, and whether that cut any.
    func limited<T>(_ rows: [T]) -> (rows: [T], truncated: Bool) {
        guard let limit = options.limit, limit >= 0, rows.count > limit else { return (rows, false) }
        return (Array(rows.prefix(limit)), true)
    }
}

/// A read folder.
struct Loaded {
    let vault: Vault
    let source: String
    let index: VaultIndex

    var path: String { vault.root.path }

    /// The file named by `reference`: a path in the folder (with or without `.md`) when it has a `/` or ends in `.md`,
    /// else a title (ignoring case). A title that more than one file has is `AMBIGUOUS`.
    func item(_ reference: String) throws -> Item {
        if reference.contains("/") || reference.hasSuffix(".md") {
            if let item = index[reference] ?? index[reference + ".md"] { return item }
            throw CLIError(.notFound, "No file is at “\(reference)”")
        }
        let matches = index.items(titled: reference)
        switch matches.count {
        case 0: throw CLIError(.notFound, "No file is called “\(reference)”")
        case 1: return matches[0]
        default:
            throw CLIError(.ambiguous, "More than one file is called “\(reference)”: " + matches.map(\.path).joined(separator: ", "),
                           hint: "Name the file by its path.")
        }
    }

    /// The file's text and its revision: `sha256:` and the hex digest of the text's UTF-8, as tada reads and writes it.
    func read(_ item: Item) throws -> (text: String, revision: String) {
        let text = try vault.read(item.path)
        return (text, TaDaCLI.revision(of: text))
    }

    func revision(ofPath path: String) throws -> String {
        TaDaCLI.revision(of: try vault.read(path))
    }
}

/// `~/.config/ta-da/vaults`: one folder path per line, then optionally a tab and its name (else its last path component).
/// `#` starts a comment. The first folder is the default.
struct FolderList {
    let url: URL

    init(home: String) {
        url = URL(filePath: home).appending(path: ".config/ta-da/vaults")
    }

    var entries: [(path: String, name: String)] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
            let parts = line.split(separator: "\t", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let path = parts[0], name = parts.count > 1 && !parts[1].isEmpty ? parts[1] : URL(filePath: path).lastPathComponent
            return (path, name)
        }
    }

    func entry(named name: String) -> (path: String, name: String)? {
        entries.first { $0.name.lowercased() == name.lowercased() }
    }

    static func isTaDaFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: URL(filePath: path).appending(path: Vault.home).path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}
