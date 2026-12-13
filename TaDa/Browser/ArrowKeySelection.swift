// Selection in the browser lists. A click opens a file in the foreground tab; ⌘-click opens it in a new background tab
// and ⇧⌘-click in a new foreground tab, as ⌘↵ and ⇧⌘↵ do in search results. In lists that allow it, shift-click picks a range and ⌘A picks every row; in
// Trash and Attachments ⌘-click adds or removes a row. Keys: ↑/↓ move the selection, ←/→ step the Agenda, Escape clears it, ⌫ or ⌘⌫ moves the selected file to
// the trash (in Trash, ⌘⌫ restores and ⌥⌘⌫ deletes forever). A key view behind each list takes the keyboard when the
// list appears, when nothing has it and when a row is picked. Keys reach it through the responder chain, so a text
// view (an editor, the title or the search field) with the keyboard keeps its own keys.
#if os(macOS)
import AppKit
import SwiftUI
import TaDaCore

extension View {
    /// Marks the browser list on screen; `paths` are its tasks from top to bottom. Rows show
    /// `model.isSelected(_:)` and call `model.click(_:)`.
    func arrowKeySelection(_ model: AppModel, paths: [String], allowsMultipleSelection: Bool = false) -> some View {
        modifier(ArrowKeyList(model: model, paths: paths, allowsMultipleSelection: allowsMultipleSelection))
    }
}

extension AppModel {
    /// A click on a row in the browser list on screen. ⌘-click opens the file in a new background tab and ⇧⌘-click in
    /// a new foreground tab (in Trash and Attachments ⌘-click adds or removes the row); shift-click picks a range,
    /// where the list allows several; otherwise the file opens (in Trash and Attachments, only it is picked).
    func click(_ path: String, modifiers: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        let multiple = arrowKeyList?.allowsMultipleSelection == true
        if opensInTab(path, modifiers: modifiers) { return }
        if multiple, modifiers.contains(.command) {
            toggleSelection(path)
        } else if multiple, modifiers.contains(.shift) {
            extendSelection(to: path)
        } else {
            selectOnly(path)
        }
    }

    /// ⌘-click opens the file at `path` in a new background tab and ⇧⌘-click in a new foreground tab. False for any
    /// other click, and in Trash and Attachments, whose rows aren't tabs.
    func opensInTab(_ path: String, modifiers: NSEvent.ModifierFlags = NSEvent.modifierFlags) -> Bool {
        guard modifiers.contains(.command), domain != .trash, domain != .attachments, index[path] != nil else { return false }
        openInNewTab(path, background: !modifiers.contains(.shift))
        return true
    }

    /// ⌘A: picks every row of the list on screen, where it allows several.
    func pickAllInList() {
        if domain == .attachments { return selectAllAttachments() }
        guard let list = arrowKeyList, list.allowsMultipleSelection, !list.paths.isEmpty else { return }
        pickAll(list.paths)
    }
}

private struct ArrowKeyList: ViewModifier {
    let model: AppModel
    let paths: [String]
    let allowsMultipleSelection: Bool
    /// Lists replace each other (Upcoming changes layout); only the one that set the order clears it.
    @State private var id = UUID()
    @State private var keys = KeyList()
    @Environment(\.inAgendaPanel) private var inAgendaPanel

    func body(content: Content) -> some View {
        content
            .background(ListKeys(model: model, keys: keys).accessibilityHidden(true))
            // With two lists on screen (the Agenda panel beside a list), the one with the keyboard sets the order.
            .onChange(of: paths, initial: true) {
                let list = AppModel.ArrowKeyList(id: id, paths: paths, allowsMultipleSelection: allowsMultipleSelection,
                                                 isAgendaPanel: inAgendaPanel)
                keys.list = list
                if keys.view?.hasKeyboard != false || !(keys.view?.window?.firstResponder is ListKeyView) { model.arrowKeyList = list }
                model.keepPicked(in: paths)
            }
            // Picking a row gives the list the keyboard, from an editor too, but not from another list that shows
            // the row. Not for a new file, whose title or body is about to take it.
            .onChange(of: model.selection) { _, selection in
                guard let selection, paths.contains(selection), model.titleFocus != selection, model.bodyFocus != selection else { return }
                if let other = keys.view?.window?.firstResponder as? ListKeyView, other !== keys.view,
                   other.keys.list?.paths.contains(selection) == true { return }
                keys.view?.takeKeyboard()
            }
            .onDisappear { if model.arrowKeyList?.id == id { model.arrowKeyList = nil } }
    }
}

extension EnvironmentValues {
    /// The lists in the Agenda panel.
    @Entry var inAgendaPanel = false
}

/// A list's key view and its order.
final class KeyList {
    weak var view: ListKeyView?
    var list: AppModel.ArrowKeyList?
}

/// Puts the list's key view behind it.
private struct ListKeys: NSViewRepresentable {
    let model: AppModel
    let keys: KeyList

    func makeNSView(context: Context) -> ListKeyView {
        let view = ListKeyView(model: model, keys: keys)
        keys.view = view
        return view
    }

    func updateNSView(_ view: ListKeyView, context: Context) {}
}

/// The list's responder: ↑/↓, ←/→ and Escape arrive as move and cancel commands, ⌫ and ⌦ as key presses.
final class ListKeyView: NSView, NSMenuItemValidation {
    let model: AppModel
    let keys: KeyList
    private var responders: NSKeyValueObservation?

    init(model: AppModel, keys: KeyList) {
        self.model = model
        self.keys = keys
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    var hasKeyboard: Bool { window?.firstResponder === self }

    /// Taking the keyboard makes this list's order the one the arrow keys and clicks use.
    override func becomeFirstResponder() -> Bool {
        if let list = keys.list { model.arrowKeyList = list }
        return true
    }

    /// Takes the keyboard when the list appears, and whenever nothing has it, as after an editor closes.
    /// Not from a text view, or for a new file, whose title or body is about to take it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        responders = window?.observe(\.firstResponder) { [weak self] window, _ in
            MainActor.assumeIsolated {
                if window.firstResponder === window { Task { self?.takeKeyboardIfFree() } }
            }
        }
        Task { [weak self] in self?.takeKeyboardIfFree() }
    }

    private func takeKeyboardIfFree() {
        guard let window, !(window.firstResponder is NSTextView), model.titleFocus == nil, model.bodyFocus == nil else { return }
        takeKeyboard()
    }

    func takeKeyboard() {
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        if event.specialKey == .delete || event.specialKey == .deleteForward, delete(event.modifierFlags) { return }
        if event.specialKey == .carriageReturn, event.modifierFlags.contains(.command), model.isSearching, let path = model.selection {
            return model.openInNewTab(path, background: !event.modifierFlags.contains(.shift))
        }
        interpretKeyEvents([event])
    }

    override func moveUp(_ sender: Any?) {
        model.moveSelection(by: -1)
    }

    override func moveDown(_ sender: Any?) {
        model.moveSelection(by: 1)
    }

    /// In the Agenda, ← and → step the day, or the week.
    override func moveLeft(_ sender: Any?) {
        if model.domain == .agenda, !model.isSearching { withMotion(AgendaMotion.spring) { model.stepAgenda(by: -1) } } else { super.moveLeft(sender) }
    }

    override func moveRight(_ sender: Any?) {
        if model.domain == .agenda, !model.isSearching { withMotion(AgendaMotion.spring) { model.stepAgenda(by: 1) } } else { super.moveRight(sender) }
    }

    override func cancelOperation(_ sender: Any?) {
        model.selection = nil
        model.clearMultiSelection()
        model.trashSelection = []
        model.attachmentSelection = []
    }

    /// ⌘A in Attachments picks every image.
    override func selectAll(_ sender: Any?) {
        if model.arrowKeyList?.allowsMultipleSelection == true || model.domain == .attachments { model.pickAllInList() } else { super.selectAll(sender) }
    }

    /// ⌘C puts a `[[…]]` link for each picked file on the pasteboard, in list order.
    @objc func copy(_ sender: Any?) {
        let text = linkText
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action == #selector(copy(_:)) ? !linkText.isEmpty : responds(to: item.action)
    }

    private var linkText: String {
        model.domain == .attachments ? "" : Self.linkText(picked: model.picked, inOrder: model.arrowKeyList?.paths ?? [], index: model.index)
    }

    /// A `[[…]]` link (`VaultIndex.linkTarget(for:)`) for each picked path, one per line, in the list's order.
    static func linkText(picked: Set<String>, inOrder paths: [String], index: VaultIndex) -> String {
        paths.filter(picked.contains).map { "[[\(index.linkTarget(for: $0))]]" }.joined(separator: "\n")
    }

    private func delete(_ flags: NSEvent.ModifierFlags) -> Bool {
        switch flags.intersection([.command, .option, .control, .shift]) {
        case []: model.deleteKey(command: false)
        case .command: model.deleteKey(command: true)
        case [.command, .option]: model.deleteForeverKey()
        default: false
        }
    }
}
#endif
