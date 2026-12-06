// Search matches in the browser column: tasks and notes as rows, projects with their rings, areas with their cubes, then
// folders. Titles that match come first.
#if os(macOS)
import SwiftUI
import TaDaCore

struct SearchResultsView: View {
    let model: AppModel
    @Environment(\.theme) private var theme
    /// The text `results` are for, nil before the first search; it follows `AppModel.searchText` 150 ms after typing stops.
    @State private var searched: String?
    @State private var results: [Item] = []

    private struct Run: Equatable {
        let text: String
        let revision: Int
    }

    var body: some View {
        let folders = FolderNode.search(searched ?? "", in: model.folderTree)
        let period = searched.flatMap {
            AppModel.searchPeriod($0, today: model.today, weekNotes: model.weekNotes, order: .system, firstWeekday: Calendar.current.firstWeekday)
        }
        let count = (period == nil ? 0 : 1) + results.count + folders.count
        // Tasks and notes only: picking a project, area or folder leaves the search for its page.
        BrowserColumn(model: model, paths: results.filter { [.task, .note].contains($0.properties.kind) }.map(\.path), spacing: 1,
                      empty: count == 0 && searched != nil ? noMatches : nil) {
            DomainHeader(title: "Search", systemImage: "magnifyingglass", tint: \.muted) {
                Text("\(count) match\(count == 1 ? "" : "es")")
            }
        } content: {
            if let period { periodRow(period) }
            ForEach(results) { item in
                Group {
                    if item.properties.kind == .project {
                        pageRow(item.title, hint: "Opens the project", file: item.path, open: { model.open(item.path) }) {
                            ProgressRing(model.index.progress(of: item)).foregroundStyle(theme.color(\.accent))
                        } line: {
                            Text("Project")
                            StatusLabel(status: item.properties.status)
                        }
                    } else if item.properties.kind == .area {
                        pageRow(item.title, hint: "Opens the area", file: item.path, open: { model.open(item.path) }) {
                            AreaIcon()
                        } line: {
                            Text("Area")
                        }
                    } else if item.properties.kind == .note {
                        NoteRow(item: item, selected: model.isSelected(item.path), showsFolder: true) { model.click(item.path) }
                    } else {
                        TaskRow(item: item, selected: model.isSelected(item.path), today: model.today,
                                move: model.index.repeatMove(of: item, today: model.today),
                                onToggle: { Task { await model.toggleCompletion(item) } },
                                onSelect: { model.click(item.path) })
                        .taskDrag(model, path: item.path)
                    }
                }
                .fileMenu(model, path: item.path)
            }
            ForEach(folders) { folder in
                pageRow(folder.name, hint: "Opens the folder", open: { model.show(.folder(folder.path)) }) {
                    Image(systemName: "folder").font(.system(size: 13)).foregroundStyle(theme.color(\.link))
                } line: {
                    Text(Vault.folder(of: folder.path).isEmpty ? "Folder" : "Folder in \(Vault.folder(of: folder.path))")
                    Text(folder.count == 1 ? "1 note" : "\(folder.count) notes")
                }
            }
        }
        .task(id: Run(text: model.searchText, revision: model.indexRevision)) {
            let text = model.searchText
            if searched != nil, text != searched {
                try? await Task.sleep(for: .milliseconds(150))
                if Task.isCancelled { return }
            }
            searched = text
            results = model.index.search(text)
        }
    }

    private var noMatches: EmptyState {
        EmptyState(systemImage: "magnifyingglass", title: "No results for “\(searched ?? "")”")
    }

    /// The day or week the search names: a click shows it in the Agenda and opens its note, ⌘-click or ⇧⌘-click opens
    /// the note in a new tab. A note not made yet is made first.
    private func periodRow(_ period: AppModel.AgendaSelection) -> some View {
        let isNew = model.note(for: period) == nil
        let (title, kind) = AppModel.searchPeriodWords(period, today: model.today)
        return pageRow(title, hint: "Opens the \(kind.lowercased())", open: { Task { await model.openSearchPeriod(period) } },
                       openInTab: { background in Task { await model.openSearchPeriodInNewTab(period, background: background) } }) {
            Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(theme.color(\.link))
        } line: {
            Text(kind)
            if isNew { Text("New") }
        }
    }

    /// A project, area, folder or searched period: its icon, its name over a muted `line`; a click leaves the search
    /// for its page, and ⌘-click or ⇧⌘-click opens a project's or area's `file`, or calls `openInTab`, in a new tab.
    private func pageRow(_ title: String, hint: String, file: String? = nil, open: @escaping () -> Void,
                         openInTab: ((_ background: Bool) -> Void)? = nil,
                         @ViewBuilder icon: () -> some View, @ViewBuilder line: () -> some View) -> some View {
        Button {
            let modifiers = NSEvent.modifierFlags
            if let openInTab, modifiers.contains(.command) { return openInTab(!modifiers.contains(.shift)) }
            if let file, model.opensInTab(file) { return }
            model.searchText = ""
            open()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                icon()
                    .frame(width: 16)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.color(\.fg))
                    HStack(spacing: 12, content: line)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.color(\.muted))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }
}

extension View {
    /// The search field's keys: ⌘↵ opens the top result in a new background tab and ⇧⌘↵ in a new foreground tab; ↓
    /// picks the first match, and the results take the keyboard.
    func searchFieldKeys(_ model: AppModel) -> some View {
        onKeyPress(keys: [.return]) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            model.openTopSearchResultInNewTab(background: !press.modifiers.contains(.shift))
            return .handled
        }
        .onKeyPress(.downArrow) { model.isSearching && model.moveSelection(by: 1) ? .handled : .ignored }
    }
}
#endif
