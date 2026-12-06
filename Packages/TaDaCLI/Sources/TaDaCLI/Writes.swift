import ArgumentParser
import CryptoKit
import Foundation
import TaDaCore

/// The options every write takes.
struct WriteOptions: ParsableArguments {
    @Option(help: "The file's revision, from show or the last write. A different one is a CONFLICT and nothing is written.")
    var revision: String?

    @Flag(help: "Print the files it would write and move, with a diff for each, and write nothing.")
    var dryRun = false
}

/// A command that writes files.
protocol WriteCommand: TadaCommand {
    var write: WriteOptions { get }
}

/// A write's changes, made in memory first, then written together: edited files, new files and logged files to put back.
/// Each file is read once; its revision, its edits and the check before writing all use that text.
struct Edits {
    let loaded: Loaded
    let options: WriteOptions
    let today: LocalDate
    /// Each edited file's text as read and as it will be, in the order first read.
    private var texts: [(path: String, before: String, after: String)] = []
    private var created: [(folder: String, title: String, text: String)] = []
    /// The file `--revision` names.
    private var revisionPath: String?
    /// Logged files to put back after the edits are written, as `Vault.unlog` does.
    var unlog: [String] = []
    /// Runs before each file is written (tests use it to change a file mid-write).
    var willWrite: (String) throws -> Void = { _ in }

    init(_ loaded: Loaded, _ options: WriteOptions, today: LocalDate) {
        self.loaded = loaded
        self.options = options
        self.today = today
    }

    /// With `--revision`, checks that `items` is one file and reads it, so a stale revision is a `CONFLICT` even when
    /// nothing would be written.
    mutating func checkRevision(_ items: [Item]) throws {
        guard options.revision != nil else { return }
        guard items.count == 1 else { throw CLIError(.invalidArgument, "--revision is for a command that names one file") }
        revisionPath = items[0].path
        _ = try text(of: items[0].path)
    }

    /// The file's text as this write has it: read on first use (checked against `--revision`), then as edited.
    mutating func text(of path: String) throws -> String {
        if let file = texts.first(where: { $0.path == path }) { return file.after }
        let text = try loaded.vault.read(path)
        if path == revisionPath, let revision = options.revision {
            let current = TaDaCLI.revision(of: text)
            guard current == revision else {
                throw CLIError(.conflict, "“\(Item.title(ofPath: path))” has changed since revision \(revision)",
                               hint: "Read it again with tada show.", currentRevision: current)
            }
        }
        texts.append((path, text, text))
        return text
    }

    /// Changes the text of the file at `path`, as already edited in this write.
    mutating func edit(_ path: String, _ transform: (String) throws -> String) throws {
        let edited = try transform(try text(of: path))
        texts[texts.firstIndex { $0.path == path }!].after = edited
    }

    mutating func create(_ text: String, in folder: String, title: String) {
        created.append((folder, title, text))
    }

    /// Writes the changes, or with `--dry-run` describes them. When a file changed since it was read, the files already
    /// written are put back and nothing is written.
    func commit() throws -> Output {
        let vault = loaded.vault
        let changed = texts.filter { $0.before != $0.after }
        let unlog = unlog.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        if options.dryRun {
            var taken: [String: Set<String>] = [:]
            let diffs = changed.map { (path: $0.path, diff: unifiedDiff($0.before, $0.after, path: $0.path)) }
                + created.map { file in
                    let name = FileNaming.filename(for: file.title, existing: taken[file.folder] ?? vault.filenames(in: file.folder))
                    taken[file.folder, default: vault.filenames(in: file.folder)].insert(name)
                    let path = Vault.join(file.folder, name)
                    return (path: path, diff: unifiedDiff("", file.text, path: path, isNew: true))
                }
            let moved = vault.unlogMoves(unlog, index: loaded.index)
            return Output(data: ["dryRun": true, "written": diffs.map { ["path": $0.path, "diff": $0.diff] }, "moved": moved],
                          text: diffs.isEmpty && moved.isEmpty ? "nothing to write"
                              : (diffs.map(\.diff) + moved.sorted { $0.key < $1.key }.map { "move \($0.key) → \($0.value)" })
                                  .joined(separator: "\n"),
                          vault: loaded.path)
        }
        for file in changed {
            let current = try vault.read(file.path)
            guard current == file.before else { throw changedConflict(file.path, current, kept: []) }
        }
        var revisions: [String: String] = [:]
        var written: [String] = []
        for file in changed {
            try willWrite(file.path)
            if let current = try vault.write(file.after, to: file.path, ifUnchangedFrom: file.before) {
                let kept = changed.filter { written.contains($0.path) }.filter { file in
                    do {
                        return try vault.write(file.before, to: file.path, ifUnchangedFrom: file.after) != nil
                    } catch {
                        return true
                    }
                }.map(\.path)
                throw changedConflict(file.path, current, kept: kept)
            }
            written.append(file.path)
            revisions[file.path] = revision(of: file.after)
        }
        for file in created {
            let path = try vault.create(file.text, in: file.folder, title: file.title)
            written.append(path)
            revisions[path] = revision(of: file.text)
        }
        var moved: [String: String] = [:]
        if !unlog.isEmpty {
            do {
                moved = try vault.unlog(unlog, index: loaded.index, today: today)
            } catch {
                throw CLIError(.runtime, "Wrote \(written.isEmpty ? "nothing" : written.joined(separator: ", ")), but couldn't put back "
                               + unlog.joined(separator: ", ") + ": \(error.localizedDescription)")
            }
        }
        var paths = written.map { moved[$0] ?? $0 }
        for new in moved.values.sorted() where !paths.contains(new) { paths.append(new) }
        let movedPaths = Set(moved.values)
        // A moved file is read back: putting it back can set its status and relink it.
        let rows = try paths.map { (path: $0, revision: movedPaths.contains($0) ? try loaded.revision(ofPath: $0) : revisions[$0]!) }
        return Output(data: ["written": rows.map { ["path": $0.path, "revision": $0.revision] }, "moved": moved],
                      text: rows.isEmpty && moved.isEmpty ? "nothing to write"
                          : (rows.map { "wrote \($0.path) \($0.revision)" } + moved.sorted { $0.key < $1.key }.map { "moved \($0.key) → \($0.value)" })
                              .joined(separator: "\n"),
                      vault: loaded.path)
    }

    /// A `CONFLICT` for a file that changed while writing. `kept` are files already written that couldn't be put back.
    private func changedConflict(_ path: String, _ current: String, kept: [String]) -> CLIError {
        CLIError(.conflict, "“\(Item.title(ofPath: path))” changed while tada was writing it; "
                 + (kept.isEmpty ? "nothing was written" : "these stay written: " + kept.joined(separator: ", ")),
                 hint: "Read it again with tada show.", currentRevision: revision(of: current))
    }
}

/// `sha256:` and the hex digest of `text`'s UTF-8.
func revision(of text: String) -> String {
    "sha256:" + SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

/// A text's lines split on `\n` bytes, each without its `\n` (a `\r` stays). No empty line after a final `\n`.
private func lines(_ text: String) -> [Substring] {
    var lines: [Substring] = []
    let utf8 = text.utf8
    var start = utf8.startIndex
    while start < utf8.endIndex {
        let newline = utf8[start...].firstIndex(of: UInt8(ascii: "\n"))
        lines.append(text[start..<(newline ?? utf8.endIndex)])
        start = newline.map { utf8.index(after: $0) } ?? utf8.endIndex
    }
    return lines
}

/// A unified diff of one change: the changed lines between the common first and last lines, with up to three lines of
/// context. Lines are shown without a `\r`.
func unifiedDiff(_ before: String, _ after: String, path: String, isNew: Bool = false) -> String {
    let old = lines(before), new = lines(after)
    var prefix = 0
    while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
    var suffix = 0
    while suffix < old.count - prefix, suffix < new.count - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
    let start = max(0, prefix - 3)
    let oldEnd = min(old.count, old.count - suffix + 3), newEnd = min(new.count, new.count - suffix + 3)
    func range(_ count: Int) -> String { "\(count == 0 ? start : start + 1),\(count)" }
    func shown(_ line: Substring) -> String {
        String(line.utf8.last == UInt8(ascii: "\r") ? String(decoding: line.utf8.dropLast(), as: UTF8.self) : String(line))
    }
    var out = [isNew ? "--- /dev/null" : "--- a/\(path)", "+++ b/\(path)",
               "@@ -\(range(oldEnd - start)) +\(range(newEnd - start)) @@"]
    out += old[start..<prefix].map { " " + shown($0) }
    let removedLines = Array(old[prefix..<(old.count - suffix)]), insertedLines = Array(new[prefix..<(new.count - suffix)])
    var removed = Set<Int>(), inserted = Set<Int>()
    for change in insertedLines.difference(from: removedLines) {
        switch change {
        case let .remove(offset, _, _): removed.insert(offset)
        case let .insert(offset, _, _): inserted.insert(offset)
        }
    }
    var i = 0, j = 0
    while i < removedLines.count || j < insertedLines.count {
        if i < removedLines.count, removed.contains(i) {
            out.append("-" + shown(removedLines[i])); i += 1
        } else if j < insertedLines.count, inserted.contains(j) {
            out.append("+" + shown(insertedLines[j])); j += 1
        } else {
            out.append(" " + shown(removedLines[i])); i += 1; j += 1
        }
    }
    out += old[(old.count - suffix)..<oldEnd].map { " " + shown($0) }
    return out.joined(separator: "\n")
}
