#if os(macOS)
import Testing
import TaDaCore
@testable import TaDa

@MainActor
struct CopyLinksTests {
    private let list = ["Ta Da/tasks/One.md", "Ta Da/tasks/Two.md", "Notes/Three.md"]
    private let index = VaultIndex([])

    @Test func oneFileCopiesItsLink() {
        #expect(ListKeyView.linkText(picked: ["Ta Da/tasks/Two.md"], inOrder: list, index: index) == "[[Two]]")
    }

    @Test func severalFilesCopyOnePerLineInListOrder() {
        let text = ListKeyView.linkText(picked: ["Notes/Three.md", "Ta Da/tasks/One.md"], inOrder: list, index: index)
        #expect(text == "[[One]]\n[[Three]]")
    }

    @Test func aNoteCopiesItsLink() {
        #expect(ListKeyView.linkText(picked: ["Notes/Three.md"], inOrder: list, index: index) == "[[Three]]")
    }

    @Test func aTitleTwoFilesShareCopiesItsPath() {
        let index = VaultIndex([Item(parsing: "", path: "Notes/Two.md")!, Item(parsing: "---\ntype: task\nstatus: Doing\n---\n", path: "Ta Da/tasks/Two.md")!])
        #expect(ListKeyView.linkText(picked: ["Notes/Two.md"], inOrder: ["Notes/Two.md"], index: index) == "[[Notes/Two]]")
    }

    @Test func nothingPickedCopiesNothing() {
        #expect(ListKeyView.linkText(picked: [], inOrder: list, index: index).isEmpty)
    }
}
#endif
