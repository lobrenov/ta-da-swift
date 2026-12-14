// The app's root state: the chosen folder, its index, the sidebar selection, the open document and the theme.
import Foundation
import TaDaCore
#if os(iOS)
import UIKit
#endif

@Observable final class AppModel {
    enum Domain: Hashable, Codable {
        case agenda, loose, logbook, attachments, trash
        /// A project, by vault-relative path.
        case project(String)
        /// An area, by vault-relative path.
        case area(String)
        /// A tag's page, by the tag's path (lowercased); nil for Untagged.
        case tag(String?)
        /// A notes folder's page, by vault-relative path; `""` for Loose, the top level.
        case folder(String)
    }

    /// The period the Agenda shows: a day, or an ISO week.
    enum AgendaSelection: Hashable {
        case day(LocalDate)
        case week(ISOWeek)
    }

    /// What the sidebar lists under Trash: the area and project hierarchy (Tasks), the tag tree, or the notes folders.
    enum SidebarMode: String {
        case projects, tags, notes
    }

    enum VaultState: Equatable {
        /// First run, or the user hasn't picked a folder yet.
        case noFolder
        case loading
        case ready
        /// The saved folder couldn't be opened (moved, deleted, or access lost).
        case failed(String)
    }

    private(set) var state = VaultState.noFolder
    private(set) var vault: Vault?
    private(set) var index = VaultIndex() { didSet { if hasItems == index.items.isEmpty { hasItems.toggle() } } }
    /// Whether the index holds any item; views that only need this don't update with every change to `index`.
    private(set) var hasItems = false
    var domain = Domain.agenda {
        didSet {
            guard domain != oldValue else { return }
            #if os(macOS)
            // The foreground tab stays, except a project's or area's own file, whose browser shows.
            if case let .project(path) = domain, selection == path { selection = nil }
            if case let .area(path) = domain, selection == path { selection = nil }
            isSourceMode = false
            if !isRevisiting {
                backPages.append(oldValue)
                forwardPages = []
            }
            #else
            selection = nil
            #endif
            multiSelection = []
            trashSelection = []
            trashNote = nil
            attachmentSelection = []
            attachmentNote = nil
            #if os(macOS)
            railSection = Self.railSection(for: domain)
            listAtRoot = false
            #endif
            switch domain {
            case .tag: sidebarMode = .tags
            case .folder: sidebarMode = .notes
            case .loose, .project, .area: sidebarMode = .projects
            default: break
            }
            updateTagPage()
            #if os(macOS)
            savePlace()
            #endif
        }
    }
    /// The file shown in the document pane, by vault-relative path: on the Mac the foreground tab's file. On iPhone
    /// picking another domain clears it.
    var selection: String? {
        didSet {
            guard selection != oldValue else { return }
            if let selection {
                multiSelection = []
                selectionAnchor = selection
                #if os(macOS)
                fillFrontTab(with: selection)
                #endif
            } else {
                isSourceMode = false
            }
            #if os(macOS)
            savePlace()
            #endif
            let previous = loading
            previous?.cancel()
            loading = Task {
                await previous?.value
                guard !Task.isCancelled else { return }
                await loadSelection()
            }
        }
    }
    #if os(macOS)
    /// The document tabs, by vault-relative path, in strip order. A file has one tab at most.
    private(set) var tabs: [String] = []
    /// The tab a plain open fills: the foreground tab while its file is the selection.
    private(set) var frontTab: Int?
    /// The last background tab opened from the foreground tab; the next opens after it.
    @ObservationIgnored private var lastBackgroundTab: String?
    /// The browser pages (domains) shown before this one, oldest first, for Back.
    private(set) var backPages: [Domain] = []
    /// The pages Back left, nearest last, for Forward.
    private(set) var forwardPages: [Domain] = []
    @ObservationIgnored private var isRevisiting = false
    #endif
    /// The load the last selection change started. Each cancels the one before, which then doesn't start, and
    /// waits for it, so loads never overlap.
    @ObservationIgnored private(set) var loading: Task<Void, Never>?
    /// The last pasted image's save, which waits for the ones before it.
    @ObservationIgnored private(set) var savingImage: Task<Void, Never>?
    @ObservationIgnored private var imageSaves = 0
    /// Two or more tasks picked with shift- or ⌘-click in a project's list. While it's set, `selection` is nil.
    private(set) var multiSelection: Set<String> = []
    /// Where a shift-click range starts: the last task clicked on its own or ⌘-clicked.
    @ObservationIgnored private var selectionAnchor: String?
    /// Source mode shows the whole file, frontmatter included, full width with the file inspector.
    /// It ends when nothing is selected, so picking another domain brings the lists back.
    var isSourceMode = false
    /// The selected file's text. It stays on the previous file until the new one has been read.
    private(set) var document: OpenDocument? {
        didSet { if document !== oldValue { present(document) } }
    }
    /// Why the selected file couldn't be opened.
    private(set) var documentError: String?
    /// A file whose title field should take focus when it opens (a file just created).
    var titleFocus: String?
    /// A file whose body should take the keyboard, caret at its start, when it opens (Quick Entry's ⌘↵).
    var bodyFocus: String?
    /// The last failed file operation, or a note about edits kept in a copy, shown as an alert.
    var errorMessage: String?
    /// Search text from the sidebar; while it isn't empty the browser shows matches.
    var searchText = ""
    /// Bumped by the Search Files command; the sidebar's search field takes focus.
    var searchFocusRequest = 0
    /// Bumped by the Toggle Sidebar command; the window shows, hides or floats the sidebar.
    var sidebarToggleRequest = 0
    /// Bumped by the Quick Switcher command; the window shows the quick switcher.
    var quickSwitcherRequest = 0
    #if os(macOS)
    /// Whether the quick switcher on screen opens its pick in a new tab: the tab strip's + showed it.
    private(set) var quickSwitcherOpensInNewTab = false
    #endif
    /// The browser list on screen, top to bottom, for the arrow keys and selection clicks. Set by the list itself.
    struct ArrowKeyList: Equatable {
        var id: UUID
        var paths: [String]
        /// Shift- and ⌘-click pick several tasks.
        var allowsMultipleSelection = false
        /// The Agenda panel's list.
        var isAgendaPanel = false
    }
    @ObservationIgnored var arrowKeyList: ArrowKeyList?
    /// The folder's images, most recently changed first: what `![[` lists and embeds draw from.
    private(set) var attachments: [String] = []
    /// The Ta Da files in `.trash/`, most recently deleted first.
    private(set) var trash: [TrashedItem] = [] { didSet { updateTrashedAttachments() } }
    /// The images in `.trash/attachments/`, most recently deleted first.
    private(set) var trashedAttachments: [TrashedAttachment] = [] { didSet { updateTrashedAttachments() } }
    /// The image the embed menu asked to rename or delete; the window shows its dialog.
    var imageDialog: ImageDialog?
    enum ImageDialog: Identifiable, Equatable {
        case rename(String)
        case delete(String)
        /// Several images picked in Attachments, some embedded by a live file.
        case deleteSeveral([String])

        var path: String {
            switch self {
            case .rename(let path), .delete(let path): path
            case .deleteSeveral(let paths): paths.first ?? ""
            }
        }
        var id: String { "\(self)" }
    }
    /// The files picked in the Trash list, by path.
    var trashSelection: Set<String> = []
    /// What the last restore did, shown in Trash.
    var trashNote: String?
    /// The images in `Ta Da/attachments/` with how files use them, for the Attachments list and its sidebar size.
    private(set) var attachmentGroups = AttachmentGroups([])
    /// The images picked in the Attachments list, by path.
    var attachmentSelection: Set<String> = []
    /// What the last Clean Up or Move to Trash did, shown under the Attachments list.
    var attachmentNote: String?
    /// The last image rename, which an open image screen follows.
    private(set) var renamedAttachment: AttachmentRename?
    /// Bumped when an image is renamed, so a refresh pass that walked the folder before the rename doesn't put the old
    /// paths back or trim the selection against them.
    private var attachmentEpoch = 0
    struct AttachmentRename: Equatable {
        let from: String
        let to: String
    }
    /// The file whose file menu is open; its row is ringed.
    var menuTarget: String?
    /// ⌘P's request for the project or area menu, ⌘S's and ⌘D's for a date's calendar, or ⌘T's for tagMenu. The view
    /// it names opens the menu and sets this back to nil.
    var propertyMenuRequest: PropertyMenuRequest?
    struct PropertyMenuRequest: Equatable {
        let id = UUID()
        let menu: Menu
        /// The files to set.
        let paths: [String]
        /// The file whose chip (`onChip`) or list row the menu opens under.
        let anchor: String
        let onChip: Bool

        enum Menu: Equatable {
            case project
            case area
            case date(AgendaEntry.Kind)
            case tags
        }
    }
    /// Deleting an area, or files that embed images, waits here for the user to confirm; `confirmTrash(_:images:)`
    /// goes ahead.
    var trashConfirmation: TrashConfirmation?
    struct TrashConfirmation: Equatable, Identifiable {
        let id = UUID()
        /// The files to delete, as asked.
        let paths: [String]
        /// Those files, as they were when asked about.
        let items: [Item]
        /// How many files go: those and everything they take.
        let count: Int
        /// The images the files embed, each under the first file that embeds it; empty when they embed none.
        var images: [TrashImageGroup] = []
    }
    /// A file going to the trash and the images listed under it.
    struct TrashImageGroup: Equatable {
        let item: Item
        let images: [TrashImage]
    }
    /// An image a file going to the trash embeds, with the titles of the other files that embed it.
    struct TrashImage: Equatable {
        let path: String
        /// Files that stay, whose embeds would show it as missing.
        let keptIn: [String]
        /// Other files going to the trash.
        let goingIn: [String]
    }
    /// Completing a project that still has open tasks, or logging one with Log Now, waits here for the user to choose
    /// whether its open tasks are completed or cancelled; `answerCompletion(_:tasksAs:)` goes ahead.
    var completionConfirmation: CompletionConfirmation?
    /// Further questions, as when several projects are completed at once; each is shown once the one before is answered.
    private var pendingCompletions: [CompletionConfirmation] = []
    struct CompletionConfirmation: Equatable, Identifiable {
        let id = UUID()
        let project: Item
        /// Done or Cancelled: what the project is set to.
        let status: Status
        /// The project's open tasks, as they were when asked about; answering sets those it has then.
        let tasks: [Item]
        /// Log Now asked; it goes on logging once this is answered.
        var logsAfter = false
    }
    /// Whether `VaultWatcher` is watching the folder. Without it, changes are picked up when the app becomes active.
    private(set) var isWatching = false
    /// Whether the folder is in iCloud Drive, or in an app's iCloud folder such as Obsidian's.
    private(set) var isInICloud = false
    /// Refreshed when the day changes, so every query uses the same `today`.
    var today = LocalDate(Date()) {
        didSet {
            guard today != oldValue else { return }
            if agendaSelection == .day(oldValue) { agendaSelection = .day(today) }
            updateLists()
            Task { await logIfDue() }
        }
    }

    /// Themes, autocomplete and the daily notes settings are kept in the folder's `Ta Da/settings.json`.
    var themeSet: ThemeSet {
        didSet { saveSettings() }
    }
    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    /// Use `lightScheme` and `darkScheme` instead of the theme set's pair. Turning it on starts from the set's pair.
    var usesSchemePerAppearance: Bool {
        didSet {
            if usesSchemePerAppearance, !oldValue, !isApplyingSettings {
                lightScheme = themeSet.light
                darkScheme = themeSet.dark
            }
            saveSettings()
        }
    }
    var lightScheme: Theme {
        didSet { saveSettings() }
    }
    var darkScheme: Theme {
        didSet { saveSettings() }
    }
    var autocomplete: Autocomplete {
        didSet { saveSettings() }
    }
    /// A wikilink to a task draws its status box in the Live editor.
    var taskLinkBoxes = true {
        didSet { saveSettings() }
    }
    /// Settings ▸ Editor ▸ Subtasks from notes: open subtask lines from notes show as cards in the Agenda, projects, areas
    /// and Loose tasks, and dated lines count in the Agenda's dots.
    var noteSubtasks = false {
        didSet {
            guard noteSubtasks != oldValue else { return }
            saveSettings()
            updateSubtaskLists()
            updateAgendaMarks()
        }
    }
    /// Haptic feedback on iOS; Settings ▸ Haptics turns it off.
    var haptics: Bool {
        didSet { defaults.set(!haptics, forKey: Keys.hapticsOff) }
    }
    /// The Agenda's day or week, and whether its month is open. It opens on today.
    var agendaSelection = AgendaSelection.day(LocalDate(Date())) {
        didSet { if agendaSelection != oldValue { updateAgenda() } }
    }
    var agendaMonthOpen = false {
        didSet { if agendaMonthOpen != oldValue { updateAgenda() } }
    }
    /// Settings ▸ Daily notes: the folders daily and week notes live in, whether week notes show, and the notes whose
    /// text new daily and week notes start from, by path.
    var dailyFolder: String {
        didSet {
            saveSettings()
            updateAgenda()
        }
    }
    var weekFolder: String {
        didSet {
            saveSettings()
            updateAgenda()
        }
    }
    var weekNotes: Bool {
        didSet { saveSettings() }
    }
    var dailyTemplate: String? {
        didSet { saveSettings() }
    }
    var weekTemplate: String? {
        didSet { saveSettings() }
    }
    var dailyNoteNames: DailyNoteNames { DailyNoteNames(dailyFolder: dailyFolder, weekFolder: weekFolder) }
    /// The task groups folded in each project's or area's browser ("Open", "Completed"), by its path.
    private(set) var foldedGroups: [String: [String]] {
        didSet { defaults.set(foldedGroups, forKey: Keys.foldedGroups) }
    }
    /// The sidebar's Tasks | Tags | Notes switch.
    var sidebarMode: SidebarMode {
        didSet { defaults.set(sidebarMode.rawValue, forKey: Keys.sidebarMode) }
    }
    /// The tag tree's expanded parents, by tag path; the others are folded.
    private(set) var expandedTags: Set<String> {
        didSet { defaults.set(expandedTags.sorted(), forKey: Keys.expandedTags) }
    }
    /// The Notes tree's expanded folders, by path; the others are folded.
    private(set) var expandedFolders: Set<String> {
        didSet { defaults.set(expandedFolders.sorted(), forKey: Keys.expandedFolders) }
    }
    /// The Tasks tree's open rows: Loose tasks (`""`), projects and areas by path, and their Completed rows
    /// (`taskTreeCompleted` and the parent's key); the others are folded.
    private(set) var expandedTaskParents: Set<String> {
        didSet { defaults.set(expandedTaskParents.sorted(), forKey: Keys.expandedTaskParents) }
    }
    /// The open folder's files opened last, most recent first, for the link menu's Recent: eight besides the open one.
    /// Kept per folder, by path.
    private(set) var recentFiles: [String] = [] {
        didSet {
            guard let root = vault?.root else { return }
            var lists = defaults.dictionary(forKey: Keys.recentFiles) ?? [:]
            lists[root.resolvingSymlinksInPath().path] = recentFiles
            defaults.set(lists, forKey: Keys.recentFiles)
        }
    }
    /// The folders opened on this device, most recent first, for the vault switcher.
    private(set) var vaults: [RememberedVault] = []
    /// The global hotkey that opens Quick Entry; nil when cleared.
    var quickEntryHotkey: Hotkey? {
        didSet { defaults.set(quickEntryHotkey?.dictionary ?? [:], forKey: Keys.quickEntryHotkey) }
    }
    /// Each grouped list's Group choice, by `GroupedList` raw value; a missing one is the list's default.
    private(set) var groupings: [String: String] {
        didSet { defaults.set(groupings, forKey: Keys.groupings) }
    }
    /// Each page's picked tags, by domain, for the session.
    private(set) var tagFilters: [Domain: TagFilter] = [:]
    /// The browser column's width on the Mac, set by dragging the rule beside it; nil until dragged.
    var browserWidth: Double? {
        didSet { defaults.set(browserWidth, forKey: Keys.browserWidth) }
    }
    /// The Mac window's layout.
    var layout: WindowLayout {
        didSet { defaults.set(layout.rawValue, forKey: Keys.layout); fitRailToLayout() }
    }
    /// With a rail: the Agenda as a rail section or a panel at the right.
    var agendaPlacement: AgendaPlacement {
        didSet { defaults.set(agendaPlacement.rawValue, forKey: Keys.agendaPlacement); fitRailToLayout() }
    }
    /// With a rail: Notes as a tree with its notes inline, or the folder tree then a folder's page.
    var notesLayout: NotesLayout {
        didSet { defaults.set(notesLayout.rawValue, forKey: Keys.notesLayout) }
    }
    /// With a rail: Tasks as a tree with its tasks inline, or the hierarchy then a project's or area's page.
    var tasksLayout: TasksLayout {
        didSet { defaults.set(tasksLayout.rawValue, forKey: Keys.tasksLayout) }
    }
    /// The Agenda panel at the right is open.
    var agendaPanelOpen: Bool {
        didSet { defaults.set(!agendaPanelOpen, forKey: Keys.agendaPanelClosed) }
    }
    /// The rail's picked section.
    var railSection = RailSection.agenda
    /// Tasks, Tags or Notes show their root list in the list panel, not the domain's page.
    var listAtRoot = false
    /// Another app or a macOS shortcut has `quickEntryHotkey`'s keys.
    var quickEntryHotkeyTaken = false
    /// Settings ▸ Hotkeys is recording a new hotkey, so the current one is let go.
    var isRecordingHotkey = false
    /// Quick Entry's draft. Its chips and pickers edit it as the file at `quickEntryDraftPath`, which doesn't exist.
    var quickEntryDraft = QuickEntryDraft()
    /// The system appearance, kept current by `themed(by:)`.
    var systemIsDark = Appearance.systemIsDark

    var isDark: Bool {
        switch appearance {
        case .system: systemIsDark
        case .light: false
        case .dark: true
        }
    }
    var shownLightScheme: Theme { usesSchemePerAppearance ? lightScheme : themeSet.light }
    var shownDarkScheme: Theme { usesSchemePerAppearance ? darkScheme : themeSet.dark }
    var theme: Theme { isDark ? shownDarkScheme : shownLightScheme }

    /// Picks a bundled set and stops using separate schemes.
    func choose(_ set: ThemeSet) {
        themeSet = set
        usesSchemePerAppearance = false
    }

    func isFolded(_ group: String, in project: String) -> Bool {
        foldedGroups[project]?.contains(group) == true
    }

    func toggleFolded(_ group: String, in project: String) {
        var groups = foldedGroups[project] ?? []
        if let i = groups.firstIndex(of: group) { groups.remove(at: i) } else { groups.append(group) }
        foldedGroups[project] = groups.isEmpty ? nil : groups
    }

    func grouping(of list: GroupedList) -> Grouping {
        guard let stored = groupings[list.rawValue].flatMap(Grouping.init), list.groupings.contains(stored) else {
            return list.defaultGrouping
        }
        return stored
    }

    func setGrouping(_ grouping: Grouping, of list: GroupedList) {
        groupings[list.rawValue] = grouping == list.defaultGrouping ? nil : grouping.rawValue
    }

    /// Whether a section of a Status, Date or Open list is folded. Done, Cancelled and Date's Completed start
    /// folded, so a stored entry for them means opened. `list` is the project's path, or Today's or Loose's key.
    func isFolded(_ section: ListSection, by grouping: Grouping, in list: String) -> Bool {
        isFolded(section.foldName(grouping), in: list) != section.startsFolded(grouping)
    }

    func toggleFolded(_ section: ListSection, by grouping: Grouping, in list: String) {
        toggleFolded(section.foldName(grouping), in: list)
    }

    func tagFilter(on domain: Domain) -> TagFilter {
        tagFilters[domain] ?? TagFilter()
    }

    /// Picks the tag in `domain`'s filter, or unpicks it.
    func toggleFilterTag(_ path: String, on domain: Domain) {
        var filter = tagFilter(on: domain)
        if filter.picked.remove(path) == nil { filter.picked.insert(path) }
        tagFilters[domain] = filter.isActive ? filter : nil
    }

    /// The files a page's filter narrows, before filtering: what its menu lists the tags of.
    func filterItems(on domain: Domain) -> [Item] {
        switch domain {
        case .agenda: agendaTasks
        case .loose: looseTasks
        case Self.taskTree: index.tasks
        case .project(let path): index[path].map { index.tasks(in: $0) } ?? []
        case .area(let path): index[path].map { index.projects(in: $0) + index.tasks(in: $0) } ?? []
        case .folder(let path): index.notes(in: path)
        case .logbook, .attachments, .trash, .tag: []
        }
    }

    func clearTagFilter(on domain: Domain) {
        tagFilters[domain] = nil
    }

    func isTagFolded(_ path: String) -> Bool {
        !expandedTags.contains(path)
    }

    func toggleTagFolded(_ path: String) {
        if expandedTags.remove(path) == nil { expandedTags.insert(path) }
    }

    /// The Tasks tree's filter key: an area with no path, which no page shows.
    static let taskTree = Domain.area("")
    /// The prefix of a Completed row's fold key, before its parent's.
    static let taskTreeCompleted = "completed:"

    /// Whether the Tasks tree row of `parent` (a path, `""` for Loose tasks), or its Completed row, is folded.
    func isTaskParentFolded(_ parent: String, completed: Bool = false) -> Bool {
        !expandedTaskParents.contains(completed ? Self.taskTreeCompleted + parent : parent)
    }

    func toggleTaskParentFolded(_ parent: String, completed: Bool = false) {
        let key = completed ? Self.taskTreeCompleted + parent : parent
        if expandedTaskParents.remove(key) == nil { expandedTaskParents.insert(key) }
    }

    /// Points the Tasks tree's folds at moved files.
    private func followTaskParents(_ moved: (String) -> String) {
        let prefix = Self.taskTreeCompleted
        let followed = Set(expandedTaskParents.map { key in
            key.hasPrefix(prefix) ? prefix + moved(String(key.dropFirst(prefix.count))) : moved(key)
        })
        if followed != expandedTaskParents { expandedTaskParents = followed }
    }

    func isFolderFolded(_ path: String) -> Bool {
        !expandedFolders.contains(path)
    }

    func toggleFolderFolded(_ path: String) {
        if expandedFolders.remove(path) == nil { expandedFolders.insert(path) }
    }

    /// How long an edit waits before it's saved.
    @ObservationIgnored var saveDelay = Duration.milliseconds(600)
    private let defaults: any SettingsStore
    private var pendingSave: Task<Void, Never>?
    /// The save in progress; each save waits for the one before, so writes land in order.
    private var saving: Task<Void, Never>?
    /// The folder whose security-scoped access is held while it's open.
    private var accessedFolder: URL?
    private var watcher: VaultWatcher?
    /// The open document's file, presented to file coordination.
    @ObservationIgnored private var presenter: FilePresenter?
    /// Modification dates of the folder's Markdown files as last seen, to find what changed.
    private var fileDates: [String: Date] = [:]
    private var refreshing: Task<Void, Never>?
    private var refreshAgain = false
    /// What the next refresh pass scans besides the Markdown files' dates, gathered from the calls since the last pass.
    private var refreshScope: Vault.RefreshScope = []
    /// How many refresh passes have scanned the trash or attachments.
    @ObservationIgnored private var refreshCount = 0
    /// When the settings file last changed, as last seen or written.
    private var settingsDate: Date?
    /// Loading the settings file sets the settings without writing it back.
    private var isApplyingSettings = false
    /// The settings write in progress; each waits for the one before, so writes land in order.
    private var settingsSaving: Task<Void, Never>?
    private var pendingSettingsWrites = 0

    /// `themeSet` to `weekTemplate`, less `appearance`, are this device's earlier values: read when the folder's settings
    /// file lacks them, no longer written.
    enum Keys {
        static let bookmark = "vaultBookmark"
        static let vaults = "vaults"
        static let themeSet = "themeSet"
        static let appearance = "appearance"
        static let usesSchemePerAppearance = "usesSchemePerAppearance"
        static let lightScheme = "lightScheme"
        static let darkScheme = "darkScheme"
        static let foldedGroups = "foldedGroups"
        static let autocomplete = "autocomplete"
        static let hapticsOff = "hapticsOff"
        static let recentFiles = "recentFiles"
        static let places = "places"
        static let sidebarMode = "sidebarMode"
        static let expandedTags = "expandedTags"
        static let expandedFolders = "expandedFolders"
        static let expandedTaskParents = "expandedTaskParents"
        static let lastLogged = "lastLogged"
        static let quickEntryHotkey = "quickEntryHotkey"
        static let browserWidth = "browserWidth"
        static let layout = "layout"
        static let agendaPlacement = "agendaPlacement"
        static let notesLayout = "notesLayout"
        static let tasksLayout = "tasksLayout"
        static let agendaPanelClosed = "agendaPanelClosed"
        static let groupings = "groupings"
        static let dailyFolder = "dailyFolder"
        static let weekFolder = "weekFolder"
        static let weekNotesOff = "weekNotesOff"
        static let dailyTemplate = "dailyTemplate"
        static let weekTemplate = "weekTemplate"
    }

    init(defaults: any SettingsStore = UserDefaults.standard) {
        self.defaults = defaults
        integrations = IntegrationsStore(defaults: defaults)
        notifications = NotificationsStore(defaults: defaults)
        themeSet = defaults.string(forKey: Keys.themeSet).flatMap(ThemeSet.named) ?? .standard
        appearance = defaults.string(forKey: Keys.appearance).flatMap(Appearance.init) ?? .system
        usesSchemePerAppearance = defaults.bool(forKey: Keys.usesSchemePerAppearance)
        lightScheme = defaults.string(forKey: Keys.lightScheme).flatMap(Theme.named) ?? ThemeSet.standard.light
        darkScheme = defaults.string(forKey: Keys.darkScheme).flatMap(Theme.named) ?? ThemeSet.standard.dark
        foldedGroups = defaults.dictionary(forKey: Keys.foldedGroups) as? [String: [String]] ?? [:]
        autocomplete = Autocomplete(defaults.dictionary(forKey: Keys.autocomplete))
        haptics = !defaults.bool(forKey: Keys.hapticsOff)
        sidebarMode = defaults.string(forKey: Keys.sidebarMode).flatMap(SidebarMode.init) ?? .projects
        expandedTags = Set(defaults.stringArray(forKey: Keys.expandedTags) ?? [])
        expandedFolders = Set(defaults.stringArray(forKey: Keys.expandedFolders) ?? [])
        expandedTaskParents = Set(defaults.stringArray(forKey: Keys.expandedTaskParents) ?? [])
        groupings = defaults.dictionary(forKey: Keys.groupings) as? [String: String] ?? [:]
        let names = DailyNoteNames()
        dailyFolder = defaults.string(forKey: Keys.dailyFolder) ?? names.dailyFolder
        weekFolder = defaults.string(forKey: Keys.weekFolder) ?? names.weekFolder
        weekNotes = !defaults.bool(forKey: Keys.weekNotesOff)
        dailyTemplate = defaults.string(forKey: Keys.dailyTemplate)
        weekTemplate = defaults.string(forKey: Keys.weekTemplate)
        let width = defaults.double(forKey: Keys.browserWidth)
        browserWidth = width > 0 ? width : nil
        layout = defaults.string(forKey: Keys.layout).flatMap(WindowLayout.init) ?? .roomy
        agendaPlacement = defaults.string(forKey: Keys.agendaPlacement).flatMap(AgendaPlacement.init) ?? .left
        notesLayout = defaults.string(forKey: Keys.notesLayout).flatMap(NotesLayout.init) ?? .tree
        tasksLayout = defaults.string(forKey: Keys.tasksLayout).flatMap(TasksLayout.init) ?? .twoPane
        agendaPanelOpen = !defaults.bool(forKey: Keys.agendaPanelClosed)
        // Missing: the default. Stored `[:]`: cleared.
        if let stored = defaults.dictionary(forKey: Keys.quickEntryHotkey) {
            quickEntryHotkey = Hotkey(stored)
        } else {
            quickEntryHotkey = .quickEntryDefault
        }
        // After launch: the event store is slow to make.
        Task { updateIntegrations() }
    }

    // MARK: Folder

    /// Opens the saved folder, if there is one and it isn't open already (a reopened window calls this again).
    func start() async {
        guard vault == nil else { return }
        if let starting { return await starting.value }
        let task = Task { await openSavedFolder() }
        starting = task
        await task.value
        starting = nil
    }
    @ObservationIgnored private var starting: Task<Void, Never>?

    /// The saved folder's bookmark, as the folder picker gave it.
    var savedBookmark: Data? { defaults.data(forKey: Keys.bookmark) }

    /// Opens the saved folder if it isn't open, as when an intent launches the app, and says whether a folder is ready.
    func ready() async -> Bool {
        if state != .ready { await start() }
        return state == .ready
    }

    private func openSavedFolder() async {
        guard let bookmark = defaults.data(forKey: Keys.bookmark) else {
            state = .noFolder
            return
        }
        do {
            let resolved = try Vault.resolve(bookmark)
            if let refreshed = resolved.refreshed { defaults.set(refreshed, forKey: Keys.bookmark) }
            await open(resolved.folder)
            remember(resolved.refreshed ?? bookmark, at: resolved.folder)
        } catch {
            state = .failed(Self.couldNot("open the saved folder. It may have been moved or deleted", error))
        }
    }

    /// Saves a folder the user picked and opens it. `folder` is the security-scoped URL from the picker.
    func choose(_ folder: URL) async {
        let didStart = folder.startAccessingSecurityScopedResource()
        defer { if didStart { folder.stopAccessingSecurityScopedResource() } }
        let bookmark: Data
        do {
            bookmark = try Vault.bookmark(for: folder)
        } catch {
            state = .failed(Self.couldNot("keep access to “\(folder.lastPathComponent)”", error))
            return
        }
        await openVault(bookmark)
    }

    /// The Ta Da folder's iCloud container.
    nonisolated static let taDaContainerID = "iCloud.com.lobrenov.TaDa"
    /// The container's folder name under `Mobile Documents`.
    nonisolated static let taDaContainerFolder = taDaContainerID.replacingOccurrences(of: ".", with: "~")

    /// The Ta Da folder's container, or nil without iCloud. Tests replace it.
    @ObservationIgnored var taDaContainer: @Sendable () async -> URL? = {
        await Task.detached { FileManager.default.url(forUbiquityContainerIdentifier: AppModel.taDaContainerID) }.value
    }

    /// Opens the Ta Da folder, the container's `Documents`, making it if it's missing.
    func useTaDaFolder() async {
        guard let container = await taDaContainer() else {
            state = .failed("Sign in to iCloud to use the Ta Da folder.")
            return
        }
        let documents = container.appending(path: "Documents", directoryHint: .isDirectory)
        do {
            try await Task.detached { try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true) }.value
        } catch {
            state = .failed(Self.couldNot("make the Ta Da folder", error))
            return
        }
        await choose(documents)
    }

    /// Opens a remembered folder. The caller offers the folder picker for a missing one.
    func switchVault(to remembered: RememberedVault) async {
        guard !remembered.isMissing, !remembered.isOpen else { return }
        await openVault(remembered.bookmark)
    }

    /// Saves the open file and settings, then opens the folder `bookmark` points at and saves it as the folder to open.
    /// Does nothing while a folder is loading; a folder that can't be found leaves the open one as it is.
    private func openVault(_ bookmark: Data) async {
        guard state != .loading else { return }
        guard (try? Vault.resolve(bookmark)) != nil else {
            errorMessage = "Couldn’t open the folder. It may have been moved or deleted."
            reloadVaults()
            return
        }
        await saveBeforeQuitting()
        defaults.set(bookmark, forKey: Keys.bookmark)
        domain = .agenda
        await openSavedFolder()
    }

    /// Puts `folder` first in `vaults`.
    private func remember(_ bookmark: Data, at folder: URL) {
        reloadVaults()
        let path = folder.resolvingSymlinksInPath().path
        defaults.set([bookmark] + vaults.filter { $0.path != path }.map(\.bookmark), forKey: Keys.vaults)
        reloadVaults()
    }

    /// Reads `vaults` again, so a folder that went missing or came back shows as such.
    func reloadVaults() {
        let openPath = vault?.root.resolvingSymlinksInPath().path
        vaults = (defaults.array(forKey: Keys.vaults) as? [Data] ?? []).map { RememberedVault(bookmark: $0, openPath: openPath) }
    }

    /// Removes a folder other than the open one from `vaults`, leaving its files as they are.
    func forget(_ remembered: RememberedVault) {
        guard !remembered.isOpen else { return }
        defaults.set(vaults.filter { $0.bookmark != remembered.bookmark }.map(\.bookmark), forKey: Keys.vaults)
        reloadVaults()
    }

    private func open(_ folder: URL) async {
        accessedFolder?.stopAccessingSecurityScopedResource()
        accessedFolder = folder.startAccessingSecurityScopedResource() ? folder : nil
        let vault = Vault(root: folder)
        self.vault = vault
        // A plain list, one for every folder, goes to the first folder opened.
        let lists = defaults.dictionary(forKey: Keys.recentFiles)
        recentFiles = lists.map { $0[folder.resolvingSymlinksInPath().path] as? [String] ?? [] }
            ?? defaults.stringArray(forKey: Keys.recentFiles) ?? []
        selection = nil
        #if os(macOS)
        tabs = []
        frontTab = nil
        #endif
        multiSelection = []
        trashSelection = []
        attachmentSelection = []
        document = nil
        watcher = nil
        state = .loading
        // Dates first: anything that changes while the index loads shows up as changed on the next refresh.
        let dates = await Self.run { vault.modificationDates() }
        await loadSettings(from: vault)
        let loaded = await vault.load(dates.keys.sorted())
        // A file not downloaded yet is left out, so a refresh reads it once it arrives.
        fileDates = dates.filter { !loaded.notDownloaded.contains($0.key) }
        knownFolders = []
        updateIndex { $0 = VaultIndex(loaded.items) }
        isInICloud = await Self.run { FileManager.default.isUbiquitousItem(at: vault.root) }
        state = .ready
        #if os(macOS)
        restorePlace()
        backPages = []
        forwardPages = []
        #endif
        // The first screen doesn't need the folders, attachments and trash, so they load after it shows. A refresh that
        // runs meanwhile has the newer lists.
        let refreshes = refreshCount
        async let folders: Void = rescanFolders(vault)
        async let trashed = Self.run { vault.trashedItems() }
        async let trashedFiles = Self.run { vault.trashedAttachments() }
        async let attachmentPaths = Self.run { vault.attachmentPaths() }
        let scanned = await (trashed, trashedFiles, attachmentPaths)
        await folders
        if refreshCount == refreshes, self.vault?.root == vault.root {
            (trash, trashedAttachments, attachments) = scanned
            await reloadAttachmentGroups(vault, imagePaths: attachments)
        }
        #if os(iOS)
        await Self.run { vault.downloadPlaceholders() }
        #endif
        startWatching(vault)
        await logIfDue()
    }

    private func startWatching(_ vault: Vault) {
        watcher = VaultWatcher(root: vault.root) { [weak self] changed in
            Task { await self?.refresh(changed) }
        }
        isWatching = watcher != nil
    }

    #if os(iOS)
    /// Background app refresh: reads the saved folder's tasks and sets the badge and its schedule from them, leaving
    /// the open folder as it is. When that folder is open, only the files changed since the last scan are read.
    func refreshBadgeInBackground() async {
        guard notifications.showsBadge, let bookmark = defaults.data(forKey: Keys.bookmark),
              let folder = try? Vault.resolve(bookmark).folder else { return }
        let didStart = folder.startAccessingSecurityScopedResource()
        defer { if didStart { folder.stopAccessingSecurityScopedResource() } }
        let vault = Vault(root: folder)
        await Self.run { vault.downloadPlaceholders() }
        var index: VaultIndex
        if state == .ready, self.vault?.root.resolvingSymlinksInPath().path == vault.root.resolvingSymlinksInPath().path {
            let known = fileDates
            let changes = await Self.run { vault.changes(since: known) }
            index = self.index
            for path in changes.removed { index.remove(path) }
            for (path, item) in changes.changed {
                if let item { index.update(item) } else { index.remove(path) }
            }
        } else {
            index = await vault.loadIndex()
        }
        notifications.update(index.badgePlan(today: LocalDate(Date())))
    }

    /// Whether the app is in the background, where it can't answer file coordination.
    @ObservationIgnored private var isInBackground = false

    /// Saves unsaved edits, then stops presenting the folder and the open file, which a suspended app
    /// couldn't answer for.
    func enterBackground() async {
        isInBackground = true
        await savingImage?.value
        if document?.isDirty == true { await saveBeforeQuitting() }
        guard isInBackground else { return }
        watcher = nil
        present(nil)
    }

    /// Presents the folder and the open file again, and refreshes.
    func becomeActive() async {
        isInBackground = false
        if let vault, state == .ready {
            if watcher == nil { startWatching(vault) }
            if presenter == nil { present(document) }
        }
        await refresh()
    }
    #endif

    // MARK: Changes made outside Ta Da

    /// Brings the index and the open document up to date with the files on disk. Runs when the folder
    /// watcher fires (with the files it reported, `changed`) and when the app becomes active (nil: everything).
    /// Folders, attachments and the trash are scanned again only when `changed` or the Markdown files' changes
    /// call for it. Calls during a refresh fold into one more pass, so each call returns after a pass that
    /// started after it.
    func refresh(_ changed: Set<URL>? = nil) async {
        guard let vault else { return }
        refreshScope.formUnion(vault.refreshScope(for: changed))
        if let refreshing {
            refreshAgain = true
            await refreshing.value
            return
        }
        let task = Task {
            // Cleared straight after the last check of `refreshAgain`, so any later call starts a new refresh.
            defer { refreshing = nil }
            repeat {
                refreshAgain = false
                let scope = refreshScope
                refreshScope = []
                let epoch = attachmentEpoch
                #if os(iOS)
                await Self.run { vault.downloadPlaceholders() }
                #endif
                let known = fileDates, presenter = presenter
                let changes = await Self.run { vault.changes(since: known, presenter: presenter) }
                guard self.vault?.root == vault.root else { return }
                fileDates = changes.dates
                await apply(changes, from: vault)
                await loadSettings(from: vault, ifChanged: true)
                let filesChanged = !changes.isEmpty || scope.contains(.other)
                if filesChanged { await rescanFolders(vault) }
                if scope.contains(.trash) {
                    trash = await Self.run { vault.trashedItems() }
                    trashedAttachments = await Self.run { vault.trashedAttachments() }
                    trashSelection.formIntersection(trash.map(\.id) + trashedAttachments.map(\.id))
                }
                guard filesChanged || scope.contains(.trash) else {
                    multiSelection = multiSelection.filter { index[$0] != nil }
                    continue
                }
                refreshCount += 1
                let attachments = await Self.run { vault.attachmentPaths() }
                guard epoch == attachmentEpoch else { continue }
                if attachments != self.attachments { self.attachments = attachments }
                await reloadAttachmentGroups(vault, imagePaths: attachments)
                guard epoch == attachmentEpoch else { continue }
                attachmentSelection.formIntersection((attachmentGroups.candidates + attachmentGroups.inUse).map(\.id))
                multiSelection = multiSelection.filter { index[$0] != nil }
            } while refreshAgain
        }
        refreshing = task
        await task.value
    }

    /// Takes the settings from the folder's file. Each missing one is this device's earlier value, then (for the daily
    /// folder and template) Obsidian's Daily notes setting, then the default. With `ifChanged`, nothing happens unless the
    /// file changed since it was last read or written, and not while a write is pending.
    private func loadSettings(from vault: Vault, ifChanged: Bool = false) async {
        if ifChanged {
            let date = await Self.run { vault.modificationDate(of: Vault.settingsPath) }
            guard date != settingsDate, pendingSettingsWrites == 0 else { return }
        }
        let (file, obsidian, date) = await Self.run {
            (vault.readSettings(), vault.readObsidianDailyNotes(), vault.modificationDate(of: Vault.settingsPath))
        }
        guard self.vault?.root == vault.root, !ifChanged || pendingSettingsWrites == 0 else { return }
        settingsDate = date
        isApplyingSettings = true
        defer { isApplyingSettings = false }
        let names = DailyNoteNames()
        let theme = file.theme, daily = file.dailyNotes
        themeSet = theme.themeSet.map { ThemeSet.named($0) ?? .standard }
            ?? defaults.string(forKey: Keys.themeSet).flatMap(ThemeSet.named) ?? .standard
        usesSchemePerAppearance = theme.usesSchemePerAppearance ?? defaults.bool(forKey: Keys.usesSchemePerAppearance)
        lightScheme = theme.lightScheme.map { Theme.named($0) ?? ThemeSet.standard.light }
            ?? defaults.string(forKey: Keys.lightScheme).flatMap(Theme.named) ?? ThemeSet.standard.light
        darkScheme = theme.darkScheme.map { Theme.named($0) ?? ThemeSet.standard.dark }
            ?? defaults.string(forKey: Keys.darkScheme).flatMap(Theme.named) ?? ThemeSet.standard.dark
        var autocomplete = Autocomplete(defaults.dictionary(forKey: Keys.autocomplete))
        let typed = file.autocomplete
        autocomplete.brackets = typed.brackets ?? autocomplete.brackets
        autocomplete.formatting = typed.formatting ?? autocomplete.formatting
        autocomplete.wikiLinks = typed.wikiLinks ?? autocomplete.wikiLinks
        autocomplete.tags = typed.tags ?? autocomplete.tags
        self.autocomplete = autocomplete
        taskLinkBoxes = file.taskLinkBoxes ?? true
        noteSubtasks = file.noteSubtasks ?? false
        dailyFolder = daily.dailyFolder ?? defaults.string(forKey: Keys.dailyFolder) ?? obsidian.dailyFolder ?? names.dailyFolder
        weekFolder = daily.weekFolder ?? defaults.string(forKey: Keys.weekFolder) ?? names.weekFolder
        weekNotes = daily.weekNotes ?? !defaults.bool(forKey: Keys.weekNotesOff)
        dailyTemplate = daily.dailyTemplate ?? defaults.string(forKey: Keys.dailyTemplate) ?? obsidian.dailyTemplate
        weekTemplate = daily.weekTemplate ?? defaults.string(forKey: Keys.weekTemplate)
    }

    /// Writes all the settings to the folder's file, keeping its other keys. Does nothing while the file is being
    /// loaded or without a folder.
    private func saveSettings() {
        guard !isApplyingSettings, let vault else { return }
        let daily = VaultSettings.DailyNotes(dailyFolder: dailyFolder, dailyTemplate: .some(dailyTemplate), weekNotes: weekNotes,
                                             weekFolder: weekFolder, weekTemplate: .some(weekTemplate))
        let theme = VaultSettings.Theme(themeSet: themeSet.name, usesSchemePerAppearance: usesSchemePerAppearance,
                                        lightScheme: lightScheme.name, darkScheme: darkScheme.name)
        let typed = VaultSettings.Autocomplete(brackets: autocomplete.brackets, formatting: autocomplete.formatting,
                                               wikiLinks: autocomplete.wikiLinks, tags: autocomplete.tags)
        let boxes = taskLinkBoxes, subtasks = noteSubtasks
        let previous = settingsSaving
        pendingSettingsWrites += 1
        settingsSaving = Task {
            await previous?.value
            do {
                let date = try await Self.run {
                    try vault.writeSettings(dailyNotes: daily, theme: theme, autocomplete: typed, taskLinkBoxes: boxes,
                                         noteSubtasks: subtasks)
                    return vault.modificationDate(of: Vault.settingsPath)
                }
                if self.vault?.root == vault.root, pendingSettingsWrites == 1 { settingsDate = date }
            } catch {
                errorMessage = Self.couldNot("save the settings", error)
            }
            pendingSettingsWrites -= 1
        }
    }

    /// Returns once the settings written so far are in the file.
    func finishSavingSettings() async {
        await settingsSaving?.value
    }

    private func apply(_ changes: VaultChanges, from vault: Vault) async {
        guard !changes.isEmpty else { return }
        let open = document
        updateIndex { index in
            for path in changes.removed where path != open?.path { index.remove(path) }
            for (path, item) in changes.changed where path != open?.path {
                if let item { index.update(item) } else { index.remove(path) }
            }
        }
        guard let open else { return }
        if changes.removed.contains(open.path) {
            if open.isDirty {
                open.isRemovedOnDisk = true
            } else {
                updateIndex { $0.remove(open.path) }
                if selection == open.path { selection = nil }
            }
        } else if changes.changed.keys.contains(open.path) {
            await reload(open, from: vault)
        }
    }

    /// Takes the file's new text if there are no unsaved edits; otherwise keeps them and asks.
    private func reload(_ document: OpenDocument, from vault: Vault) async {
        let path = document.path, presenter = presenter
        let loaded = try? await Self.run { (try vault.read(path, presenter: presenter), vault.modificationDate(of: path)) }
        guard let (disk, modified) = loaded else { return }
        document.conflicts = await Self.run { Conflicts.versions(of: vault.url(for: path)) }
        guard disk != document.savedText else { return }
        if document.isDirty, disk != document.text {
            document.diskText = disk
        } else {
            document.savedText = disk
            document.modified = modified
            document.text = disk
        }
    }

    /// Keeps the unsaved edits and overwrites the other app's change.
    func keepMine(_ document: OpenDocument) async {
        guard let disk = document.diskText else { return }
        document.savedText = disk
        document.diskText = nil
        await save(document)
    }

    /// Drops the unsaved edits and shows the file as the other app left it.
    func useTheirs(_ document: OpenDocument) {
        guard let disk = document.diskText else { return }
        document.diskText = nil
        document.savedText = disk
        document.text = disk
    }

    /// Writes a file that was deleted outside Ta Da back, with the unsaved edits.
    /// When another file is at its path by then, it's saved under a numbered name and the document follows it.
    func saveAgain(_ document: OpenDocument) async {
        guard let vault else { return }
        do {
            let text = document.text, path = document.path
            let (saved, modified, returned) = try await Self.run { () throws -> (String, Date?, Item?) in
                do {
                    try CoordinatedFileIO.create(text, at: vault.url(for: path))
                    return (path, vault.modificationDate(of: path), nil)
                } catch let error as CocoaError where error.code == .fileWriteFileExists {
                    let saved = try vault.create(text, in: Vault.folder(of: path), title: Item.title(ofPath: path))
                    return (saved, vault.modificationDate(of: saved), try? vault.load(path))
                }
            }
            if saved != path {
                followTabs(path, to: saved)
                updateIndex { index in
                    if let returned { index.update(returned) } else { index.remove(path) }
                }
                followPointers(path, to: saved)
            }
            document.modified = modified
            document.savedText = document.text
            document.isRemovedOnDisk = false
            if let item = document.item { updateIndex { $0.update(item) } }
            present(document)
        } catch {
            errorMessage = Self.couldNot("save “\(Item.title(ofPath: document.path))”", error)
        }
    }

    /// Lets a file that was deleted outside Ta Da go, with its unsaved edits.
    func discardRemoved(_ document: OpenDocument) {
        document.savedText = document.text
        updateIndex { $0.remove(document.path) }
        if selection == document.path { selection = nil }
    }

    /// Keeps the file as it is and discards iCloud's other versions.
    func keepCurrentVersion(_ document: OpenDocument) async {
        guard let vault else { return }
        let url = vault.url(for: document.path)
        do {
            try await Self.run { try Conflicts.keepCurrent(url) }
            document.conflicts = []
        } catch {
            errorMessage = Self.couldNot("resolve the conflict", error)
        }
    }

    /// Replaces the file with one of iCloud's other versions. Unsaved edits go to a copy first.
    func adopt(_ version: ConflictVersion, for document: OpenDocument) async {
        guard let vault else { return }
        await keepUnsavedEdits(of: document)
        guard !document.isDirty else { return }
        let url = vault.url(for: document.path)
        do {
            let text = try await Self.run { try Conflicts.adopt(version, at: url) }
            document.conflicts = []
            document.diskText = nil
            document.savedText = text
            document.text = text
        } catch {
            errorMessage = Self.couldNot("use the other version", error)
        }
    }

    /// Does file work off the main actor.
    @concurrent nonisolated private static func run<T: Sendable>(_ work: @Sendable () throws -> T) async rethrows -> T {
        try work()
    }

    /// "Ta Da couldn’t <action>. (<the error>)"
    private static func couldNot(_ action: String, _ error: any Error) -> String {
        "Ta Da couldn’t \(action). (\(error.localizedDescription))"
    }

    // MARK: Navigation

    /// A file or domain an intent asked to show, or a new task a widget or control asked for.
    enum OpenRequest: Equatable {
        case file(String)
        case domain(Domain)
        case newTask
    }
    /// On iPhone, the request the tabs show next; on the Mac, a new task Quick Entry opens for. Nil once shown.
    var openRequest: OpenRequest?

    /// Shows what an intent asked for: on the Mac in the window (a new task through `openRequest`), on iPhone through
    /// `openRequest`.
    func reveal(_ request: OpenRequest) {
        #if os(macOS)
        switch request {
        case let .file(path): switchTo(path)
        case let .domain(domain): show(domain)
        case .newTask: openRequest = .newTask
        }
        #else
        openRequest = request
        #endif
    }

    /// Shows a domain from the sidebar or a menu, ending any search.
    func show(_ domain: Domain) {
        searchText = ""
        #if os(macOS)
        // The Agenda in its panel opens the panel.
        if domain == .agenda, agendaInSidePanel { return agendaPanelOpen = true }
        #endif
        self.domain = domain
    }

    /// A sidebar click on the project or area at `path`: its browser, or its file when the browser is already showing
    /// and from its file back to the browser.
    func pickProjectOrArea(_ domain: Domain) {
        #if os(macOS)
        // From a rail's root list, the open project or area shows its page again.
        if layout.hasRail, listAtRoot, self.domain == domain, !isSearching { return listAtRoot = false }
        #endif
        switch domain {
        case let .project(path), let .area(path):
            if self.domain == domain, !isSearching {
                selection = selection == path ? nil : path
                return
            }
        default: break
        }
        show(domain)
    }

    var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// ↑/↓: selects the task `offset` places away in the list on screen, or its first or last task when
    /// none is selected. False when there's no list or no task that way.
    @discardableResult
    func moveSelection(by offset: Int) -> Bool {
        guard let paths = arrowKeyList?.paths, !paths.isEmpty else { return false }
        let current = selection ?? (picked.isEmpty ? nil : selectionAnchor)
        let next = current.flatMap { paths.firstIndex(of: $0) }.map { $0 + offset } ?? (offset > 0 ? 0 : paths.count - 1)
        guard paths.indices.contains(next) else { return false }
        selectOnly(paths[next])
        return true
    }

    /// Shift-click: picks every task in the list on screen from the anchor to `path`.
    func extendSelection(to path: String) {
        guard let paths = arrowKeyList?.paths, let end = paths.firstIndex(of: path),
              let start = (selectionAnchor ?? selection).flatMap({ paths.firstIndex(of: $0) }) else {
            selectOnly(path)
            return
        }
        pick(Set(paths[min(start, end)...max(start, end)]))
    }

    /// ⌘-click: adds `path` to the picked tasks, or takes it out.
    func toggleSelection(_ path: String) {
        var picked = picked
        if picked.remove(path) == nil { picked.insert(path) }
        pick(picked)
        selectionAnchor = path
    }

    /// A plain click: opens the file, or in Trash picks just this one.
    func selectOnly(_ path: String) {
        if domain == .trash {
            trashSelection = [path]
            selectionAnchor = path
        } else if domain == .attachments {
            attachmentSelection = [path]
            selectionAnchor = path
        } else {
            selection = path
        }
    }

    func clearMultiSelection() {
        multiSelection = []
    }

    /// ⌘A in a list: picks `paths`, one opening as a plain click does.
    func pickAll(_ paths: [String]) {
        pick(Set(paths))
    }

    /// Drops picked tasks that the list on screen no longer shows (a filter hid them, or they moved away).
    func keepPicked(in paths: [String]) {
        multiSelection.formIntersection(paths)
    }

    /// Whether a row shows as selected: the open file, or one of the picked tasks or trashed files.
    func isSelected(_ path: String) -> Bool {
        selection == path || multiSelection.contains(path) || trashSelection.contains(path) || attachmentSelection.contains(path)
    }

    /// The rows a click starts from: the picked trashed files in Trash, else the picked tasks or the open one.
    /// The menu bar's Reveal in Finder shows them.
    var picked: Set<String> {
        if domain == .trash { return trashSelection }
        if domain == .attachments { return attachmentSelection }
        return multiSelection.isEmpty ? Set([selection].compactMap { $0 }) : multiSelection
    }

    /// In Trash, the picked files. Elsewhere one task opens in the document pane; several show as picked
    /// with the pane empty.
    private func pick(_ paths: Set<String>) {
        if domain == .trash {
            trashSelection = paths
        } else if domain == .attachments {
            attachmentSelection = paths
        } else if paths.count == 1, let path = paths.first {
            selection = path
        } else {
            selection = nil
            multiSelection = paths
        }
    }

    /// Shows a file: a project or area opens as its own page in its domain; a task opens beside the current list; a note
    /// opens in its folder.
    func open(_ path: String) {
        guard let item = index[path] else { return }
        switch item.properties.kind {
        case .project: domain = .project(path)
        case .area: domain = .area(path)
        case .note: domain = .folder(Vault.folder(of: path))
        case .task: break
        }
        selection = path
    }

    /// Follows a link to a file: a logged file opens in the Logbook; a project or area opens as its own page; a task
    /// opens in its project's or area's page, or in Loose tasks; a note opens in its folder.
    func openLink(to path: String) {
        guard let item = index[path] else { return }
        if item.isLogged {
            domain = .logbook
            selection = path
            return
        }
        if item.properties.kind == .task {
            let parent = index.parent(of: item)
            domain = switch parent?.properties.kind {
            case .project: .project(parent!.path)
            case .area: .area(parent!.path)
            default: .loose
            }
        }
        open(path)
    }

    /// The quick switcher's ↵: a project or area that isn't logged shows its browser; anything else opens as a link.
    func switchTo(_ path: String) {
        guard let item = index[path], !item.isLogged else { return openLink(to: path) }
        switch item.properties.kind {
        case .project: show(.project(path))
        case .area: show(.area(path))
        case .task, .note: return openLink(to: path)
        }
        if selection == path { selection = nil }
    }

    /// The path of the project or area whose page is showing.
    var domainPath: String? {
        switch domain {
        case let .project(path), let .area(path): path
        default: nil
        }
    }

    /// The project or area whose page is showing.
    var domainParent: Item? { domainPath.flatMap { index[$0] } }

    // MARK: The open document

    /// Reads the selected file into `document`, saving the previous one first.
    private func loadSelection() async {
        guard let vault, document?.path != selection else { return }
        if let previous = document {
            await save(previous)
            await keepUnsavedEdits(of: previous)
        }
        guard let path = selection else {
            document = nil
            return
        }
        do {
            let presenter = presenter
            let (text, modified) = try await Self.run { (try vault.read(path, presenter: presenter), vault.modificationDate(of: path)) }
            guard selection == path, document?.path != path else { return }
            let document = OpenDocument(path: path, text: text, modified: modified)
            document.onChange = { [weak self, weak document] in
                if let self, let document { self.documentChanged(document) }
            }
            self.document = document
            documentError = nil
            recentFiles = Array(([path] + recentFiles.filter { $0 != path }).prefix(9))
            document.conflicts = await Self.run { Conflicts.versions(of: vault.url(for: path)) }
        } catch {
            guard selection == path else { return }
            document = nil
            documentError = Self.couldNot("open “\(Item.title(ofPath: path))”", error)
        }
    }

    private func documentChanged(_ document: OpenDocument) {
        if let item = document.item {
            // Ticking a subtask in Ta Da starts a Not Started task; a reload from disk has no unsaved edits.
            if document.isDirty, let previous = index[item.path], Completion.startsTask(item, previous: previous) {
                document.text = Completion.setStatus(.doing, in: document.text, today: today)
                return
            }
            if index[item.path] != item { updateIndex(replacing: item) }
        } else if index[document.path] != nil {
            updateIndex { $0.remove(document.path) }
        }
        pendingSave?.cancel()
        pendingSave = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            await self?.save(document)
        }
    }

    /// Presents the open document's file (see `FilePresenter`): another app's coordinated read saves the
    /// edits first, and a coordinated move or rename is followed.
    private func present(_ document: OpenDocument?) {
        if let presenter { NSFileCoordinator.removeFilePresenter(presenter) }
        presenter = nil
        #if os(iOS)
        if isInBackground { return }  // `becomeActive` presents again
        #endif
        guard let document, let vault else { return }
        let presenter = FilePresenter(
            url: vault.url(for: document.path),
            save: { @MainActor [weak self, weak document] in
                if let self, let document { await self.save(document) }
            },
            moved: { @MainActor [weak self, weak document] in
                if let self, let document { self.documentMoved(document) }
            }
        )
        NSFileCoordinator.addFilePresenter(presenter)
        self.presenter = presenter
    }

    /// Follows the open file to where another app moved or renamed it, if that's still a Markdown file in
    /// the folder; anywhere else `refresh()` finds it gone. Ta Da's own renames arrive here too, and following
    /// one twice changes nothing.
    private func documentMoved(_ document: OpenDocument) {
        guard let vault, document === self.document, let url = presenter?.presentedItemURL,
              let newPath = vault.path(of: url), newPath != document.path else { return }
        follow(document.path, to: newPath, items: [Item(parsing: document.text, path: newPath)].compactMap { $0 })
        document.isRemovedOnDisk = false
    }

    /// Writes the document if it has unsaved changes. Saves run one after another.
    func save(_ document: OpenDocument) async {
        let previous = saving
        let task = Task {
            await previous?.value
            await write(document)
        }
        saving = task
        await task.value
    }

    /// Writes unsaved edits, unless another app changed or removed the file since Ta Da read it:
    /// then nothing is written and the document asks what to keep.
    private func write(_ document: OpenDocument) async {
        guard let vault, document.isDirty, document.diskText == nil, !document.isRemovedOnDisk else { return }
        let text = document.text, path = document.path, expected = document.savedText, presenter = presenter
        do {
            let result = try await Self.run { () throws -> WriteResult in
                guard FileManager.default.fileExists(atPath: vault.url(for: path).path(percentEncoded: false)) else { return .missing }
                if let disk = try vault.write(text, to: path, ifUnchangedFrom: expected, presenter: presenter) { return .changed(disk) }
                return .written(vault.modificationDate(of: path))
            }
            switch result {
            case let .written(modified):
                document.savedText = text
                document.modified = modified
                if let modified { fileDates[path] = modified }
            case let .changed(disk):
                document.diskText = disk
            case .missing:
                document.isRemovedOnDisk = true
            }
        } catch {
            errorMessage = Self.couldNot("save “\(Item.title(ofPath: path))”", error)
        }
    }

    /// When unsaved edits couldn't be saved (the file changed or went away outside Ta Da) and the document
    /// is being left, writes them to a new file beside it so nothing is lost.
    private func keepUnsavedEdits(of document: OpenDocument) async {
        guard let vault, document.isDirty else { return }
        let path = document.path, text = document.text
        let title = document.isRemovedOnDisk ? Item.title(ofPath: path) : "\(Item.title(ofPath: path)) (unsaved edits)"
        do {
            let copy = try await Self.run { try vault.create(text, in: Vault.folder(of: path), title: title) }
            if let item = Item(parsing: text, path: copy) { updateIndex { $0.update(item) } }
            document.savedText = text
            errorMessage = "“\(Item.title(ofPath: path))” changed outside Ta Da while you were editing it, so your edits were saved as “\(Item.title(ofPath: copy))”."
        } catch {
            errorMessage = Self.couldNot("keep your edits to “\(Item.title(ofPath: path))”", error)
        }
    }

    /// Saves the open document before the app quits or goes to the background, after any save already under way and
    /// any pasted image being written. If another app changed or removed the file meanwhile, the edits go to a copy instead.
    func saveBeforeQuitting() async {
        await finishSavingSettings()
        await savingImage?.value
        guard let document else { return }
        await save(document)
        await keepUnsavedEdits(of: document)
    }

    private enum WriteResult: Sendable {
        case written(Date?)
        /// Another app changed the file; this is its text.
        case changed(String)
        case missing
    }

    // MARK: Place

    /// Where the app was in the open folder, as JSON, kept per folder: on the Mac the domain and open file, on
    /// iPhone the tab and its screens. The folder opens there again.
    var savedPlace: Data? {
        get {
            guard let root = vault?.root else { return nil }
            return defaults.dictionary(forKey: Keys.places)?[root.resolvingSymlinksInPath().path] as? Data
        }
        set {
            guard let root = vault?.root else { return }
            var places = defaults.dictionary(forKey: Keys.places) ?? [:]
            places[root.resolvingSymlinksInPath().path] = newValue
            defaults.set(places, forKey: Keys.places)
        }
    }

    /// Whether the folder still has what `domain` shows.
    func exists(_ domain: Domain) -> Bool {
        switch domain {
        case .project(let path), .area(let path): index[path] != nil
        case .folder(let path): path.isEmpty || index.items.keys.contains { $0.hasPrefix(path + "/") }
        case .agenda, .loose, .logbook, .attachments, .trash, .tag: true
        }
    }

    #if os(macOS)
    private struct Place: Codable {
        var domain: Domain
        var selection: String?
        var tabs: [String]?
        /// The tab a plain open fills.
        var front: String?
    }

    private func savePlace() {
        guard state == .ready else { return }
        savedPlace = try? JSONEncoder().encode(Place(domain: domain, selection: selection, tabs: tabs, front: frontTab.map { tabs[$0] }))
    }

    /// Shows the domain, tabs and file the folder was last left on, where they're still there.
    private func restorePlace() {
        guard let data = savedPlace, let place = try? JSONDecoder().decode(Place.self, from: data) else { return }
        if exists(place.domain) { domain = place.domain }
        tabs = (place.tabs ?? []).filter { index[$0] != nil }
        frontTab = place.front.flatMap { tabs.firstIndex(of: $0) }
        if let path = place.selection, index[path] != nil { selection = path }
    }

    // MARK: Tabs

    /// Opens `path` in a new tab after the foreground one, or brings its tab forward. A background tab leaves the
    /// foreground tab in front and opens after the background tabs opened from it, in the order they were opened.
    func openInNewTab(_ path: String, background: Bool) {
        guard index[path] != nil else { return }
        if !tabs.contains(path) {
            let after = background ? lastBackgroundTab.flatMap { tabs.firstIndex(of: $0) } ?? frontTab : frontTab
            let at = after.map { $0 + 1 } ?? tabs.count
            tabs.insert(path, at: at)
            if let front = frontTab, front >= at { frontTab = front + 1 }
            if background { lastBackgroundTab = path }
        }
        if !background { selection = path }
        savePlace()
    }

    /// Closes the tab at `index`; closing the foreground tab shows its neighbour, the next one or else the one before.
    func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        let shown = selection == tabs[index]
        tabs.remove(at: index)
        if let front = frontTab {
            if front > index { frontTab = front - 1 } else if front == index { frontTab = tabs.isEmpty ? nil : min(index, tabs.count - 1) }
        }
        if shown { selection = frontTab.map { tabs[$0] } }
        savePlace()
    }

    /// Moves the tab at `from` to `to`, the foreground tab staying in front.
    func moveTab(from: Int, to: Int) {
        guard from != to, tabs.indices.contains(from), tabs.indices.contains(to) else { return }
        let front = frontTab.map { tabs[$0] }
        tabs.insert(tabs.remove(at: from), at: to)
        frontTab = front.flatMap { tabs.firstIndex(of: $0) }
        savePlace()
    }

    /// ⌘W: closes the foreground tab and gives true, or false when there's none, for the window to close.
    func closeForegroundTab() -> Bool {
        guard let front = frontTab else { return false }
        closeTab(at: front)
        return true
    }

    /// ⇧⌘W: closes every tab.
    func closeAllTabs() {
        tabs = []
        frontTab = nil
        lastBackgroundTab = nil
        selection = nil
        savePlace()
    }

    /// ⌃Tab and ⌃⇧Tab: brings the tab `offset` places along forward, wrapping at the ends.
    func stepTab(by offset: Int) {
        guard !tabs.isEmpty else { return }
        let from = frontTab ?? 0
        selection = tabs[((from + offset) % tabs.count + tabs.count) % tabs.count]
    }

    /// The file just shown takes its own tab forward, or the place of the foreground tab's file, or a new tab.
    private func fillFrontTab(with path: String) {
        lastBackgroundTab = nil
        if let open = tabs.firstIndex(of: path) {
            frontTab = open
        } else if let front = frontTab {
            tabs[front] = path
        } else {
            tabs.append(path)
            frontTab = tabs.count - 1
        }
    }

    /// Points the tabs at a moved file.
    private func followTabs(_ path: String, to newPath: String) {
        if let open = tabs.firstIndex(of: path) { tabs[open] = newPath }
    }

    /// Shows the quick switcher; from the tab strip's +, its pick opens in a new tab.
    func showQuickSwitcher(inNewTab: Bool) {
        quickSwitcherOpensInNewTab = inNewTab
        quickSwitcherRequest += 1
    }

    /// The quick switcher's pick: in a new foreground tab when the + showed it, else as `switchTo`.
    func openFromQuickSwitcher(_ path: String) {
        if quickSwitcherOpensInNewTab { openInNewTab(path, background: false) } else { switchTo(path) }
    }

    // MARK: Back and Forward

    /// Back (⌘[): the browser page shown before this one, leaving this one for Forward.
    func goBack() {
        guard let page = backPages.popLast() else { return }
        forwardPages.append(domain)
        revisit(page)
    }

    /// Forward (⌘]): the page Back left.
    func goForward() {
        guard let page = forwardPages.popLast() else { return }
        backPages.append(domain)
        revisit(page)
    }

    private func revisit(_ page: Domain) {
        isRevisiting = true
        show(page)
        isRevisiting = false
    }

    /// Closes the tabs whose file is gone. A plain open after the foreground tab closed this way takes a new tab.
    private func closeTabsOfMissingFiles() {
        guard tabs.contains(where: { index[$0] == nil }) else { return }
        let front = frontTab.map { tabs[$0] }
        tabs = tabs.filter { index[$0] != nil }
        frontTab = front.flatMap { tabs.firstIndex(of: $0) }
    }
    #else
    private func followTabs(_ path: String, to newPath: String) {}
    #endif

    // MARK: Undo

    /// The window's undo manager: completing, moving, deleting and property changes register on it.
    @ObservationIgnored var undoManager: UndoManager?
    /// The last undoable change that offers Undo in a toast.
    var undoToast: UndoToast?
    struct UndoToast: Equatable, Identifiable {
        let id = UUID()
        let message: String
        /// The undo manager's name for the change; the toast's Undo button is on while it's the one to undo. Nil
        /// for a toast without Undo.
        let actionName: String?
    }

    /// What an undoable change did to the folder.
    enum UndoChange: Sendable {
        case text(path: String, TextChange)
        case moved([FileMove])
    }

    /// The changes of the undoable action running in a task.
    final class UndoRecorder {
        var changes: [UndoChange] = []
    }

    nonisolated private enum UndoRecording {
        @TaskLocal static var recorder: UndoRecorder?
    }

    /// Runs `action` as one undo step named `name`, then shows `toast` when it changed something. An action run
    /// inside another is part of the outer one's step.
    func undoable(_ name: String, toast: String? = nil, _ action: () async -> Void) async {
        guard UndoRecording.recorder == nil else { return await action() }
        let recorder = UndoRecorder()
        await UndoRecording.$recorder.withValue(recorder) { await action() }
        guard !recorder.changes.isEmpty else { return }
        registerUndo(of: recorder, name: name)
        if let toast { undoToast = UndoToast(message: toast, actionName: name) }
    }

    /// Adds `change` to the undoable action running in this task, if any.
    private func record(_ change: UndoChange) {
        UndoRecording.recorder?.changes.append(change)
    }

    /// Registers undoing `step`'s changes. Undoing registers redoing them, with the changes the undo makes.
    private func registerUndo(of step: UndoRecorder, name: String) {
        undoManager?.registerUndo(withTarget: self) { model in
            let undone = UndoRecorder()
            model.registerUndo(of: undone, name: name)
            Task { await model.reverse(step.changes, into: undone) }
        }
        undoManager?.setActionName(name)
        undoToast = nil
    }

    /// Reverses `changes`, last first, adding the changes that reverse them to `recorder`. A file whose changed lines
    /// have changed since, or that has gone, is left as it is.
    private func reverse(_ changes: [UndoChange], into recorder: UndoRecorder) async {
        guard let vault else { return }
        undoToast = nil
        var skipped = 0
        for change in changes.reversed() {
            switch change {
            case .text(let path, let change):
                if let document, document.path == path {
                    guard let text = change.undone(in: document.text) else { skipped += 1; continue }
                    document.text = text
                    recorder.changes.append(.text(path: path, change.inverse))
                    continue
                }
                let result = try? await Self.run { () throws -> (Item?, Bool) in
                    var undone = false
                    let item = try vault.update(path) { text in
                        guard let text = change.undone(in: text) else { return text }
                        undone = true
                        return text
                    }
                    return (item, undone)
                }
                guard let (item, undone) = result, undone else { skipped += 1; continue }
                updateIndex { if let item { $0.update(item) } else { $0.remove(path) } }
                recorder.changes.append(.text(path: path, change.inverse))
            case .moved(let moves):
                if let back = try? await Self.run({ try vault.moveBack(moves) }) {
                    recorder.changes.append(.moved(back))
                } else {
                    skipped += moves.count
                }
            }
        }
        if skipped > 0 {
            errorMessage = skipped == 1 ? "1 file changed since, so it wasn’t undone." : "\(skipped) files changed since, so they weren’t undone."
        }
        await refresh()
    }

    // MARK: Editing files

    /// Completes an open task or reopens a done or cancelled one. Only `status` and `completedDate` change. A project
    /// goes through `setStatus(_:in:)`, which asks first when it has open tasks.
    func toggleCompletion(_ item: Item) async {
        await undoable(item.properties.status.isClosed ? "Reopen" : "Complete", toast: item.properties.status.isClosed ? nil : "Completed “\(item.title)”") {
            guard item.properties.kind != .note else { return }
            if item.properties.kind == .project {
                return await setStatus(item.properties.status.isClosed ? .notStarted : .done, in: item.path)
            }
            let today = today, fallback = item.properties.status
            await edit(item.path) { text in
                Completion.toggle(Item(parsing: text, path: item.path)?.properties.status ?? fallback, in: text, today: today)
            }
            guard let now = index[item.path],
                  case .changes(let changes, let unlog) = StatusRules.plan(now.properties.status, for: item, in: index) else { return }
            // The plan's first change is the task's own, made above from the file's status.
            await apply(Array(changes.dropFirst()), unlog: unlog)
        }
    }

    /// Applies a text change to one file, then patches the index. The open document is changed in memory
    /// and saved after a pause; any other file in a single coordinated read and write.
    func edit(_ path: String, _ transform: @escaping @Sendable (String) -> String) async {
        if let document, document.path == path {
            let before = document.text
            document.text = transform(document.text)
            // The Mac's Source editor takes the change as an undo step of its own.
            #if os(macOS)
            if isSourceMode { return }
            #endif
            record(.text(path: path, TextChange(from: before, to: document.text)))
            return
        }
        guard let vault else { return }
        do {
            let (item, change) = try await Self.run { () throws -> (Item?, TextChange?) in
                var change: TextChange?
                let item = try vault.update(path) { text in
                    let edited = transform(text)
                    change = TextChange(from: text, to: edited)
                    return edited
                }
                return (item, change)
            }
            if let change { record(.text(path: path, change)) }
            updateIndex { if let item { $0.update(item) } else { $0.remove(path) } }
        } catch {
            errorMessage = Self.couldNot("save “\(Item.title(ofPath: path))”", error)
        }
    }

    /// Sets one frontmatter property, or empties it when `value` is nil.
    func setProperty(_ key: String, to value: PropertyValue?, in path: String) async {
        await undoable("Change \(key)") {
            await edit(path) { text in
                value.map { FrontmatterEditor.set(key, to: $0, in: text) } ?? FrontmatterEditor.clear(key, in: text)
            }
        }
    }

    /// Sets the status by `StatusRules`; Done and Cancelled also set `completedDate`, anything else clears it. Completing
    /// or cancelling a project that has open tasks asks first through `completionConfirmation`. A reopened task sets its
    /// Done or Cancelled project to Doing; a logged file that's reopened goes back to `Ta Da/tasks/` or `Ta Da/projects/`.
    func setStatus(_ status: Status, in path: String) async {
        await undoable("Set Status", toast: status.isClosed ? "\(status == .done ? "Completed" : "Cancelled") “\(Item.title(ofPath: path))”" : nil) {
            if editDraft(path, { $0.status = status }) { return }
            guard let item = index[path] else { return await apply([StatusChange(path: path, status: status)], unlog: nil) }
            switch StatusRules.plan(status, for: item, in: index) {
            case .ask(let question):
                ask(CompletionConfirmation(project: question.project, status: question.status, tasks: question.tasks))
            case .changes(let changes, let unlog):
                await apply(changes, unlog: unlog)
            }
        }
    }

    /// Sets each change's status in order, then puts back `unlog`'s logged files and sets its `doing` files to Doing.
    private func apply(_ changes: [StatusChange], unlog: UnlogRequest?) async {
        let today = today
        for change in changes {
            await edit(change.path) { Completion.setStatus(change.status, in: $0, today: today) }
        }
        guard let unlog, let first = unlog.paths.first,
              let moved = await moveFiles("put “\(Item.title(ofPath: first))” back", { try $0.unlog(unlog.paths, index: $1, today: $2) })
        else { return }
        for path in unlog.doing.map({ moved[$0] ?? $0 }) where index[path]?.properties.status != .doing {
            await edit(path) { Completion.setStatus(.doing, in: $0, today: today) }
        }
    }

    /// Shows `request`, or keeps it pending behind the question already showing.
    private func ask(_ request: CompletionConfirmation) {
        if completionConfirmation == nil { completionConfirmation = request } else { pendingCompletions.append(request) }
    }

    /// Answers `completionConfirmation`: sets the project's status and the open tasks it has now to `tasksAs` (Done or
    /// Cancelled), or leaves them all when it's nil. Log Now then goes on, and the next pending question shows.
    func answerCompletion(_ request: CompletionConfirmation, tasksAs status: Status?) async {
        await undoable("Set Status", toast: "\(request.status == .done ? "Completed" : "Cancelled") “\(request.project.title)”") {
            if completionConfirmation?.id == request.id { completionConfirmation = nil }
            if let status {
                let question = CompletionQuestion(project: request.project, status: request.status, tasks: request.tasks)
                await apply(StatusRules.answer(question, tasksAs: status, in: index), unlog: nil)
            }
            if request.logsAfter { await logNow(asking: status != nil) }
            if completionConfirmation == nil, !pendingCompletions.isEmpty { completionConfirmation = pendingCompletions.removeFirst() }
        }
    }

    /// Renames a file from a new title, and points the `[[ ]]` links to it in other files' bodies at the new title.
    /// Renaming a project also rewrites the `project:` link in its tasks; renaming an area, the `area:` link in its
    /// projects and tasks.
    func rename(_ path: String, to title: String) async {
        guard let vault, Item.title(ofPath: path) != title else { return }
        // Saved first, so a relink of the open file below reloads it without losing edits.
        if let document {
            await save(document)
            guard document.path != path || !document.isDirty else {
                errorMessage = "“\(Item.title(ofPath: path))” changed outside Ta Da. Choose which version to keep before renaming it."
                return
            }
        }
        let linkers = index[path].map { index.backlinks(to: $0).map(\.path) } ?? []
        let linksToItself = index[path]?.links.contains { $0.title.lowercased() == Item.title(ofPath: path).lowercased() } == true
        do {
            let index = index, presenter = presenter
            let kind = index[path]?.properties.kind
            // The new path, the renamed file and its relinked files as they now are, and the files that couldn't be relinked.
            let (newPath, items, failed) = try await Self.run { () throws -> (String, [Item], [String]) in
                let result: (path: String, relinked: [Item], failed: [String]) = switch kind {
                case .project: try vault.renameProject(at: path, to: title, index: index)
                case .area: try vault.renameArea(at: path, to: title, index: index)
                case .task, .note, nil: (path: try vault.rename(path, to: title), relinked: [], failed: [])
                }
                return (result.path, try [vault.load(result.path, presenter: presenter)].compactMap { $0 } + result.relinked, result.failed)
            }
            guard newPath != path else { return }
            follow(path, to: newPath, items: items)
            if let document, items.contains(where: { $0.path == document.path }) { await reload(document, from: vault) }
            await relinkBodies(linkers + (linksToItself ? [newPath] : []), from: Item.title(ofPath: path), to: Item.title(ofPath: newPath))
            if !failed.isEmpty {
                let names = failed.map { "“\(Item.title(ofPath: $0))”" }.formatted()
                errorMessage = "Ta Da renamed “\(Item.title(ofPath: path))” to “\(Item.title(ofPath: newPath))”, but the \(kind == .area ? "area" : "project") link in \(names) still points to the old name."
            }
        } catch {
            errorMessage = Self.couldNot("rename “\(Item.title(ofPath: path))”", error)
        }
    }

    /// Points the `[[ ]]` links to `old` in `paths`' bodies at `new`, the open file's in place, unless another file in
    /// the folder, Ta Da's or not, is still named `old`.
    private func relinkBodies(_ paths: [String], from old: String, to new: String) async {
        guard let vault, old.lowercased() != new.lowercased(), index.items(titled: old).isEmpty else { return }
        let named = await Self.run { vault.markdownPaths().contains { Item.title(ofPath: $0).lowercased() == old.lowercased() } }
        guard !named else { return }
        for path in paths {
            await edit(path) { Vault.retargetLinks(in: $0, from: old, to: new) }
        }
    }

    /// Points the index, the open document and the selection at a renamed file. `items` are the files as they now are.
    private func follow(_ path: String, to newPath: String, items: [Item]) {
        followTabs(path, to: newPath)
        updateIndex { index in
            index.remove(path)
            for item in items { index.update(item) }
        }
        followPointers(path, to: newPath)
    }

    /// Points the open document, the selection, the domain and the kept folds, filters and recent files at a moved file.
    private func followPointers(_ path: String, to newPath: String) {
        if let document, document.path == path { document.path = newPath }
        if domain == .project(path) { domain = .project(newPath) }
        if domain == .area(path) { domain = .area(newPath) }
        if selection == path || selection == nil && (domain == .project(newPath) || domain == .area(newPath)) { selection = newPath }
        if let folded = foldedGroups.removeValue(forKey: path) { foldedGroups[newPath] = folded }
        followTaskParents { $0 == path ? newPath : $0 }
        for (old, new) in [(Domain.project(path), Domain.project(newPath)), (.area(path), .area(newPath))] {
            if let filter = tagFilters.removeValue(forKey: old) { tagFilters[new] = filter }
        }
        if recentFiles.contains(path) { recentFiles = recentFiles.map { $0 == path ? newPath : $0 } }
    }

    // MARK: Attachments

    /// An image or file pasted or dropped into the editor.
    enum PastedImage {
        /// A file (not markdown): one in the folder is embedded where it is; another is copied into `Ta Da/attachments/`.
        case file(URL)
        /// Image data without a file, saved as `Pasted image <time>.<ext>`.
        case data(Data, extension: String)
    }

    /// Saves a pasted or dropped image or file into `Ta Da/attachments/`, numbering a name taken there, and returns its `![[ ]]`. A file
    /// already in the folder isn't copied. The file is written off the main actor, in order (`savingImage` finishes
    /// when they all are). Nil when it can't be saved, with the reason in `errorMessage`.
    func embed(_ image: PastedImage) -> String? {
        guard let vault else { return nil }
        let taken = Set(attachments.filter { Vault.folder(of: $0).lowercased() == Vault.attachmentFolder.lowercased() }.map { String($0.split(separator: "/").last ?? "") })
        let path: String
        var save: (@Sendable () throws -> Void)?
        switch image {
        case .file(let url):
            guard Vault.isAttachment(url.lastPathComponent),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            let root = vault.root.resolvingSymlinksInPath().pathComponents
            let components = url.resolvingSymlinksInPath().pathComponents
            let relative = components.dropFirst(root.count)
            if components.starts(with: root), !relative.isEmpty, !relative.contains(where: { $0.hasPrefix(".") }) {
                path = relative.joined(separator: "/")
            } else {
                path = Vault.attachmentPath(named: url.lastPathComponent, avoiding: taken)
                save = { try vault.copyAttachment(from: url, to: path) }
            }
        case .data(let data, let ext):
            path = Vault.attachmentPath(named: FileNaming.pastedImage(at: Date(), extension: ext), avoiding: taken)
            save = { try vault.saveAttachment(data, at: path) }
        }
        if !attachments.contains(path) { attachments.insert(path, at: 0) }
        if let save {
            let previous = savingImage
            imageSaves += 1
            savingImage = Task {
                await previous?.value
                do {
                    try await Self.run(save)
                } catch {
                    attachments.removeAll { $0 == path }
                    errorMessage = Self.couldNot("save the file", error)
                }
                imageSaves -= 1
                if imageSaves == 0 { attachments = await Self.run { vault.attachmentPaths() } }
            }
        }
        return "![[\(Vault.embedTarget(for: path, in: attachments))]]"
    }

    /// The image an embed shows, from the text between `![[` and `]]`.
    func attachmentPath(forEmbed name: String) -> String? {
        WikiLink(inner: name).flatMap { Vault.attachmentPath(for: $0, in: attachments) }
    }

    /// The files whose embeds show the image at `path`, the open one first, with how many times each embeds it.
    func embedders(ofAttachment path: String) -> [(item: Item, count: Int)] {
        let embedders = index.embedders(ofAttachment: path, among: attachments)
        return embedders.filter { $0.item.path == document?.path } + embedders.filter { $0.item.path != document?.path }
    }

    /// Renames an image in its folder (keeping its extension) and points every `![[ ]]` that showed it at the new
    /// name, the open file's in place.
    func renameAttachment(_ path: String, to name: String) async {
        guard let vault else { return }
        let newPath = Vault.renamedAttachment(path, to: name), oldName = Item.title(ofPath: path)
        guard newPath != path else { return }
        guard !Vault.attachmentName(of: newPath, isTakenBesides: path, in: attachments) else {
            errorMessage = "A file named “\(Item.title(ofPath: newPath))” is already in the folder."
            return
        }
        let paths = attachments
        let files = Set(index.embedders(ofAttachment: path, among: paths).map(\.item.path) + [document?.path].compactMap { $0 })
        do {
            try await Self.run { try vault.renameAttachment(path, to: newPath) }
        } catch {
            errorMessage = Self.couldNot("rename “\(oldName)”", error)
            return
        }
        renamedAttachment = AttachmentRename(from: path, to: newPath)
        attachmentEpoch += 1
        attachmentSelection = Set(attachmentSelection.map { $0 == path ? newPath : $0 })
        attachments = attachments.map { $0 == path ? newPath : $0 }
        for file in files.sorted() {
            await edit(file) { Vault.retargetEmbeds(in: $0, from: path, to: newPath, paths: paths) }
        }
        await refresh()
    }

    /// Moves an image to `.trash/attachments/`. The files that embed it keep their `![[ ]]`, which shows as missing
    /// until the image is restored.
    func trashAttachment(_ path: String) async {
        guard let vault else { return }
        do {
            _ = try await Self.run { try vault.moveAttachmentsToTrash([path]) }
        } catch {
            errorMessage = Self.couldNot("move “\(Item.title(ofPath: path))” to the trash", error)
        }
        await refresh()
    }

    /// Reads `Ta Da/attachments/` and how the index and trash use each image, off the main actor.
    private func reloadAttachmentGroups(_ vault: Vault, imagePaths: [String]) async {
        let groups = await vault.attachmentGroups(index: index, trashed: trash, imagePaths: imagePaths)
        guard self.vault?.root == vault.root else { return }
        let current = attachmentGroups
        if groups.candidates != current.candidates || groups.inUse != current.inUse || groups.pendingFiles != current.pendingFiles {
            attachmentGroups = groups
        }
    }

    /// How files use the image at `path`.
    func attachmentUse(at path: String) -> AttachmentUse? {
        (attachmentGroups.candidates + attachmentGroups.inUse).first { $0.id == path }
    }

    /// Moves images to `.trash/attachments/` one at a time, then notes how many moved and reports those that couldn't.
    /// The files that embed them keep their `![[ ]]`, which shows as missing until they're restored.
    func trashAttachments(_ paths: [String]) async {
        guard let vault, !paths.isEmpty else { return }
        let (moved, failed) = await Self.run {
            var moved = 0, failed: [(path: String, error: String)] = []
            for path in paths {
                do {
                    _ = try vault.moveAttachmentsToTrash([path])
                    moved += 1
                } catch {
                    failed.append((path, error.localizedDescription))
                }
            }
            return (moved, failed)
        }
        if moved > 0 { attachmentNote = "\(moved) \(moved == 1 ? "attachment" : "attachments") moved to Trash." }
        if !failed.isEmpty {
            let names = failed.map { "“\(Item.title(ofPath: $0.path))”" }.formatted(.list(type: .and))
            errorMessage = "Ta Da couldn’t move \(names) to the trash. (\(failed[0].error))"
        }
        await refresh()
    }

    /// Moves the images picked in Attachments to Trash; asks first when a live file embeds one, or when how files use
    /// one isn't known yet (just renamed).
    func moveAttachmentsToTrash(_ paths: Set<String>) async {
        let paths = paths.sorted()
        if paths.contains(where: { attachmentUse(at: $0)?.isInUse != false }) {
            imageDialog = paths.count == 1 ? .delete(paths[0]) : .deleteSeveral(paths)
        } else {
            await trashAttachments(paths)
        }
    }

    /// Asks iCloud Drive to download an image that isn't on this Mac yet. It joins the list once it arrives.
    func downloadAttachment(_ path: String) async {
        guard let url = vault?.url(for: path) else { return }
        await Self.run { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
    }

    /// ⌘A in Attachments: picks every image.
    func selectAllAttachments() {
        guard domain == .attachments else { return }
        attachmentSelection = Set((attachmentGroups.candidates + attachmentGroups.inUse).map(\.id))
    }

    // MARK: Trash

    /// Moves files to `.trash/`; a project takes its tasks, an area its projects and all their tasks, and `images` go to
    /// `.trash/attachments/`. Unless `confirmed`, deleting an area or files that embed images asks first through
    /// `trashConfirmation`. The selection moves to the next file in the list.
    func moveToTrash(_ paths: [String], confirmed: Bool = false, images: [String] = []) async {
        await undoable("Move to Trash", toast: "Moved \(paths.count == 1 ? "“\(Item.title(ofPath: paths[0]))”" : "\(paths.count) items") to the Trash") {
            let items = paths.compactMap { index[$0] }
            guard let vault, let item = items.first else { return }
            let affected = filesTrashed(with: items)
            if let document, affected.contains(where: { $0.path == document.path }) {
                await save(document)
                guard !document.isDirty else {
                    errorMessage = "“\(Item.title(ofPath: document.path))” changed outside Ta Da. Choose which version to keep before deleting it."
                    return
                }
            }
            if !confirmed {
                let groups = imageGroups(trashedWith: affected)
                if !groups.isEmpty || items.contains(where: { $0.properties.kind == .area }) {
                    trashConfirmation = TrashConfirmation(paths: paths, items: items, count: affected.count, images: groups)
                    return
                }
            }
            let next = nextSelection(skipping: affected.map(\.path))
            let index = index
            do {
                let moves = try await Self.run {
                    var moves: [FileMove] = []
                    for item in items where !moves.contains(where: { $0.from == item.path }) { moves += try vault.moveToTrash(item.path, index: index) }
                    return moves
                }
                record(.moved(moves))
                let moved = moves.map(\.from)
                updateIndex { for path in moved { $0.remove(path) } }
                multiSelection.subtract(moved)
                if let path = domainPath, moved.contains(path) {
                    domain = .agenda
                } else if let selection, moved.contains(selection) {
                    self.selection = next
                }
                do {
                    let trashed = try await Self.run { try vault.moveAttachmentsToTrash(images) }
                    record(.moved(zip(images, trashed).map { FileMove(from: $0, to: $1) }))
                } catch {
                    errorMessage = Self.couldNot("move the images to the trash", error)
                }
            } catch {
                let name = items.count == 1 ? "“\(item.title)”" : "the files"
                errorMessage = Self.couldNot("move \(name) to the trash", error)
            }
            await refresh()
        }
    }

    /// Deletes the files `request` asked about, and `images`. An alert has already cleared `trashConfirmation` by the
    /// time its button's task runs, so the request comes from the alert.
    func confirmTrash(_ request: TrashConfirmation, images: [String] = []) async {
        if trashConfirmation?.id == request.id { trashConfirmation = nil }
        await moveToTrash(request.paths, confirmed: true, images: images)
    }

    /// Whether deleting `paths` asks first: an area does, and so do files that embed images.
    func asksBeforeTrashing(_ paths: [String]) -> Bool {
        let items = paths.compactMap { index[$0] }
        return items.contains { $0.properties.kind == .area } || !imageGroups(trashedWith: filesTrashed(with: items)).isEmpty
    }

    /// `items` and the files each takes to the trash: a project its tasks, an area its projects and all their tasks.
    private func filesTrashed(with items: [Item]) -> [Item] {
        var files: [Item] = []
        for item in items {
            let taken = switch item.properties.kind {
            case .task, .note: [item]
            case .project: [item] + index.tasks(in: item)
            case .area: [item] + index.projects(in: item) + index.allTasks(in: item)
            }
            for file in taken where !files.contains(where: { $0.path == file.path }) { files.append(file) }
        }
        return files
    }

    /// The images `files` embed, each under the first file that embeds it, with the other files that embed it.
    private func imageGroups(trashedWith files: [Item]) -> [TrashImageGroup] {
        let going = Set(files.map(\.path)), attachments = attachments
        var listed: Set<String> = []
        return files.compactMap { item in
            let paths = item.embeds.compactMap { Vault.attachmentPath(for: $0, in: attachments) }.filter { listed.insert($0).inserted }
            let images = paths.map { path in
                let others = index.embedders(ofAttachment: path, among: attachments).map(\.item).filter { $0.path != item.path }
                return TrashImage(path: path, keptIn: others.filter { !going.contains($0.path) }.map(\.title),
                                  goingIn: others.filter { going.contains($0.path) }.map(\.title))
            }
            return images.isEmpty ? nil : TrashImageGroup(item: item, images: images)
        }
    }

    /// Moves trashed files back to `Ta Da/tasks/`, `Ta Da/projects/` and `Ta Da/areas/`, each bringing back its parents, and notes back to
    /// their folders.
    func restore(_ paths: Set<String>) async {
        guard let vault else { return }
        let paths = Array(paths)
        do {
            let index = index, today = today
            let restored = try await Self.run { try vault.restore(paths, index: index, today: today) }
            let folders = Set(restored.map { Vault.folder(of: $0).isEmpty ? "the top level" : Vault.folder(of: $0) + "/" }).sorted()
            trashNote = "\(restored.count == 1 ? "1 item" : "\(restored.count) items") restored to \(folders.formatted(.list(type: .and)))"
        } catch {
            errorMessage = Self.couldNot("restore the files", error)
        }
        trashSelection.subtract(paths)
        await refresh()
    }

    /// Moves trashed files to the system Trash, or deletes them where that isn't supported; a project takes its
    /// trashed tasks, an area its trashed projects and tasks. Files that can't be removed are reported and the rest still go.
    func discard(_ paths: Set<String>) async {
        guard let vault else { return }
        let paths = Array(paths)
        do {
            let index = index
            try await Self.run { try vault.discard(paths, index: index) }
        } catch {
            errorMessage = Self.couldNot("delete the files", error)
        }
        trashSelection.subtract(paths)
        trashNote = nil
        await refresh()
    }

    /// The files and images in `.trash/`.
    var trashCount: Int { trash.count + trashedAttachments.count }

    /// The trashed images that go with each trashed file, by its path: Trash lists them under it. An image that another
    /// trashed file or a file in the folder embeds goes with none of them.
    private(set) var trashedAttachmentsByFile: [String: [TrashedAttachment]] = [:]

    /// Trashed images that go with no trashed file: Trash lists them on their own.
    private(set) var looseTrashedAttachments: [TrashedAttachment] = []

    /// Sets `trashedAttachmentsByFile` and `looseTrashedAttachments` from `trash`, `trashedAttachments` and the images the
    /// folder's files embed.
    private func updateTrashedAttachments() {
        var byFile: [String: [TrashedAttachment]] = [:]
        if !trashedAttachments.isEmpty {
            let live = Set(index.items.values.flatMap(\.embeds).compactMap { $0.attachmentName?.lowercased() })
            for entry in trash {
                let images = TrashedAttachment.attachments(of: [entry], in: trashedAttachments, others: trash, live: live)
                if !images.isEmpty { byFile[entry.id] = images }
            }
        }
        let taken = Set(byFile.values.joined())
        let loose = trashedAttachments.filter { !taken.contains($0) }
        if byFile != trashedAttachmentsByFile { trashedAttachmentsByFile = byFile }
        if loose != looseTrashedAttachments { looseTrashedAttachments = loose }
    }

    /// "In Photograph the Kombi, Kombi service history": the files whose embeds of a trashed image's name show as missing;
    /// nil when none does.
    func embeddersSummary(of trashed: TrashedAttachment) -> String? {
        let name = trashed.name.lowercased(), attachments = attachments
        let titles = index.embedders(of: trashed.name).filter { entry in
            entry.item.embeds.contains { $0.attachmentName?.lowercased() == name && Vault.attachmentPath(for: $0, in: attachments) == nil }
        }.map(\.item.title)
        return titles.isEmpty ? nil : "In " + titles.joined(separator: ", ")
    }

    func emptyTrash() async {
        await discard(Set(trash.map(\.id) + trashedAttachments.map(\.id)))
    }

    /// ⌫ or ⌘⌫ while a list has the keyboard: moves the selected files to the trash. In Trash, ⌘⌫ restores
    /// the picked files. False when there's nothing to act on.
    func deleteKey(command: Bool) -> Bool {
        if domain == .trash, !isSearching {
            guard command, !trashSelection.isEmpty else { return false }
            let paths = trashSelection
            Task { await restore(paths) }
            return true
        }
        if domain == .attachments, !isSearching {
            guard !attachmentSelection.isEmpty else { return false }
            let paths = attachmentSelection
            Task { await moveAttachmentsToTrash(paths) }
            return true
        }
        let paths = selection.map { [$0] } ?? Array(multiSelection)
        guard !paths.isEmpty else { return false }
        Task { await moveToTrash(paths) }
        return true
    }

    /// ⌥⌘⌫ in Trash: moves the picked files to the Mac’s Trash.
    func deleteForeverKey() -> Bool {
        guard domain == .trash, !isSearching, !trashSelection.isEmpty else { return false }
        let paths = trashSelection
        Task { await discard(paths) }
        return true
    }

    /// The file after the selection in the list on screen that isn't in `removed`, else the one before it.
    private func nextSelection(skipping removed: [String]) -> String? {
        guard let selection, let paths = arrowKeyList?.paths, let i = paths.firstIndex(of: selection) else { return nil }
        return paths[(i + 1)...].first { !removed.contains($0) } ?? paths[..<i].last { !removed.contains($0) }
    }

    // MARK: Logbook

    /// Logs the files completed before today, once a day: when the folder opens or the day changes. Logged files reopened
    /// in another app go back. The index is refreshed first, as an app back from suspension can hold files another
    /// device has since logged.
    /// Each folder's day is kept once its logging succeeds; after a failure the next open or day change tries again.
    func logIfDue() async {
        guard state == .ready, !isLogging, let folder = vault?.root,
              Self.lastLogged(folder, in: defaults) != today else { return }
        isLogging = true
        defer { isLogging = false }
        await refresh()
        let day = today
        var succeeded = await log(index.filesToLog(completedBefore: day).map(\.path))
        let reopened = index.reopenedLogged.map(\.path)
        if !reopened.isEmpty {
            succeeded = await moveFiles("put back the reopened files") { try $0.unlog(reopened, index: $1, today: $2) } != nil
                && succeeded
        }
        let waiting = index.loggedProjectsWithOpenTasks
        if !waiting.isEmpty {
            let paths = waiting.map(\.path)
            let moved = await moveFiles("put back the projects with open tasks") { try $0.unlog(paths, index: $1, today: $2) }
            for path in paths { if let back = moved?[path] { await setStatus(.doing, in: back) } }
            succeeded = moved != nil && succeeded
        }
        if succeeded { Self.setLastLogged(folder, to: day, in: defaults) }
    }

    /// Whether `logIfDue()` is running.
    private var isLogging = false

    /// The day `logIfDue()` last logged `folder`.
    static func lastLogged(_ folder: URL, in defaults: any SettingsStore) -> LocalDate? {
        (defaults.dictionary(forKey: Keys.lastLogged)?[folder.resolvingSymlinksInPath().path] as? String).flatMap(LocalDate.init)
    }

    static func setLastLogged(_ folder: URL, to day: LocalDate, in defaults: any SettingsStore) {
        var days = defaults.dictionary(forKey: Keys.lastLogged) ?? [:]
        days[folder.resolvingSymlinksInPath().path] = day.description
        defaults.set(days, forKey: Keys.lastLogged)
    }

    /// Log Now: logs every completed task and project. Unless `asking` is false, a completed project that still has open
    /// tasks asks first through `completionConfirmation`, and logging goes on once it's answered; without asking it
    /// waits.
    func logNow(asking: Bool = true) async {
        if asking, let project = index.projects.sorted(by: VaultIndex.byTitle)
            .first(where: { $0.properties.status.isClosed && !index.openTasks(in: $0).isEmpty }) {
            ask(CompletionConfirmation(project: project, status: project.properties.status,
                                       tasks: index.openTasks(in: project), logsAfter: true))
            return
        }
        await log(index.filesToLog(completedBefore: nil).map(\.path))
    }

    /// Whether Log Now has anything to log or ask about: the Logbook lists a file not logged yet. A repeating task that
    /// only moves forward isn't listed, and moves at the daily run.
    var hasFilesToLog: Bool {
        logbookGroups.contains(where: \.isWaiting)
    }

    /// Moves files to the Logbook. Returns false when that failed.
    @discardableResult
    private func log(_ paths: [String]) async -> Bool {
        guard !paths.isEmpty else { return true }
        return await moveFiles("log the files") { try $0.log(paths, index: $1, today: $2) } != nil
    }

    /// Saves the open file, moves files with `move` (which returns each new path by its old one), and follows them.
    /// Returns the moved paths, or nil when moving failed.
    @discardableResult
    private func moveFiles(_ action: String,
                           _ move: @escaping @Sendable (Vault, VaultIndex, LocalDate) throws -> [String: String]) async
        -> [String: String]? {
        guard let vault else { return nil }
        if let document { await save(document) }
        let index = index, today = today
        var result: [String: String]?
        do {
            let moved = try await Self.run { try move(vault, index, today) }
            let items = await Self.run { moved.values.compactMap { try? vault.load($0) } }
            for (old, new) in moved { follow(old, to: new, items: items.filter { $0.path == new }) }
            result = moved
        } catch {
            errorMessage = Self.couldNot(action, error)
        }
        await refresh()
        return result
    }

    // MARK: Tags

    /// Adds a tag to the file's `tags:`. A tag it has there already, ignoring case, isn't written.
    func addTag(_ tag: Tag, to path: String) async {
        await undoable("Add Tag") {
            if editDraft(path, { if !$0.tags.contains(where: { $0.path == tag.path }) { $0.tags.append(tag) } }) { return }
            await edit(path) { FrontmatterEditor.addTag(tag, in: $0) }
        }
    }

    /// Removes a tag from the file's `tags:`. The body's tags stay.
    func removeTag(_ tag: Tag, from path: String) async {
        await undoable("Remove Tag") {
            if editDraft(path, { $0.tags.removeAll { $0.path == tag.path } }) { return }
            await edit(path) { FrontmatterEditor.removeTag(tag, in: $0) }
        }
    }

    /// The tag at `path` in the tag tree, spelled as the index shows it; nil when no file carries it or a child.
    func tag(at path: String) -> Tag? {
        var nodes = tagTree
        while let node = nodes.first(where: { path == $0.tag.path || path.hasPrefix($0.tag.path + "/") }) {
            if node.tag.path == path { return node.tag }
            nodes = node.children
        }
        return nil
    }

    /// "1 file" or "n files".
    static func files(_ count: Int) -> String { count == 1 ? "1 file" : "\(count) files" }

    /// The files that carry the tag or a child of it, logged ones too.
    func fileCount(carryingOrUnder tag: Tag) -> Int { index.paths(carryingOrUnder: tag).count }

    /// What renaming `tag` and its children changes.
    static func renameTagMessage(count: Int) -> String {
        "Changes \(files(count)), including child tags. This can’t be undone."
    }

    /// What deleting `tag` and its children removes.
    static func deleteTagMessage(count: Int) -> String {
        "Removes it and its child tags from \(files(count)). This can’t be undone."
    }

    /// The error when `count` files still carry `tag` after a rename or delete.
    static func tagFailureMessage(count: Int, tag: Tag) -> String {
        "\(files(count)) still \(count == 1 ? "has" : "have") “\(tag.name)”. Ta Da can’t edit \(count == 1 ? "its" : "their") tags property."
    }

    /// Renaming a tag waits here for the user to confirm; `renameTag(_:to:)` goes ahead. It asks only for a name
    /// `renameTarget(of:to:)` accepts.
    var tagRenameConfirmation: TagConfirmation?
    /// Deleting a tag waits here for the user to confirm; `deleteTag(_:)` goes ahead.
    var tagDeleteConfirmation: TagConfirmation?
    struct TagConfirmation: Equatable, Identifiable {
        let id = UUID()
        let tag: Tag
        /// The new name, for a rename.
        let new: Tag?
        /// The files that carry the tag or a child of it.
        let count: Int
        /// Whether another tag already has the new name's path.
        var merges = false
    }

    /// The tag the text `name` renames `tag` to: a valid name that differs from the tag's and isn't under its path.
    static func renameTarget(of tag: Tag, to name: String) -> Tag? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard name != tag.name, Tag.isValidName(name), let new = Tag(name), !new.path.hasPrefix(tag.path + "/") else { return nil }
        return new
    }

    /// Asks before renaming `tag` to the text `name`.
    func askRenameTag(_ tag: Tag, to name: String) {
        guard let new = Self.renameTarget(of: tag, to: name) else { return }
        tagRenameConfirmation = TagConfirmation(tag: tag, new: new, count: fileCount(carryingOrUnder: tag),
                                                merges: new.path != tag.path && self.tag(at: new.path) != nil)
    }

    /// Asks before deleting `tag`.
    func askDeleteTag(_ tag: Tag) {
        tagDeleteConfirmation = TagConfirmation(tag: tag, new: nil, count: fileCount(carryingOrUnder: tag))
    }

    /// Renames a tag and its children in every file that carries one, in `tags:` and in the body. The tag filters, folds
    /// and page that name it follow once no file carries the old tag or a child of it, or when only the case changed.
    /// Returns whether they followed.
    @discardableResult
    func renameTag(_ tag: Tag, to new: Tag) async -> Bool {
        await editTag(tag, to: new) { vault, index in vault.renameTag(tag, to: new, index: index) }
    }

    /// Deletes a tag and its children from every file that carries one. The tag filters, folds and page that name it go,
    /// once no file carries the tag or a child of it. Returns whether they did.
    @discardableResult
    func deleteTag(_ tag: Tag) async -> Bool {
        await editTag(tag, to: nil) { vault, index in vault.deleteTag(tag, index: index) }
    }

    /// `path` after the tag at `old` is renamed to `new`, or nil when `new` is nil (deleted) and `path` is it or a child.
    static func followedTagPath(_ path: String, from old: String, to new: String?) -> String? {
        if path == old { return new }
        if path.hasPrefix(old + "/") { return new.map { $0 + path.dropFirst(old.count) } }
        return path
    }

    private func editTag(_ tag: Tag, to new: Tag?,
                         _ edit: @escaping @Sendable (Vault, VaultIndex) -> (items: [Item], failed: [String])) async -> Bool {
        guard let vault else { return false }
        let affected = index.paths(carryingOrUnder: tag)
        // Saved first, so the write below reloads the open file without losing edits.
        if let document {
            await save(document)
            guard !affected.contains(document.path) || !document.isDirty else {
                errorMessage = "The open file has changes Ta Da couldn’t save. Resolve them, then try again."
                return false
            }
        }
        let index = index
        let (items, failed) = await Self.run { edit(vault, index) }
        updateIndex { index in
            for item in items { index.update(item) }
        }
        let followed = new?.path == tag.path || self.index.paths(carryingOrUnder: tag).isEmpty
        if followed {
            followTag(tag.path, to: new?.path)
            updateTags()
        }
        if let document, items.contains(where: { $0.path == document.path }) { await reload(document, from: vault) }
        if !failed.isEmpty { errorMessage = Self.tagFailureMessage(count: failed.count, tag: tag) }
        return followed
    }

    /// Points the tag filters, folds, expanded tags and tag pages at a renamed tag's path (`new`), or drops those of a
    /// deleted one (`new` nil); the tag's children's follow it.
    private func followTag(_ old: String, to new: String?) {
        func moved(_ path: String) -> String? { Self.followedTagPath(path, from: old, to: new) }
        for (domain, filter) in tagFilters {
            let picked = Set(filter.picked.compactMap(moved))
            if picked != filter.picked { tagFilters[domain] = picked.isEmpty ? nil : TagFilter(picked: picked) }
        }
        let expanded = Set(expandedTags.compactMap(moved))
        if expanded != expandedTags { expandedTags = expanded }
        let prefix = "tag:"
        var folded: [String: [String]] = [:]
        for (key, groups) in foldedGroups {
            guard key.hasPrefix(prefix) else { folded[key] = groups; continue }
            if let path = moved(String(key.dropFirst(prefix.count))) { folded[prefix + path] = groups }
        }
        if folded != foldedGroups { foldedGroups = folded }
        if case let .tag(path?) = domain {
            let page = Domain.tag(moved(path))
            if page != domain { domain = page }
        }
        if !phoneTagPages.isEmpty {
            phoneTagPages = Dictionary(phoneTagPages.compactMap { key, page in
                guard let key else { return (key, page) }
                return moved(key).map { ($0, page) }
            }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The tag tree's rows, top to bottom, leaving out the children of folded parents.
    var visibleTags: [(node: TagNode, depth: Int)] {
        func rows(_ nodes: [TagNode], depth: Int) -> [(node: TagNode, depth: Int)] {
            nodes.flatMap { [($0, depth)] + (isTagFolded($0.tag.path) ? [] : rows($0.children, depth: depth + 1)) }
        }
        return rows(tagTree, depth: 0)
    }

    /// How many tags are in use, parents included.
    var tagCount: Int {
        func count(_ nodes: [TagNode]) -> Int { nodes.reduce(nodes.count) { $0 + count($1.children) } }
        return count(tagTree)
    }

    // MARK: Move and dates

    /// The files a due date or deadline is set on, in list order. With `path` (a right-clicked or dragged row): the
    /// picked tasks when it's one of them, else just it. Without: the picked tasks, else the open file.
    /// Notes are left out.
    func dateTargets(for path: String? = nil) -> [String] {
        let paths: Set<String>
        if let path {
            paths = multiSelection.contains(path) ? multiSelection : [path]
        } else {
            paths = multiSelection.isEmpty ? Set([selection].compactMap { $0 }) : multiSelection
        }
        let order = arrowKeyList?.paths ?? []
        return paths.filter { index[$0].map { $0.properties.kind != .note } ?? false }
            .sorted { (order.firstIndex(of: $0) ?? .max, $0) < (order.firstIndex(of: $1) ?? .max, $1) }
    }

    /// The tasks a move acts on: `dateTargets(for:)` without projects.
    func moveTargets(for path: String? = nil) -> [String] {
        dateTargets(for: path).filter { index[$0]?.properties.kind == .task }
    }

    /// The notes a folder move acts on: the picked notes, or the selected one.
    func noteTargets() -> [String] {
        let paths = multiSelection.isEmpty ? Set([selection].compactMap { $0 }) : multiSelection
        return paths.filter { index[$0]?.properties.kind == .note }.sorted()
    }

    /// The projects an area move acts on: `dateTargets(for:)` without tasks.
    func areaTargets(for path: String? = nil) -> [String] {
        dateTargets(for: path).filter { index[$0]?.properties.kind == .project }
    }

    /// ⌘P: asks for the project menu for the move targets, under the open task's project chip or the first
    /// picked row; with no tasks to move, the area menu for the area targets.
    func showMoveMenu() {
        let tasks = moveTargets()
        if tasks.isEmpty {
            requestMenu(.area, for: areaTargets())
        } else {
            requestMenu(.project, for: tasks)
        }
    }

    /// ⌘S (due date) and ⌘D (deadline): asks for `kind`'s calendar for the date targets, under the open file's
    /// date chip or the first picked row.
    func showDateMenu(_ kind: AgendaEntry.Kind) {
        requestMenu(.date(kind), for: dateTargets())
    }

    /// ⌘T: asks for tagMenu for the open file, under its + Tag chip.
    func showTagMenu() {
        guard let selection, index[selection] != nil else { return }
        requestMenu(.tags, for: [selection])
    }

    private func requestMenu(_ menu: PropertyMenuRequest.Menu, for paths: [String]) {
        guard let first = paths.first else { return }
        propertyMenuRequest = PropertyMenuRequest(menu: menu, paths: paths, anchor: first, onChip: selection == first)
    }

    /// Files the tasks or projects at `paths` under `parent` (a project or an area), or under nothing when it's nil.
    /// A project only goes under an area. Files already there aren't written.
    func setParent(_ parent: Item?, of paths: [String]) async {
        await undoable("Move", toast: "Moved \(paths.count == 1 ? "“\(Item.title(ofPath: paths[0]))”" : "\(paths.count) items") to \(parent?.title ?? "Loose")") {
            let target: Parent? = switch parent?.properties.kind {
            case .project: .project(parent!.title)
            case .area: .area(parent!.title)
            case .task, .note, nil: nil
            }
            guard parent == nil || target != nil else { return }
            if editDraft(paths.first, { if $0.kind == .task || target?.key != "project" { $0.parent = target } }) { return }
            for path in paths {
                guard let item = index[path], item.properties.kind != .area else { continue }
                if item.properties.kind == .project, case .project = target { continue }
                if let parent {
                    guard index.parent(of: item)?.path != parent.path else { continue }
                } else {
                    guard item.properties.project != nil || item.properties.area != nil else { continue }
                }
                await edit(path) { Parent.set(target, in: $0) }
            }
        }
    }

    /// Sets `kind`'s date of the files at `paths`, or empties it when `date` is nil. Files already on it aren't
    /// written.
    func setDate(_ kind: AgendaEntry.Kind, to date: LocalDate?, of paths: [String]) async {
        await undoable(kind == .due ? "Set Due Date" : "Set Deadline") {
            if editDraft(paths.first, { if kind == .due { $0.dueDate = date } else { $0.deadline = date } }) { return }
            for path in paths {
                guard let item = index[path], item.properties[keyPath: kind.date] != date else { continue }
                await setProperty(kind.key, to: date.map { .date($0) }, in: path)
            }
        }
    }

    /// Puts the tasks at `paths` on the Agenda (`agenda: true`), or takes them off (removes the key). Files already so
    /// aren't written.
    func setAgenda(_ on: Bool, of paths: [String]) async {
        await undoable("Set Agenda") {
            if editDraft(paths.first, { $0.onAgenda = on }) { return }
            for path in paths {
                guard let item = index[path], item.properties.kind == .task, item.properties.onAgenda != on else { continue }
                await edit(path) { on ? FrontmatterEditor.set("agenda", to: .bool(true), in: $0) : FrontmatterEditor.remove("agenda", in: $0) }
            }
        }
    }

    /// Sets the `repeat` rule of the tasks at `paths`, or empties it when `rule` is nil. A month or year rule is written
    /// with its day from the task's due date, else its deadline, else the rule's first date. A task with neither date that
    /// isn't repeating yet is made due on that first date. Tasks already repeating by the written rule aren't written.
    func setRepeat(_ rule: RepeatRule?, of paths: [String]) async {
        await undoable("Set Repeat") {
            let today = today
            for path in paths {
                guard let item = item(at: path), item.properties.kind == .task else { continue }
                let p = item.properties
                guard let rule else {
                    if editDraft(path, { $0.repeatText = nil }) { continue }
                    if p.repeatRule != nil { await setProperty("repeat", to: nil, in: path) }
                    continue
                }
                let start = p.dueDate ?? p.deadline ?? rule.firstDate(from: today)
                let text = rule.anchored(to: start ?? today).phrase
                let due = p.dueDate == nil && p.deadline == nil && p.repeatRule?.rule == nil ? start : nil
                if editDraft(path, { $0.repeatText = text; if let due { $0.dueDate = due } }) { continue }
                guard p.repeatRule?.text != text || due != nil else { continue }
                await edit(path) { source in
                    let written = FrontmatterEditor.set("repeat", to: .text(text), in: source)
                    return due.map { FrontmatterEditor.set("dueDate", to: .date($0), in: written) } ?? written
                }
            }
        }
    }

    /// The day a task made in the Agenda or dropped on it is due: the selected day, or today when a week is selected.
    var agendaDueDay: LocalDate {
        if case let .day(day) = agendaSelection { day } else { today }
    }

    /// Makes the tasks at `paths` due on `agendaDueDay`. Tasks already due then aren't written.
    func makeDueOnAgendaDay(_ paths: [String]) async {
        let day = agendaDueDay
        for path in paths where index[path]?.properties.dueDate != day {
            await setProperty("dueDate", to: .date(day), in: path)
        }
    }

    // MARK: New files

    /// The page new files follow: the Agenda while the Agenda panel's list has the keyboard, else `domain`.
    var newFileDomain: Domain {
        agendaInSidePanel && agendaPanelOpen && arrowKeyList?.isAgendaPanel == true ? .agenda : domain
    }

    /// ⌘N: a new note on a notes folder's page, else a new task.
    func newTaskOrNote() async {
        if case .folder = newFileDomain { await newNote() } else { await newTask() }
    }

    /// Creates an untitled task and selects it with its title ready to type. On a project's or area's page it's filed
    /// there; in the Agenda, Loose tasks and a tag's page it's filed with the selected task's project or area; in the
    /// Agenda it's due on the selected day, or today when a week is selected; on a tag's page it carries the tag, and on Untagged it stays there; anywhere else it opens in Loose
    /// tasks. With a `title` (the quick switcher's ⇧↵) it's called that and selected without its title ready to type.
    /// The page is `newFileDomain`.
    func newTask(titled title: String? = nil, inNewTab: Bool = false) async {
        let page = newFileDomain
        let parent = (page == .agenda ? nil : domainParent) ?? selectedGroup
        var tags: [Tag] = []
        if case .tag(_?) = page, let shownTag { tags = [shownTag] }
        var text = Self.newTask(in: parent, tags: tags, today: today)
        if page == .agenda { text = FrontmatterEditor.set("dueDate", to: .date(agendaDueDay), in: text) }
        guard let path = await create(text, in: Vault.taskFolder, title: title ?? "Untitled") else { return }
        if title == nil { titleFocus = path }
        if case .tag = page {} else if parent == nil, page != .agenda { domain = .loose }
        #if os(macOS)
        if inNewTab { return openInNewTab(path, background: false) }
        #endif
        selection = path
    }

    /// In the Agenda, Loose tasks and a tag's page, the project or area of the selected task, whose group it shows in.
    private var selectedGroup: Item? {
        switch newFileDomain {
        case .agenda, .loose, .tag: break
        default: return nil
        }
        guard let task = selection.flatMap({ index[$0] }), task.properties.kind == .task else { return nil }
        return index.parent(of: task)
    }

    /// Creates a task filed under `parent` (a project or an area) without opening it, its title ready to type in the
    /// page's list. Returns the new file's path.
    @discardableResult
    func newLinkedTask(in parent: Item) async -> String? {
        guard let path = await create(Self.newTask(in: parent, today: today), in: Vault.taskFolder) else { return nil }
        titleFocus = path
        return path
    }

    private static func newTask(in parent: Item?, tags: [Tag] = [], today: LocalDate) -> String {
        switch parent?.properties.kind {
        case .project: NewFile.task(project: parent?.title, tags: tags, today: today)
        case .area: NewFile.task(area: parent?.title, tags: tags, today: today)
        case .task, .note, nil: NewFile.task(tags: tags, today: today)
        }
    }

    /// A task Extract to Task just made: the window shows `ExtractedToast` for it.
    var extracted: Extracted?
    struct Extracted: Equatable, Identifiable {
        let id = UUID()
        let path: String
        /// The project or area it's filed under; nil in Loose.
        let parent: String?
    }

    /// Creates the task Extract to Task makes from a subtask in the file at `path`, filed under the project or area its `@`
    /// names, else under the file itself when it's a project or area, else under the file's project or area. Returns what
    /// `extracted` shows for it.
    func extractTask(_ extract: SubtaskExtraction.Extract, from path: String) async -> Extracted? {
        let host = index[path]
        let hostParent = host?.properties.kind == .project || host?.properties.kind == .area ? host : host.flatMap { index.parent(of: $0) }
        let parent = extract.parent.flatMap { index.parentItem(titled: $0) } ?? hostParent
        let isProject = parent?.properties.kind == .project
        let text = SubtaskExtraction.taskText(extract, project: isProject ? parent?.title : nil,
                                              area: isProject ? nil : parent?.title, today: today)
        guard let new = await create(text, in: Vault.taskFolder, title: extract.title) else { return nil }
        return Extracted(path: new, parent: parent?.title)
    }

    /// Creates an untitled project, in the area whose page is showing (not while the Agenda panel's list has the keyboard),
    /// and opens its page with its title ready to type.
    func newProject() async {
        let area = newFileDomain == .agenda ? nil : domainParent.flatMap { $0.properties.kind == .area ? $0 : nil }
        guard let path = await create(NewFile.project(area: area?.title, today: today), in: Vault.projectFolder,
                                      taken: index.projectFilenames()) else { return }
        titleFocus = path
        open(path)
    }

    /// Creates a project called `title` and files the tasks at `paths` under it. Returns the project, nil when it couldn't be made.
    @discardableResult
    func newProject(named title: String, linking paths: [String]) async -> Item? {
        guard let path = await create(NewFile.project(today: today), in: Vault.projectFolder, title: title,
                                      taken: index.projectFilenames()),
              let project = index[path] else { return nil }
        await setParent(project, of: paths)
        return project
    }

    /// Creates an untitled area and opens its page with its title ready to type.
    func newArea() async {
        guard let path = await create(NewFile.area(today: today), in: Vault.areaFolder) else { return }
        titleFocus = path
        open(path)
    }

    /// Creates an area called `title`, which resolves every file that names it, and files the files at `paths` under
    /// it. Returns its path.
    @discardableResult
    func newArea(named title: String, filing paths: [String] = []) async -> String? {
        guard let path = await create(NewFile.area(today: today), in: Vault.areaFolder, title: title),
              let area = index[path] else { return nil }
        await setParent(area, of: paths)
        return path
    }

    static let quickEntryDraftPath = "Quick Entry"

    /// Quick Entry's draft as an item, for its chips and menus.
    var quickEntryItem: Item {
        Item(parsing: quickEntryDraft.text(today: today), path: Self.quickEntryDraftPath)!
    }

    /// The item at `path`: the index's, or Quick Entry's draft.
    func item(at path: String) -> Item? {
        path == Self.quickEntryDraftPath ? quickEntryItem : index[path]
    }

    /// Applies a picker's edit to Quick Entry's draft when `path` is the draft's. Returns whether it was.
    private func editDraft(_ path: String?, _ change: (inout QuickEntryDraft) -> Void) -> Bool {
        guard path == Self.quickEntryDraftPath else { return false }
        change(&quickEntryDraft)
        return true
    }

    /// Writes Quick Entry's draft as a new file, numbering its name if it's taken. Returns the new path.
    func create(_ draft: QuickEntryDraft) async -> String? {
        await create(draft.text(today: today), in: draft.folder, title: draft.title,
                     taken: draft.kind == .project ? index.projectFilenames() : [])
    }

    /// Writes a share as a task in Loose tasks, in one write, as the share extension does.
    func create(_ share: ShareInbox.Entry) async -> String? {
        await create(ShareInbox.text(share, today: today), in: Vault.taskFolder, title: share.title)
    }

    /// The names `create(_:)` numbers a new file against, by kind: its folder's files, and for a project every project's.
    func quickEntryTakenNames() -> [Item.Kind: Set<String>] {
        var taken: [Item.Kind: Set<String>] = [:]
        for kind in [Item.Kind.task, .project, .area] {
            let folder = QuickEntryDraft().changingKind(to: kind).folder
            taken[kind] = (vault?.filenames(in: folder) ?? []).union(kind == .project ? index.projectFilenames() : [])
        }
        return taken
    }

    /// The path `create(_:)` would give the draft, given `quickEntryTakenNames()`.
    static func quickEntryPath(for draft: QuickEntryDraft, taken: [Item.Kind: Set<String>]) -> String {
        draft.folder + "/" + FileNaming.filename(for: draft.title, existing: taken[draft.kind] ?? [])
    }

    private func create(_ text: String, in folder: String, title: String = "Untitled", taken: Set<String> = []) async -> String? {
        guard let vault else { return nil }
        do {
            let path = try await Self.run { try vault.create(text, in: folder, title: title, taken: taken) }
            if let item = Item(parsing: text, path: path) { updateIndex { $0.update(item) } }
            return path
        } catch {
            errorMessage = Self.couldNot("create a file in “\(folder.isEmpty ? folderDisplayName : folder)”", error)
            return nil
        }
    }

    // MARK: Notes

    /// The folder whose page shows; `""` for Loose, nil outside Notes.
    var shownFolder: String? {
        if case let .folder(path) = domain { path } else { nil }
    }

    /// A folder whose name field should take focus (a folder just made).
    var folderNameFocus: String?
    /// Convert to Task…, Project… or Area… asked for this note; the window shows the convert sheet.
    var convertRequest: ConvertRequest?
    struct ConvertRequest: Equatable, Identifiable {
        let id = UUID()
        let path: String
        let kind: Item.Kind
    }
    /// Moving a folder to the trash waits here for the user to confirm; `confirmTrashFolder(_:)` goes ahead.
    var folderTrashConfirmation: FolderTrashConfirmation?
    struct FolderTrashConfirmation: Equatable, Identifiable {
        let id = UUID()
        let path: String
        /// The notes in it and its subfolders.
        let count: Int
    }

    /// Creates an untitled note, with `createdDate`, in the folder whose page shows (else at the top level), and opens it
    /// there with its title ready to type.
    func newNote() async {
        let folder = shownFolder ?? ""
        guard let path = await create(NewFile.note(today: today), in: folder) else { return }
        titleFocus = path
        if domain != .folder(folder) { domain = .folder(folder) }
        selection = path
    }

    /// Selects the note for a day or week, found by its name in its folder; when there is none, creates it at that name
    /// with the template's text, and its folders, and selects it. A name that's taken is never numbered.
    func openOrCreateNote(for period: AgendaSelection) async {
        if let path = await noteMadeIfNeeded(for: period) { selection = path }
    }

    /// The path of the note for a day or week, found by its name in its folder; when there is none, creates it at that
    /// name with the template's text, and its folders. A name that's taken is never numbered.
    private func noteMadeIfNeeded(for period: AgendaSelection) async -> String? {
        let names = dailyNoteNames
        let path: String, templatePath: String?
        let found: () -> Item?
        switch period {
        case let .day(day): (path, templatePath, found) = (names.path(for: day), dailyTemplate, { self.index.dailyNote(for: day, names: names) })
        case let .week(week): (path, templatePath, found) = (names.path(for: week), weekTemplate, { self.index.weekNote(for: week, names: names) })
        }
        if let existing = found() { return existing.path }
        guard let vault else { return nil }
        let folder = existingCasing(ofFolder: Vault.folder(of: path)), filename = String(path.split(separator: "/").last ?? "")
        let (template, isTaken) = await Self.run {
            (templatePath.flatMap { try? vault.read($0) },
             vault.filenames(in: folder).contains { $0.caseInsensitiveCompare(filename) == .orderedSame })
        }
        if isTaken {
            await refresh()
            return found()?.path ?? path
        }
        return await create(NewFile.dailyNote(template: template, today: today), in: folder, title: Item.title(ofPath: path))
    }

    // MARK: Search periods

    /// The day or week search text names: a week phrase while week notes are on, else a day phrase.
    static func searchPeriod(_ text: String, today: LocalDate, weekNotes: Bool, order: DayOrder, firstWeekday: Int) -> AgendaSelection? {
        if weekNotes, let week = WeekPhrase.parse(text, today: today) { return .week(week) }
        return DatePhrase.parse(text, today: today, order: order, firstWeekday: firstWeekday).map { .day($0) }
    }

    /// A searched day's or week's row: its name ("Saturday 3 Oct", "Week 41"), with the year when it isn't today's,
    /// and its note's kind.
    static func searchPeriodWords(_ period: AgendaSelection, today: LocalDate) -> (title: String, kind: String) {
        switch period {
        case let .day(day):
            let title = day.formatted(.wideWeekdayDayMonth)
            return (day.year == today.year ? title : "\(title) \(day.year)", "Daily note")
        case let .week(week):
            return (week.year == today.year ? "Week \(week.week)" : "Week \(week.week) \(week.year)", "Week note")
        }
    }

    /// The day or week the search field names.
    var searchPeriod: AgendaSelection? {
        Self.searchPeriod(searchText, today: today, weekNotes: weekNotes, order: .system, firstWeekday: Calendar.current.firstWeekday)
    }

    /// Picks a search's day or week: ends the search, the Agenda shows the period, and its note opens, made first when
    /// there is none.
    func openSearchPeriod(_ period: AgendaSelection) async {
        show(.agenda)
        agendaSelection = period
        await openOrCreateNote(for: period)
    }

    #if os(macOS)
    /// Opens a search's day or week note in a new tab, made first when there is none, staying in the search.
    func openSearchPeriodInNewTab(_ period: AgendaSelection, background: Bool) async {
        if let path = await noteMadeIfNeeded(for: period) { openInNewTab(path, background: background) }
    }

    /// ⌘↵ in the search field: the searched day's or week's note, else the first match, in a new tab.
    func openTopSearchResultInNewTab(background: Bool) {
        if let period = searchPeriod {
            Task { await openSearchPeriodInNewTab(period, background: background) }
        } else if let path = index.search(searchText).first?.path {
            openInNewTab(path, background: background)
        }
    }
    #endif

    /// The note of a day or week, if there is one. A week's shows only while week notes are on.
    func note(for period: AgendaSelection) -> Item? {
        switch period {
        case let .day(day): index.dailyNote(for: day, names: dailyNoteNames)
        case let .week(week): weekNotes ? index.weekNote(for: week, names: dailyNoteNames) : nil
        }
    }

    /// The week note a day shows above its own: the day's week's note, while it has checkboxes.
    func weekNote(on day: LocalDate) -> Item? {
        note(for: .week(day.isoWeek)).flatMap { $0.subtasks.total > 0 ? $0 : nil }
    }

    /// Where the note of a day or week is, or would be made.
    func notePath(for period: AgendaSelection) -> String {
        switch period {
        case let .day(day): dailyNoteNames.path(for: day)
        case let .week(week): dailyNoteNames.path(for: week)
        }
    }

    /// `folder` as it's spelled on disk or in the notes' paths when a folder of that name exists in another case, else as given.
    private func existingCasing(ofFolder folder: String) -> String {
        var known = knownFolders.union(index.notes.map { Vault.folder(of: $0.path) })
        for path in known { known.formUnion(Self.ancestors(of: path)) }
        var resolved = ""
        for name in folder.split(separator: "/") {
            let wanted = resolved.isEmpty ? String(name) : resolved + "/" + name
            resolved = known.sorted().first { $0.caseInsensitiveCompare(wanted) == .orderedSame } ?? wanted
        }
        return resolved
    }

    private static func ancestors(of path: String) -> [String] {
        let parts = path.split(separator: "/")
        return parts.indices.dropLast().map { parts[...$0].joined(separator: "/") }
    }

    /// Creates a folder called `name` in `parent`, or the folder whose page shows (else at the top level), its name ready
    /// to type.
    func newFolder(named name: String = "Untitled folder", in parent: String? = nil) async {
        guard let vault else { return }
        let parent = parent ?? shownFolder ?? ""
        do {
            let path = try await Self.run { try vault.createFolder(named: name, in: parent) }
            knownFolders.insert(path)
            expandedFolders.insert(parent)
            updateNotes()
            folderNameFocus = path
        } catch {
            errorMessage = Self.couldNot("create a folder in “\(parent.isEmpty ? folderDisplayName : parent)”", error)
        }
    }

    /// Renames a folder; links written with its path follow it, and so do the open file, the folder page and folds.
    func renameFolder(_ path: String, to name: String) async {
        let current = String(path.split(separator: "/").last ?? "")
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, name != current else { return }
        await moveFiles(path, isFolder: true, failure: "rename “\(current)”") { vault, index, _ in
            try vault.renameFolder(path, to: name, index: index)
        }
    }

    /// Asks before moving a folder to the trash, naming how many notes go.
    func trashFolder(_ path: String) {
        folderTrashConfirmation = FolderTrashConfirmation(path: path, count: index.notes.count { $0.path.hasPrefix(path + "/") })
    }

    /// Moves the folder `request` asked about into `.trash/` whole. A folder page in it shows its parent.
    func confirmTrashFolder(_ request: FolderTrashConfirmation) async {
        if folderTrashConfirmation?.id == request.id { folderTrashConfirmation = nil }
        guard let vault else { return }
        let path = request.path
        let isInside = { (file: String) in file == path || file.hasPrefix(path + "/") }
        if let document, isInside(document.path) {
            await save(document)
            guard !document.isDirty else {
                errorMessage = "“\(Item.title(ofPath: document.path))” changed outside Ta Da. Choose which version to keep before deleting it."
                return
            }
        }
        // Before the write, as a refresh while it runs can show Loose.
        let shown = shownFolder
        do {
            _ = try await Self.run { try vault.trashFolder(path) }
        } catch {
            errorMessage = Self.couldNot("move “\(Item.title(ofPath: path))” to the trash", error)
            return
        }
        if let selection, isInside(selection) { self.selection = nil }
        knownFolders = knownFolders.filter { !isInside($0) }
        updateNotes()
        if let shown, isInside(shown) { domain = .folder(Vault.folder(of: path)) }
        await refresh()
    }

    /// Moves a note into `folder` (`""` for the top level); links written with its path follow it.
    func moveNote(_ path: String, to folder: String) async {
        await moveFiles(path, isFolder: false, failure: "move “\(Item.title(ofPath: path))”") { vault, index, _ in
            try vault.moveNote(path, to: folder, index: index)
        }
    }

    /// Converts a note to a task, project or area, or a task to a project (its subtasks to its tasks with
    /// `extractingSubtasks`), filed under `parent`, and opens it in Tasks.
    func convert(_ path: String, to kind: Item.Kind, status: Status = .notStarted, parent: Parent? = nil,
                 extractingSubtasks: Bool = false) async {
        guard let newPath = await moveFiles(path, isFolder: false, failure: "convert “\(Item.title(ofPath: path))”", { vault, index, today in
            try vault.convert(path, to: kind, status: status, parent: parent, index: index, today: today)
        }), index[newPath]?.properties.kind == kind else { return }
        if extractingSubtasks, let vault {
            // After the move, so a failure here leaves the project in place, its subtasks still in its file.
            let today = today
            do {
                _ = try await Self.run { try vault.extractSubtasks(ofProject: newPath, today: today) }
            } catch {
                errorMessage = Self.couldNot("make the subtasks of “\(Item.title(ofPath: newPath))” its tasks", error)
            }
            await refresh()
            if let document, document.path == newPath { await reload(document, from: vault) }
        }
        openLink(to: newPath)
    }

    /// Runs a write that moves the file at `path`, or every file in the folder at `path`, saving the open file first.
    /// The folder page, the selection, the open file, Recent and folds follow; then the index is refreshed from disk.
    /// Returns the new path; nil when it failed.
    @discardableResult
    private func moveFiles(_ path: String, isFolder: Bool, failure: String,
                           _ work: @escaping @Sendable (Vault, VaultIndex, LocalDate) throws -> Relinked) async -> String? {
        guard let vault else { return nil }
        let isInside = { (file: String) in file == path || isFolder && file.hasPrefix(path + "/") }
        if let document, isInside(document.path) {
            await save(document)
            guard !document.isDirty else {
                errorMessage = "“\(Item.title(ofPath: document.path))” changed outside Ta Da. Choose which version to keep before moving it."
                return nil
            }
        }
        // Before the write, as a refresh while it runs can clear the selection or show Loose, and before the folder page
        // changes, which clears the selection too.
        let selected = selection, shown = shownFolder
        let index = index, today = today
        let result: Relinked
        do {
            result = try await Self.run { try work(vault, index, today) }
        } catch {
            errorMessage = Self.couldNot(failure, error)
            return nil
        }
        let newPath = result.path
        guard newPath != path else { return path }
        let moved = { (file: String) in isInside(file) ? newPath + file.dropFirst(path.count) : file }
        if isFolder {
            knownFolders = Set(knownFolders.map(moved))
            expandedFolders = Set(expandedFolders.map(moved))
            for case let (.folder(old), filter) in tagFilters where isInside(old) {
                tagFilters[.folder(old)] = nil
                tagFilters[.folder(moved(old))] = filter
            }
            updateNotes()
            if let shown, isInside(shown) { domain = .folder(moved(shown)) }
        }
        let followed = document.flatMap { isInside($0.path) ? $0 : nil }
        if let followed {
            followed.path = moved(followed.path)
            followed.isRemovedOnDisk = false
        }
        #if os(macOS)
        tabs = tabs.map(moved)
        #endif
        if let selected, isInside(selected) { selection = moved(selected) }
        if recentFiles.contains(where: isInside) { recentFiles = recentFiles.map(moved) }
        followTaskParents(moved)
        await refresh()
        if let followed, followed === document {
            // A refresh during the write may already have seen the file at its new path, so this one didn't reload it.
            await reload(followed, from: vault)
            if followed.isDirty { await save(followed) }
            if let item = followed.item, index[item.path] != item { updateIndex { $0.update(item) } }
        }
        if !result.failed.isEmpty {
            let names = result.failed.map { "“\(Item.title(ofPath: $0))”" }.formatted()
            errorMessage = "Ta Da moved “\(Item.title(ofPath: path))”, but the links in \(names) still point to the old place."
        }
        return newPath
    }

    // MARK: Lists

    /// The lists the sidebar and browser show, worked out once per change to the index or the date.
    private(set) var todayTasks: [Item] = []
    private(set) var looseTasks: [Item] = []
    private(set) var upcoming: [AgendaEntry] = []
    /// The Agenda's tasks when a day is selected, grouped as Today's are, and its entries when a week is selected.
    private(set) var agendaTasks: [Item] = []
    private(set) var agendaWeekEntries: [AgendaEntry] = []
    /// The coming occurrences of repeating tasks on the selected day, or in the selected week.
    private(set) var agendaOccurrences: [Occurrence] = []
    /// The subtask cards on the selected day or in the selected week, and in Loose tasks; empty while the setting is off.
    private(set) var agendaSubtasks: [SubtaskCard] = []
    private(set) var looseSubtasks: [SubtaskCard] = []
    /// The cards filed under each project and area, by its path.
    private(set) var parentSubtasks: [String: [SubtaskCard]] = [:]
    /// What the days in `agendaMarksRange` show: their dots.
    private(set) var agendaMarks: [LocalDate: DayMarks] = [:]
    /// Active projects with their progress.
    private(set) var projects: [ProjectProgress] = []
    /// Active projects without an area.
    private(set) var looseProjects: [ProjectProgress] = []
    /// Every area, with its active projects.
    private(set) var areas: [AreaProjects] = []
    /// The Logbook: logged tasks and projects, and the completed ones not logged yet.
    private(set) var logbook: [Item] = []
    /// `logbook` in its groups.
    private(set) var logbookGroups: [LogbookGroup] = []
    /// Every tag in use and its parents, with counts.
    private(set) var tagTree: [TagNode] = []
    /// Areas, projects, tasks and notes without a tag.
    private(set) var untaggedCount = 0
    /// Areas, projects, tasks and notes with a tag.
    private(set) var taggedCount = 0
    /// The Notes tree, below Loose.
    private(set) var folderTree: [FolderNode] = []
    /// The notes at the top level.
    private(set) var looseNoteCount = 0
    /// Folders known to be on disk: the empty ones and those holding notes at the last scan, and the ones Ta Da made
    /// since. A folder stays in the tree when its last note goes, until a scan finds it gone.
    private var knownFolders: Set<String> = []
    /// The iPhone's tag screens' lists, by tag path (nil for Untagged), while each shows.
    private(set) var phoneTagPages: [String?: TagBrowser] = [:]
    /// The tag whose page shows, spelled as the index shows it, or as last shown once no file carries it; nil
    /// elsewhere and on Untagged.
    private(set) var shownTag: Tag?
    /// The lists of the tag page or Untagged, while one shows.
    private(set) var tagPage: TagBrowser?

    /// Calendar events and Reminders, shown before each day's tasks in the Agenda.
    let integrations: IntegrationsStore
    var todayEvents: [DayEvent] { integrations.todayEvents }
    var todayReminders: [ExternalReminder] { integrations.todayReminders }
    var upcomingEvents: [LocalDate: [DayEvent]] { integrations.upcomingEvents }
    var upcomingReminders: [LocalDate: [ExternalReminder]] { integrations.upcomingReminders }
    /// The events and reminders on any fetched day.
    /// A reminder's day is the one it's due on; today's are those due today or overdue.
    func events(on day: LocalDate) -> [DayEvent] {
        day == today ? todayEvents : upcomingEvents[day] ?? integrations.pastEvents[day] ?? []
    }
    func reminders(on day: LocalDate) -> [ExternalReminder] {
        day == today ? todayReminders : upcomingReminders[day] ?? integrations.pastReminders[day] ?? []
    }

    /// Whether any event covers `day`, for the month calendar's and week strip's dots.
    func hasEvents(on day: LocalDate) -> Bool {
        !events(on: day).isEmpty
    }

    /// Settings ▸ Notifications: the app icon's badge.
    let notifications: NotificationsStore
    var todayCount: Int { todayTasks.count { !$0.properties.status.isClosed } }
    var looseCount: Int { looseTasks.count }

    /// Changes the index, then the lists. Several changes in one call update the lists once.
    private func updateIndex(_ change: (inout VaultIndex) -> Void) {
        change(&index)
        #if os(macOS)
        closeTabsOfMissingFiles()
        backPages.removeAll { !exists($0) }
        forwardPages.removeAll { !exists($0) }
        #endif
        updateLists()
    }

    /// Puts an edited item in the index. When its properties are unchanged, as when typing in its body, the lists keep
    /// their order and take the new item in place of the old; a change to its tags redoes only the tag lists.
    private func updateIndex(replacing item: Item) {
        guard let old = index[item.path], old.properties == item.properties else { return updateIndex { $0.update(item) } }
        index.update(item)
        indexRevision += 1
        if old.embeds != item.embeds { updateTrashedAttachments() }
        if old.checkboxes != item.checkboxes {
            if noteSubtasks { updateSubtaskLists() }
            let datedLines: (Item) -> [Checkbox] = { $0.checkboxes.filter { $0.due != nil } }
            let datesChanged = noteSubtasks && datedLines(old) != datedLines(item)
            if datesChanged || dailyNoteNames.date(atPath: item.path).map(agendaMarksRange.contains) == true { updateAgendaMarks() }
        }
        if let i = todayTasks.firstIndex(where: { $0.path == item.path }) { todayTasks[i] = item }
        if let i = looseTasks.firstIndex(where: { $0.path == item.path }) { looseTasks[i] = item }
        for i in upcoming.indices where upcoming[i].item.path == item.path { upcoming[i].item = item }
        if let i = agendaTasks.firstIndex(where: { $0.path == item.path }) { agendaTasks[i] = item }
        for i in agendaWeekEntries.indices where agendaWeekEntries[i].item.path == item.path { agendaWeekEntries[i].item = item }
        for i in agendaOccurrences.indices where agendaOccurrences[i].item.path == item.path { agendaOccurrences[i].item = item }
        if let i = projects.firstIndex(where: { $0.project.path == item.path }) { projects[i].project = item }
        if let i = looseProjects.firstIndex(where: { $0.project.path == item.path }) { looseProjects[i].project = item }
        if let i = logbook.firstIndex(where: { $0.path == item.path }) {
            logbook[i] = item
            for g in logbookGroups.indices {
                if let j = logbookGroups[g].items.firstIndex(where: { $0.path == item.path }) { logbookGroups[g].items[j] = item }
            }
        }
        for i in areas.indices {
            if areas[i].area.path == item.path { areas[i].area = item }
            if let j = areas[i].projects.firstIndex(where: { $0.project.path == item.path }) { areas[i].projects[j].project = item }
        }
        if old.tags != item.tags { return updateTags() }
        func patch(_ page: TagBrowser) -> TagBrowser {
            var page = page
            func patch(_ items: inout [Item]) {
                if let i = items.firstIndex(where: { $0.path == item.path }) { items[i] = item }
            }
            patch(&page.areasAndProjects)
            patch(&page.completed)
            patch(&page.notes)
            for i in page.groups.indices { patch(&page.groups[i].tasks) }
            return page
        }
        if let page = tagPage { tagPage = patch(page) }
        if !phoneTagPages.isEmpty { phoneTagPages = phoneTagPages.mapValues(patch) }
    }

    /// Counts the index changes that can alter what a project or area is or how far along it is, for views that draw them
    /// from the index (the editor's parent chips).
    private(set) var indexGeneration = 0
    /// Counts every change to the index, body-only edits included, for views that read what the index holds (search results).
    private(set) var indexRevision = 0

    /// Assigning a list equal to the old one doesn't notify the views that show it.
    private func updateLists() {
        indexGeneration += 1
        indexRevision += 1
        todayTasks = index.today(today)
        looseTasks = index.loose()
        upcoming = index.upcoming(after: today)
        projects = index.activeProjects()
        looseProjects = index.looseProjects()
        areas = index.areaProjects()
        logbook = index.items.values.filter { $0.properties.kind != .area && ($0.isLogged || $0.properties.status.isClosed) }
            .sorted(by: VaultIndex.byTitle)
        logbookGroups = LogbookGroup.groups(logbook, index: index, today: today)
        updateTrashedAttachments()
        updateTags()
        updateNotes()
        updateAgenda()
        notifications.update(index.badgePlan(today: today))
    }

    /// The selected period's tasks, entries and occurrences, the dots for the days shown, and the events and reminders to fetch.
    private func updateAgenda() {
        switch agendaSelection {
        case let .day(day):
            agendaTasks = index.agendaDay(day, today: today)
            agendaWeekEntries = []
            agendaOccurrences = index.occurrences(from: day, through: day, today: today)
        case let .week(week):
            agendaTasks = []
            agendaWeekEntries = index.agendaWeek(week)
            agendaOccurrences = index.occurrences(from: week.firstDay, through: week.firstDay.adding(days: 6), today: today)
        }
        updateSubtaskLists()
        updateAgendaMarks()
        updateIntegrations()
    }

    private func updateAgendaMarks() {
        let range = agendaMarksRange
        agendaMarks = index.dayMarks(from: range.lowerBound, through: range.upperBound, today: today,
                                     includingSubtasks: noteSubtasks, names: dailyNoteNames)
    }

    private func updateSubtaskLists() {
        switch agendaSelection {
        case let .day(day): agendaSubtasks = subtaskCards(on: day)
        case let .week(week): agendaSubtasks = subtaskCards(in: week)
        }
        looseSubtasks = noteSubtasks ? index.looseNoteSubtasks() : []
        parentSubtasks = noteSubtasks ? index.noteSubtasksByParent() : [:]
    }

    /// The subtask cards due on `day` (today's include the overdue), in `week`, or filed under a project or area.
    /// Empty while the setting is off.
    func subtaskCards(on day: LocalDate) -> [SubtaskCard] {
        noteSubtasks ? index.noteSubtasks(on: day, today: today) : []
    }

    func subtaskCards(in week: ISOWeek) -> [SubtaskCard] {
        noteSubtasks ? index.noteSubtasks(from: week.firstDay, through: week.firstDay.adding(days: 6)) : []
    }

    func subtaskCards(of parent: Item) -> [SubtaskCard] {
        parentSubtasks[parent.path] ?? []
    }

    /// Ticks a subtask line in its file. False, with an error shown, when the file no longer has the box there.
    @discardableResult
    func tick(_ box: Checkbox, in path: String) async -> Bool {
        await write(box, in: path) { ChecklistEditor.click(box, in: $0) }
    }

    /// Sets a subtask line's marker in its file. False, with an error shown, when the file no longer has the box there.
    @discardableResult
    func setMarker(_ marker: Character, of box: Checkbox, in path: String) async -> Bool {
        await write(box, in: path) { ChecklistEditor.setMarker(marker, of: box, in: $0) }
    }

    nonisolated private final class Wrote: @unchecked Sendable { var value = false }

    private func write(_ box: Checkbox, in path: String, _ change: @escaping @Sendable (String) -> String?) async -> Bool {
        let wrote = Wrote()
        await edit(path) { text in
            guard let changed = change(text) else { return text }
            wrote.value = true
            return changed
        }
        if !wrote.value, errorMessage == nil {
            errorMessage = "Couldn’t change “\(box.title)” in “\(Item.title(ofPath: path))”: the line changed meanwhile."
        }
        return wrote.value
    }

    /// A file line the document opening next scrolls to.
    var pendingLine: PendingLine?

    struct PendingLine: Equatable {
        var path: String
        /// 0-based, in the whole file.
        var line: Int
    }

    /// Shows a note's file with `box`'s line at the top of the page.
    func open(_ box: Checkbox, in path: String) {
        pendingLine = PendingLine(path: path, line: box.lineIndex)
        #if os(macOS)
        selection = path
        #endif
    }

    /// The days the Agenda shows: the selected week, or when the month is open, every week of its month.
    var agendaRange: ClosedRange<LocalDate> {
        let week: ISOWeek
        switch agendaSelection {
        case let .day(day): week = day.isoWeek
        case let .week(selected): week = selected
        }
        let weeks = agendaAnchor.isoWeeksOfMonth
        guard agendaMonthOpen, let first = weeks.first, let last = weeks.last else {
            return week.firstDay...week.firstDay.adding(days: 6)
        }
        return first.firstDay...last.firstDay.adding(days: 6)
    }

    /// The days `agendaRange` shows and those of the page before and after it (a week, or a month), which a swipe draws.
    var agendaMarksRange: ClosedRange<LocalDate> {
        let range = agendaRange
        guard agendaMonthOpen else { return range.lowerBound.adding(days: -7)...range.upperBound.adding(days: 7) }
        let month = agendaAnchor.startOfMonth
        let first = month.addingMonths(-1).isoWeeksOfMonth.first?.firstDay ?? range.lowerBound
        let last = month.addingMonths(1).isoWeeksOfMonth.last?.firstDay.adding(days: 6) ?? range.upperBound
        return first...last
    }

    /// Steps the Agenda a day, or a week when a week is selected.
    func stepAgenda(by offset: Int) {
        switch agendaSelection {
        case let .day(day): agendaSelection = .day(day.adding(days: offset))
        case let .week(week): agendaSelection = .week(week.adding(weeks: offset))
        }
    }

    func showAgendaToday() {
        agendaSelection = .day(today)
    }

    /// Fetches events and reminders from the earlier of today and the first day shown to the later of Upcoming's last
    /// date, the end of next month, which the month calendar shows, and the last day shown, but no more than a year
    /// ahead of today.
    private func updateIntegrations() {
        let range = agendaRange
        integrations.update(today: today, from: range.lowerBound,
                            through: max(range.upperBound, Self.integrationsWindowEnd(today: today, upcomingLast: upcoming.last?.date)))
    }

    static func integrationsWindowEnd(today: LocalDate, upcomingLast: LocalDate?) -> LocalDate {
        min(max(upcomingLast ?? today, endOfNextMonth(after: today)), today.adding(days: 365))
    }

    static func endOfNextMonth(after day: LocalDate) -> LocalDate {
        let (year, month) = day.month >= 11 ? (day.year + 1, day.month - 10) : (day.year, day.month + 2)
        return LocalDate(year: year, month: month, day: 1)!.adding(days: -1)
    }

    /// Assigning a value equal to the old one would still redraw the Notes sidebar.
    private func updateNotes() {
        let tree = index.folderTree(folders: knownFolders), loose = index.looseNotes().count
        if tree != folderTree { folderTree = tree }
        if loose != looseNoteCount { looseNoteCount = loose }
    }

    /// Finds the folders on disk again. A folder page whose folder is gone shows Loose.
    private func rescanFolders(_ vault: Vault) async {
        let empty = await Self.run { vault.emptyFolders() }
        let known = empty.union(index.notes.map { Vault.folder(of: $0.path) }.filter { !$0.isEmpty })
        if known != knownFolders {
            knownFolders = known
            updateNotes()
        }
        if let folder = shownFolder, !folder.isEmpty, !(await Self.run { vault.folderExists(folder) }) { domain = .folder("") }
    }

    /// The tag tree, the tagged and Untagged counts and the tag pages.
    private func updateTags() {
        tagTree = index.tagTree()
        untaggedCount = index.items.values.count { !$0.isLogged && $0.tags.isEmpty }
        taggedCount = index.items.values.count { !$0.tags.isEmpty }
        updateTagPage()
        if !phoneTagPages.isEmpty {
            phoneTagPages = Dictionary(uniqueKeysWithValues: phoneTagPages.keys.map { ($0, phoneTagPage(for: $0)) })
        }
    }

    /// Keeps the tag screen's lists for `path` (nil for Untagged) current while it shows.
    func showPhoneTagPage(_ path: String?) {
        phoneTagPages[path] = phoneTagPage(for: path)
    }

    func hidePhoneTagPage(_ path: String?) {
        phoneTagPages[path] = nil
    }

    private func phoneTagPage(for path: String?) -> TagBrowser {
        index.tagBrowser(path.flatMap { tag(at: $0) ?? Tag($0) })
    }

    private func updateTagPage() {
        guard case let .tag(path) = domain else {
            shownTag = nil
            tagPage = nil
            return
        }
        shownTag = path.flatMap { path in tag(at: path) ?? (shownTag?.path == path ? shownTag : Tag(path)) }
        tagPage = index.tagBrowser(path == nil ? nil : shownTag)
    }

    var folderDisplayName: String { vault.map { Self.displayName(for: $0.root) } ?? "" }

    /// "iCloud Drive/Work" or "Obsidian/Personal" for folders in iCloud Drive (the Ta Da folder is "iCloud Drive/Ta Da"),
    /// otherwise the folder's name.
    static func displayName(for root: URL) -> String {
        let components = root.pathComponents
        if let mobile = components.firstIndex(of: "Mobile Documents"), mobile + 1 < components.count {
            let container = components[mobile + 1]
            let rest = components.dropFirst(mobile + 2)
            if container == "com~apple~CloudDocs" { return (["iCloud Drive"] + rest).joined(separator: "/") }
            if container.hasSuffix("~obsidian"), rest.first == "Documents" { return (["Obsidian"] + rest.dropFirst()).joined(separator: "/") }
            if container == taDaContainerFolder {
                return rest.first == "Documents" ? (["iCloud Drive", "Ta Da"] + rest.dropFirst()).joined(separator: "/") : "iCloud Drive"
            }
        }
        return root.lastPathComponent
    }
}
