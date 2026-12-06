import Testing
@testable import TaDaCore

private let text = "---\ntype: task\n---\nÜber 🙂\n\n- [ ] Open\n  - [x] Done\n> - [-] Cancelled\n1. [?] Icon\n"

private func boxes(_ text: String) -> [Checkbox] { Item(parsing: text, path: "t.md")!.checkboxes }

@Test func clickCompletesAndReopens() throws {
    let b = boxes(text)
    let completed = try #require(ChecklistEditor.click(b[0], in: text))
    #expect(changedLines(text, completed) == (["- [ ] Open"], ["- [x] Open"]))
    let reopened = try #require(ChecklistEditor.click(b[1], in: text))
    #expect(changedLines(text, reopened) == (["  - [x] Done"], ["  - [ ] Done"]))
    let uncancelled = try #require(ChecklistEditor.click(b[2], in: text))
    #expect(changedLines(text, uncancelled) == (["> - [-] Cancelled"], ["> - [ ] Cancelled"]))
    #expect(ChecklistEditor.click(b[3], in: text) == nil)
}

@Test func setMarkerChangesOneByte() throws {
    let b = boxes(text)
    let after = try #require(ChecklistEditor.setMarker("/", of: b[3], in: text))
    #expect(changedLines(text, after) == (["1. [?] Icon"], ["1. [/] Icon"]))
    #expect(after.utf8.count == text.utf8.count)
    #expect(ChecklistEditor.setMarker("y", of: b[0], in: text) == nil)
    #expect(ChecklistEditor.setMarker("✓", of: b[0], in: text) == nil)
}

@Test func staleBoxesAreRefused() {
    let box = boxes(text)[0]
    #expect(ChecklistEditor.click(box, in: text.replacingOccurrences(of: "- [ ] Open", with: "- [x] Open")) == nil)
    #expect(ChecklistEditor.click(box, in: "---\ntype: task\n---\n") == nil)
    #expect(ChecklistEditor.click(Checkbox(marker: " ", lineIndex: 5, column: 0), in: text) == nil)
}

@Test func clickKeepsCRLF() throws {
    let crlf = "---\r\ntype: task\r\n---\r\n- [ ] A\r\n- [ ] B\r\n"
    let after = try #require(ChecklistEditor.click(boxes(crlf)[1], in: crlf))
    #expect(after == "---\r\ntype: task\r\n---\r\n- [ ] A\r\n- [x] B\r\n")
}

@Test func insertGoesAfterTheBoxAndTheLinesIndentedUnderIt() {
    let text = "---\ntype: task\n---\n- [ ] A\n  - detail of A\n\n    more\n\nAfter\n"
    let b = boxes(text)
    #expect(ChecklistEditor.insert(["- [ ] New"], after: b.last, in: text)
        == "---\ntype: task\n---\n- [ ] A\n  - detail of A\n\n    more\n- [ ] New\n\nAfter\n")
    let nested = "- [ ] A\n  - [ ] B\nText\n"
    #expect(ChecklistEditor.insert(["- [ ] C"], after: boxes(nested).last, in: nested) == "- [ ] A\n  - [ ] B\n  - [ ] C\nText\n")
    let quoted = "> - [ ] Q\n"
    #expect(ChecklistEditor.insert(["- [ ] R"], after: boxes(quoted).last, in: quoted) == "> - [ ] Q\n> - [ ] R\n")
}

@Test func insertWithoutABoxGoesAtTheEndAndKeepsLineEndings() {
    #expect(ChecklistEditor.insert(["- [ ] A", "- [ ] B"], after: nil, in: "Just text") == "Just text\n- [ ] A\n- [ ] B\n")
    #expect(ChecklistEditor.insert(["- [ ] A"], after: nil, in: "") == "- [ ] A\n")
    let crlf = "---\r\ntype: task\r\n---\r\n- [ ] One\r\n"
    #expect(ChecklistEditor.insert(["- [ ] Two"], after: boxes(crlf).last, in: crlf) == "---\r\ntype: task\r\n---\r\n- [ ] One\r\n- [ ] Two\r\n")
}

@Test func insertAfterAQuotedBoxKeepsItsQuotedLines() {
    let text = "> - [ ] Q\n>   - detail of Q\n>\n> Quote text\nAfter\n"
    #expect(ChecklistEditor.insert(["- [ ] R"], after: boxes(text).last, in: text)
        == "> - [ ] Q\n>   - detail of Q\n> - [ ] R\n>\n> Quote text\nAfter\n")
    let listed = "- [ ] A\n  > quoted under A\n> not under A\n"
    #expect(ChecklistEditor.insert(["- [ ] B"], after: boxes(listed).last, in: listed)
        == "- [ ] A\n  > quoted under A\n- [ ] B\n> not under A\n")
}
