// Menu commands: ⌘N new task, or note in Notes; ⇧⌘N/⌥⌘N new project/area; File ▸ New Folder; ⌘O the quick switcher; File ▸ Open Vault and ⇧⌘O the vault menu; File ▸ Convert to for the open or
// picked note; File ▸ ⇧⌘C Copy Link, Copy Path (from the system root) and Reveal in Finder for the picked or open files; ⌥⌘F search; ⌘1–4 switch domains; ⌘E Live/Source; View ▸ Theme Set and Appearance;
// ⌘W closes the foreground tab (the window when it has none); ⇧⌘W closes every tab; ⌥⌘W every window; Window ▸ ⌃Tab and ⌃⇧Tab step tabs.
// Help ▸ Ta Da Help opens the README. Task ▸ ⌘K complete or reopen the selected task, ⌘L add a subtask in the editor, or complete the one
// the caret is on, Extract to Task for the caret's subtask, ⌘P move the selected or picked tasks to a project, ⌘S/⌘D set their due date/deadline, ⌘T opens the open file's tag menu;
// Format ▸ ⌘B/⌘I/⇧⌘H/⇧⌘S bold, italic, highlight, strikethrough in the Live editor.
#if os(macOS)
import SwiftUI
import TaDaCore

struct AppCommands: Commands {
    @Bindable var model: AppModel
    let updater: Updater
    @FocusedValue(\.editor) private var editor
    @Environment(\.openURL) private var openURL

    /// The open or picked file, when it's one note.
    private var pickedNote: String? {
        guard model.picked.count == 1, let path = model.picked.first, model.index[path]?.properties.kind == .note else { return nil }
        return path
    }

    private func convert(to kind: Item.Kind) {
        if let pickedNote { model.convertRequest = AppModel.ConvertRequest(path: pickedNote, kind: kind) }
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Task/Note") { Task { await model.newTaskOrNote() } }
                .keyboardShortcut("n")
                .disabled(model.state != .ready)
            Button("New Project") { Task { await model.newProject() } }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.state != .ready)
            Button("New Area") { Task { await model.newArea() } }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(model.state != .ready)
            Button("New Folder") { Task { await model.newFolder() } }
                .disabled(model.state != .ready)
            Divider()
            Button("Quick Switcher…") { model.showQuickSwitcher(inNewTab: false) }
                .keyboardShortcut("o")
                .disabled(model.state != .ready)
            Menu("Open Vault") {
                Button("Show Vaults") { VaultMenu.shared.request += 1 }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.state != .ready)
                Divider()
                ForEach(model.vaults) { vault in
                    Toggle(vault.isMissing ? "\(vault.name) (Not found)" : vault.name,
                           isOn: Binding { vault.isOpen } set: { _ in VaultMenu.shared.pick(.vault(vault), model: model) })
                }
                Divider()
                Button("Open Another Vault…") { VaultMenu.shared.pick(.openAnother, model: model) }
            }
            Divider()
            Menu("Convert to") {
                Button("Task") { convert(to: .task) }
                Button("Project") { convert(to: .project) }
                Button("Area") { convert(to: .area) }
            }
            .disabled(pickedNote == nil)
            Button("Copy Link") { model.copyLinks(model.picked.sorted()) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.picked.isEmpty)
            Button("Copy Path") { model.copyPaths(model.picked.sorted(), fromRoot: true) }
                .disabled(model.picked.isEmpty)
            Button("Reveal in Finder") { model.revealInFinder(model.picked.sorted()) }
                .disabled(model.picked.isEmpty)
        }
        CommandGroup(replacing: .saveItem) {
            Button(model.tabs.isEmpty ? "Close" : "Close Tab") { closeTabOrWindow() }
                .keyboardShortcut("w")
            Button("Close All Tabs") { model.closeAllTabs() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(model.tabs.isEmpty)
            Button("Close All") {
                for window in NSApp.windows where window.isVisible && window.styleMask.contains(.closable) { window.performClose(nil) }
            }
            .keyboardShortcut("w", modifiers: [.command, .option])
        }
        CommandGroup(after: .textEditing) {
            Button("Search Files") { model.searchFocusRequest += 1 }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(model.state != .ready)
        }
        CommandGroup(before: .toolbar) {
            show(.agenda, key: "1")
            show(.loose, key: "2")
            show(.trash, key: "3")
            show(.logbook, key: "4")
            Button(AppModel.Domain.attachments.title) { model.show(.attachments) }
            Divider()
            Button("Back") { model.goBack() }
                .keyboardShortcut("[")
                .disabled(model.backPages.isEmpty)
            Button("Forward") { model.goForward() }
                .keyboardShortcut("]")
                .disabled(model.forwardPages.isEmpty)
            Divider()
            Button(model.isSourceMode ? "Show Live Preview" : "Show Source") { model.isSourceMode.toggle() }
                .keyboardShortcut("e")
                .disabled(model.document == nil)
            Divider()
            Picker("Theme Set", selection: Binding { model.themeSet } set: { model.choose($0) }) {
                ForEach(ThemeSet.all) { Text($0.name).tag($0) }
            }
            Picker("Appearance", selection: $model.appearance) {
                ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
            }
        }
        CommandGroup(before: .windowArrangement) {
            Button("Show Previous Tab") { model.stepTab(by: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .disabled(model.tabs.count < 2)
            Button("Show Next Tab") { model.stepTab(by: 1) }
                .keyboardShortcut(.tab, modifiers: .control)
                .disabled(model.tabs.count < 2)
            Divider()
        }
        CommandGroup(replacing: .sidebar) {
            Button("Toggle Sidebar") { model.sidebarToggleRequest += 1 }
                .keyboardShortcut("s", modifiers: [.control, .command])
                .disabled(model.layout.hasRail)
        }
        CommandMenu("Task") {
            let selected = model.selection.flatMap { model.index[$0] }
            Button(selected.map { StatusCheckbox.action(for: $0.properties.status).capitalized } ?? "Complete") {
                if let selected { Task { await model.toggleCompletion(selected) } }
            }
            .keyboardShortcut("k")
            .disabled(selected == nil)
            Button("Add Subtask") {
                if let textView = editor?.textView { AddSubtask.perform(in: textView) }
            }
            .keyboardShortcut("l")
            .disabled(editor == nil)
            Button("Extract to Task") {
                guard let textView = editor?.textView else { return }
                let selection = textView.selectedRange()
                if selection.length > 0 {
                    ExtractTask.perform(selection: selection, in: textView, model: model) { link in
                        textView.breakUndoCoalescing()
                        textView.insertText(link, replacementRange: selection)
                        textView.undoManager?.setActionName("Extract to Task")
                        textView.breakUndoCoalescing()
                    }
                } else {
                    ExtractTask.perform(in: textView, at: selection.location, model: model)
                }
            }
            .keyboardShortcut("e", modifiers: [.command, .option])
            .disabled(editor == nil)
            Button("Move") { model.showMoveMenu() }
                .keyboardShortcut("p")
                .disabled(model.isSourceMode || model.moveTargets().isEmpty && model.areaTargets().isEmpty)
            Button("Schedule") { model.showDateMenu(.due) }
                .keyboardShortcut("s")
                .disabled(model.isSourceMode || model.dateTargets().isEmpty)
            Button("Deadline") { model.showDateMenu(.deadline) }
                .keyboardShortcut("d")
                .disabled(model.isSourceMode || model.dateTargets().isEmpty)
            Button("Tags") { model.showTagMenu() }
                .keyboardShortcut("t")
                .disabled(model.isSourceMode || model.selection.flatMap { model.index[$0] } == nil)
        }
        CommandGroup(replacing: .help) {
            Button("Ta Da Help") { openURL(URL(string: "https://github.com/lobrenov/ta-da-swift#readme")!) }
        }
        CommandMenu("Format") {
            format("Bold", .bold, key: "b")
            format("Italic", .italic, key: "i")
            format("Highlight", .highlight, key: "h", modifiers: [.command, .shift])
            format("Strikethrough", .strikethrough, key: "s", modifiers: [.command, .shift])
        }
    }

    private func format(_ title: String, _ format: InlineFormat, key: KeyEquivalent, modifiers: EventModifiers = .command) -> some View {
        let formatting = editor as? any InlineFormatting
        return Button(title) { formatting?.apply(format) }
            .keyboardShortcut(key, modifiers: modifiers)
            .disabled(formatting == nil)
    }

    /// ⌘W: in the main window the foreground tab closes, or the window when it has none; any other window closes.
    private func closeTabOrWindow() {
        let window = NSApp.keyWindow
        if window.map(AppCommands.isMain) == true, model.closeForegroundTab() { return }
        window?.performClose(nil)
    }

    /// The main window: SwiftUI names it from the scene's id, `main`, and a suffix.
    static func isMain(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.hasPrefix("main") == true
    }

    /// Shows a domain, under its name in title case as macOS menu commands are.
    private func show(_ domain: AppModel.Domain, key: KeyEquivalent) -> some View {
        Button(domain.title.capitalized) { model.show(domain) }
            .keyboardShortcut(key)
    }
}
#endif
