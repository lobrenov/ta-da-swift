import Foundation

/// The result of a write that moved files: the new path, the files whose links were rewritten as they now are, and the
/// files whose links couldn't be rewritten.
public typealias Relinked = (path: String, relinked: [Item], failed: [String])

/// Notes' folders, moving notes, and converting a note to a task, project or area. Body links written with a moved
/// file's or folder's path (`[[Meetings/Ark]]`) follow it; links by title alone follow only a title that changed.
extension Vault {
    /// Creates the folder `<parent>/<name>` (`parent` `""` for the top level), numbering the name if the parent holds it.
    /// Returns its path.
    public func createFolder(named name: String, in parent: String) throws -> String {
        let path = Self.join(parent, FileNaming.folderName(for: name, existing: filenames(in: parent)))
        try FileManager.default.createDirectory(at: root.appending(path: path, directoryHint: .isDirectory),
                                                withIntermediateDirectories: true)
        return path
    }

    /// Renames a folder in place, numbering the name if the parent holds it, and rewrites links written with its path.
    /// Returns the folder's new path (unchanged if the name is the same).
    public func renameFolder(_ path: String, to name: String, index: VaultIndex) throws -> Relinked {
        let parent = Self.folder(of: path), current = String(path.split(separator: "/").last ?? "")
        let name = FileNaming.folderName(for: name, existing: filenames(in: parent).subtracting([current]))
        guard name != current else { return (path, [], []) }
        let newPath = Self.join(parent, name)
        try CoordinatedFileIO.move(folderURL(path), to: folderURL(newPath))
        let moved = { (file: String) in file.hasPrefix(path + "/") ? newPath + file.dropFirst(path.count) : file }
        let (relinked, failed) = rewriteLinks(in: index, moved: moved) { target in
            target.range(of: path + "/", options: [.anchored, .caseInsensitive]).map { newPath + "/" + target[$0.upperBound...] }
        }
        return (newPath, relinked, failed)
    }

    /// Moves a folder whole to the same path inside `.trash/`, merging it into a folder already there (as when one of its
    /// notes was trashed before) and numbering the files whose names are taken. A folder that holds nothing is removed
    /// instead. Returns its path in `.trash/`.
    public func trashFolder(_ path: String) throws -> String {
        let trashed = Self.join(Self.trashFolder, path)
        if (try? CoordinatedFileIO.removeEmptyFolder(folderURL(path))) == nil {
            try merge(path, into: trashed)
        }
        return trashed
    }

    /// Moves the folder `source` to `destination`, or, when that's taken, moves its contents in, folder by folder.
    private func merge(_ source: String, into destination: String) throws {
        let manager = FileManager.default
        guard folderExists(destination) else {
            try manager.createDirectory(at: folderURL(Self.folder(of: destination)), withIntermediateDirectories: true)
            return try CoordinatedFileIO.move(folderURL(source), to: folderURL(destination))
        }
        for name in try manager.contentsOfDirectory(atPath: folderURL(source).path(percentEncoded: false)) {
            let child = Self.join(source, name)
            if folderExists(child) {
                try merge(child, into: Self.join(destination, name))
            } else {
                _ = try moveFile(child, into: destination)
            }
        }
        try CoordinatedFileIO.removeEmptyFolder(folderURL(source))
    }

    func folderURL(_ path: String) -> URL {
        root.appending(path: path, directoryHint: .isDirectory)
    }

    /// Moves a note into `folder` (`""` for the top level), numbering its name if it's taken there, and rewrites links
    /// to it. Returns its new path.
    public func moveNote(_ path: String, to folder: String, index: VaultIndex) throws -> Relinked {
        guard folder != Self.folder(of: path) else { return (path, [], []) }
        return try move(path, into: folder, index: index)
    }

    /// Converts a note to a task, project or area, or a task to a project or note: splices the keys in
    /// (`NoteConversion.text`) or out (`NoteConversion.noteText`), then moves the file to `tasks/`, `projects/`,
    /// `areas/` or, for a note, the top level, numbering a name that's taken there or, for a project, by another project,
    /// logged or not; links to it follow. When the move fails, the file's text is put back. Returns its new path.
    public func convert(_ path: String, to kind: Item.Kind, status: Status = .notStarted, parent: Parent? = nil,
                        index: VaultIndex, today: LocalDate) throws -> Relinked {
        let source = index[path]?.properties.kind
        guard source == .note && kind != .note || source == .task && (kind == .project || kind == .note) else { return (path, [], []) }
        var original = ""
        _ = try update(path) { text in
            original = text
            return kind == .note ? NoteConversion.noteText(text)
                : NoteConversion.text(text, to: kind, status: status, parent: parent, today: today)
        }
        let folder = switch kind {
        case .area: Self.areaFolder
        case .project: Self.projectFolder
        case .task: Self.taskFolder
        case .note: ""
        }
        do {
            return try move(path, into: folder, taken: kind == .project ? index.projectFilenames() : [], index: index)
        } catch {
            _ = try? CoordinatedFileIO.update(url(for: path)) { _ in original }
            throw error
        }
    }

    /// Makes each subtask in a project's body a task under it (`SubtaskExtraction.extractAll`); once they're all made,
    /// their lines leave the project's file. When one can't be made, or the lines can't be removed, the tasks made so far
    /// are deleted and the lines all stay. Returns the tasks' paths.
    @discardableResult
    public func extractSubtasks(ofProject path: String, today: LocalDate) throws -> [String] {
        try extractSubtasks(ofProject: path) { extract in
            try create(SubtaskExtraction.taskText(extract, project: Item.title(ofPath: path), today: today),
                       in: Self.taskFolder, title: extract.title)
        }
    }

    /// `extractSubtasks(ofProject:today:)`, making each task with `make`. Only the lines of the subtasks it read leave
    /// the file, so a subtask written or changed there meanwhile stays.
    func extractSubtasks(ofProject path: String, make: (SubtaskExtraction.Extract) throws -> String) throws -> [String] {
        let extracts = SubtaskExtraction.extractAll(from: FrontmatterSplitter.split(try read(path)).body).extracts
        guard !extracts.isEmpty else { return [] }
        var tasks: [String] = []
        do {
            for extract in extracts { tasks.append(try make(extract)) }
            _ = try update(path) { text in
                let split = FrontmatterSplitter.split(text)
                var body = split.body as NSString, pending = extracts, location = 0
                while location < body.length {
                    guard let extract = SubtaskExtraction.extract(lineAt: location, in: body as String) else {
                        location = NSMaxRange(body.lineRange(for: NSRange(location: location, length: 0)))
                        continue
                    }
                    if let match = pending.firstIndex(where: { Self.isSame($0, extract) }) {
                        pending.remove(at: match)
                        body = body.replacingCharacters(in: extract.range, with: "") as NSString
                    } else {
                        location = NSMaxRange(extract.range)
                    }
                }
                return split.block + (body as String)
            }
        } catch {
            for task in tasks { try? FileManager.default.removeItem(at: url(for: task)) }
            throw error
        }
        return tasks
    }

    /// Whether two extracts are the same subtask, wherever they are in the file.
    private static func isSame(_ a: SubtaskExtraction.Extract, _ b: SubtaskExtraction.Extract) -> Bool {
        a.title == b.title && a.status == b.status && a.body == b.body && a.due == b.due && a.parent == b.parent
    }

    /// Moves a file and points the links to it at its new path, and at its new title if that changed and its old title
    /// found it.
    private func move(_ path: String, into folder: String, taken: Set<String> = [], index: VaultIndex) throws -> Relinked {
        let newPath = try moveFile(path, into: folder, taken: taken)
        let (old, new) = (Self.bare(path), Self.bare(newPath))
        let oldTitle = Item.title(ofPath: path), newTitle = Item.title(ofPath: newPath)
        let titleFollows = oldTitle != newTitle && index.items(titled: oldTitle).first?.path == path
        let (relinked, failed) = rewriteLinks(in: index, moved: { $0 == path ? newPath : $0 }) { target in
            let ext = target.lowercased().hasSuffix(".md") ? String(target.suffix(3)) : ""
            let bare = target.dropLast(ext.count)
            if bare.contains("/") {
                return bare.compare(old, options: .caseInsensitive) == .orderedSame ? new + ext : nil
            }
            return titleFollows && bare.compare(oldTitle, options: .caseInsensitive) == .orderedSame ? newTitle + ext : nil
        }
        return (newPath, relinked, failed)
    }

    /// Rewrites the body links that `transform` gives a new target, in every file in `index` that has one; `moved` gives
    /// a file's path now. A file that can't be rewritten doesn't stop the rest.
    private func rewriteLinks(in index: VaultIndex, moved: (String) -> String,
                              _ transform: (Substring) -> String?) -> (relinked: [Item], failed: [String]) {
        var relinked: [Item] = [], failed: [String] = []
        for item in index.items.values.sorted(by: { $0.path < $1.path })
        where item.links.contains(where: { transform(Substring($0.target)) != nil }) {
            let path = moved(item.path)
            do {
                if let item = try update(path, { Self.rewriteLinkTargets(in: $0, transform) }) { relinked.append(item) }
            } catch {
                failed.append(path)
            }
        }
        return (relinked, failed)
    }

    /// Replaces the target of each `[[ ]]` link in the body that `transform` gives a new one, keeping its heading and
    /// alias. Embeds, links in code and the frontmatter are untouched.
    static func rewriteLinkTargets(in text: String, _ transform: (Substring) -> String?) -> String {
        let split = FrontmatterSplitter.split(text)
        let body = split.body
        var result = split.block, copied = body.startIndex
        for (range, _) in BodyScanner.linkTargets(in: body) {
            guard let target = transform(body[range]) else { continue }
            result += body[copied..<range.lowerBound] + target
            copied = range.upperBound
        }
        return result + body[copied...]
    }

    /// A path without `.md`.
    private static func bare(_ path: String) -> String {
        path.lowercased().hasSuffix(".md") ? String(path.dropLast(3)) : path
    }
}
