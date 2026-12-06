import MarkdownEngineSyntax
/// Changes one checkbox by replacing only the character between its brackets.
public enum ChecklistEditor {
    /// Nil when `marker` isn't in the reference set, or the text no longer has `box` where it was scanned.
    public static func setMarker(_ marker: Character, of box: Checkbox, in text: String) -> String? {
        guard Checkbox.State(marker: marker) != nil, let newByte = marker.asciiValue,
              let oldByte = box.marker.asciiValue else { return nil }
        var bytes = Array(text.utf8)
        var lineStart = 0
        for _ in 0..<box.lineIndex {
            guard let newline = bytes[lineStart...].firstIndex(of: UInt8(ascii: "\n")) else { return nil }
            lineStart = newline + 1
        }
        let i = lineStart + box.column
        guard box.column >= 1, i + 1 < bytes.count, bytes[i - 1] == UInt8(ascii: "["),
              bytes[i] == oldByte, bytes[i + 1] == UInt8(ascii: "]") else { return nil }
        bytes[i] = newByte
        return String(decoding: bytes, as: UTF8.self)
    }

    /// A click completes an open box (`[x]`) and reopens a done or cancelled one (`[ ]`).
    /// Nil for icon-only boxes, which ignore clicks, and for stale boxes.
    public static func click(_ box: Checkbox, in text: String) -> String? {
        TaskMarker.toggled(box.marker).flatMap { setMarker($0, of: box, in: text) }
    }

    /// `text` with `lines` added after `box` and the lines indented under it, each with the box's indent and quote, or
    /// else at the end. They take the file's line ending. Every other byte is kept.
    public static func insert(_ lines: [String], after box: Checkbox?, in text: String) -> String {
        var file = Lines(text)
        let ending = file.ending
        var at = file.lines.count
        var prefix = ""
        if let box, box.lineIndex < file.lines.count {
            let line = Lines.content(file.lines[box.lineIndex])
            prefix = String(line.prefix { $0 == " " || $0 == "\t" || $0 == ">" })
            let depth = prefix.count { $0 == ">" }
            let indent = SubtaskExtraction.indentColumns(String(unquoted(line, depth: depth) ?? line))
            at = box.lineIndex + 1
            var next = at
            while next < file.lines.count {
                let content = Lines.content(file.lines[next])
                if content.allSatisfy(\.isWhitespace) {
                    next += 1
                } else if let child = unquoted(content, depth: depth), child.allSatisfy(\.isWhitespace) {
                    next += 1
                } else if let child = unquoted(content, depth: depth), SubtaskExtraction.indentColumns(String(child)) > indent {
                    next += 1
                    at = next
                } else {
                    break
                }
            }
        }
        if at > 0, file.lines[at - 1].utf8.last != UInt8(ascii: "\n") { file.lines[at - 1] += ending }
        file.lines.insert(contentsOf: lines.map { Substring(prefix + $0 + ending) }, at: at)
        return file.text
    }

    /// `line` less `depth` quote markers (`>`, the spaces before it and one after); nil when it has fewer.
    private static func unquoted(_ line: Substring, depth: Int) -> Substring? {
        var rest = line
        for _ in 0..<depth {
            let trimmed = rest.drop { $0 == " " || $0 == "\t" }
            guard trimmed.first == ">" else { return nil }
            rest = trimmed.dropFirst()
            if rest.first == " " { rest = rest.dropFirst() }
        }
        return rest
    }
}
