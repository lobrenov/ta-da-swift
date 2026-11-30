# Ta Da — Swift native features v1

## Context
Three features that need the paid Apple Developer Program's capabilities, on iPhone and Mac:
- **Widgets**: Today and Agenda on the Home Screen and the Mac desktop, a count, the ring and the next task on the iPhone Lock Screen, and Add Task and Agenda controls for Control Centre, the Lock Screen, the Action Button and the Mac menu bar. Design: the canvas's Widgets & Controls page.
- **Share extension**: share a web page or some text to Ta Da from any app, and it becomes a task in Loose tasks: the title from what was shared, the link in the body.
- **Ta Da folder**: onboarding's second choice, a Ta Da folder in iCloud Drive that the app makes and opens, as Obsidian's folder sits at iCloud Drive's top level.

Widgets and the share extension share data with the app through an App Group; the Ta Da folder is the app's iCloud container. Both need provisioning profiles, on the Mac too (embedded in the Developer ID build). Auto-update v1 Part 3 (paid team, Developer ID, notarisation, automatic signing in the export) comes first. Tip jar v1 comes after.

## Decisions
- **Order**: Part 1 Capabilities, Part 2 Widgets, Part 3 Share extension, Part 4 Ta Da folder. Part 1 ships with Part 2.
- **Versions**: Parts 2, 3 and 4 each ship as the next `y` version (by decision, tag `feature`); fixes between them are `z`.
- **Capabilities**, set up once in Part 1:
  - App Group `group.com.lobrenov.TaDa` on the app and both extensions, on both platforms.
  - iCloud container `iCloud.com.lobrenov.TaDa`, iCloud Documents, on the app only (production environment for Developer ID builds).
  - Automatic signing gives the profiles; `make-release.sh`'s Developer ID export embeds them (`-allowProvisioningUpdates`).
- **Entitlements**: the Mac app keeps `TaDa/TaDa.entitlements` (`CODE_SIGN_ENTITLEMENTS[sdk=macosx*]`); the iPhone app gets `TaDa/iOS/TaDa.entitlements` (`CODE_SIGN_ENTITLEMENTS[sdk=iphone*]`). Each extension has its own entitlements file with the group.
- **Extensions**: `TaDaWidgets` and `TaDaShare`, each for iOS and macOS, each with a synchronised folder of its own, embedded in the app. `TaDaWidgets` doesn't link TaDaCore or read the folder, so dates it shares with the app are `YYYY-MM-DD` strings. `TaDaShare` links TaDaCore to write its task to the folder on iPhone (Part 3). Bundle IDs `com.lobrenov.TaDa.Widgets` and `com.lobrenov.TaDa.Share`.
- **URL scheme**: `taDa://file/<path>` opens a task: `CFBundleURLTypes` in `TaDa/Info.plist` and `TaDa/iOS/Info.plist`, and `onOpenURL` calling `reveal(.file(path))`.
- **Sync beside `SpotlightSync`**: `WidgetSync` and `ShareIntake` start where `SpotlightSync` does, on Mac and iPhone.
- **Not in v1**: iPad; anything listed under each part's Not in v1.

## Part 1 — Capabilities
1. Register the App Group and the iCloud container for the paid team. Add the entitlements files and a placeholder `TaDaWidgets` extension with the group. Check: the app builds for Mac, the iPhone simulator and the iPhone; `codesign -d --entitlements -` shows the group and the container on the app and the group on the appex; the placeholder appears in the widget gallery; `make-release.sh --dry-run` exports with the profiles embedded and `spctl` still reports `source=Notarized Developer ID`.
2. `docs/releases.md` (the capabilities, and the embedded profiles replacing "no provisioning profile, so builds don't expire") and a new Targets section in `docs/architecture.md`. Check: the docs match the project.

### Risks
- The first Developer ID build with an embedded profile changes how the app is signed; Part 2's release checks that a Sparkle update from the last release keeps the folder.

## Part 2 — Widgets

### Decisions
- **Snapshot**: `WidgetSnapshot` (Codable), a JSON file in the group container:
  - whether a folder is open
  - Today: open tasks due today or overdue, in the Agenda's order (title, path, due date, overdue), and the counts (open, overdue, done today)
  - the next days for the large widget: each day's open tasks, through the next 7 days
  - the next task after today, for the empty state
  - the theme's colours for the current theme set, light and dark (`accent`, `due`, `deadline`, `done`, `muted`, text and background)
  - `today`, so the extension knows when the snapshot is stale
- **Writing it**: `WidgetSync` in `TaDa/Widgets/`, like `SpotlightSync`: it watches the index, state and theme, writes the snapshot a second after a change, if it changed, then calls `WidgetCenter.shared.reloadAllTimelines()`. The snapshot is built by an `AppModel` extension from the Agenda's own queries.
- **Timeline**: one entry now and one at the next midnight. After midnight, before the app writes a new snapshot, the extension moves Today on itself: tasks of the new day join Today, and yesterday's open ones count as overdue.
- **Widgets**, as designed:
  - Small: Today count ("6 today", "4 overdue"); Add Task (a link to the app).
  - Medium: Today, a header with the count and +, then the first 4 rows with checkboxes and date chips.
  - Large: Agenda, today then the following days.
  - Lock Screen (iPhone): inline "6 today · 4 overdue", circular ring of today's tasks done, rectangular next task.
  - Empty: "All clear · 3 tomorrow" (small), "Nothing due today · Next: <title> · <day>" (medium). No folder: "Open Ta Da".
  - Theme colours from the snapshot; the system's tinted and clear renderings use `widgetAccentable` on the accent parts.
  - Tapping a row opens the task (`taDa://file/<path>`); tapping elsewhere opens the Agenda.
- **Completing from a widget**: `CompleteWidgetTaskIntent` (path parameter), in a file shared by both targets. `TaDaWidgets` sets the compilation condition `TADA_WIDGETS`, and the app's `perform` is behind `#if !TADA_WIDGETS`. It conforms to `LiveActivityIntent`, so it runs in the app's process: the app opens its folder (`model.ready()`), finds the task with `intentItem(_:title:)` and `CompleteTaskIntent`'s already-closed check, sets it Done with `setStatus` (so undo, repeating tasks and the logbook work as in the app), and the snapshot is written again. The widget shows the box ticked straight away (`invalidatableContent`).
- **Controls**: `ControlWidgetButton`s whose intents are shared by both targets and open the app:
  - Add Task: Quick Entry on the Mac; on iPhone, a new task as the iPhone's + makes one. `OpenRequest` gains `.newTask`; on the Mac, `AppDelegate` observes it and opens Quick Entry as its hotkey does.
  - Agenda: the Agenda on today; its label shows today's count from the snapshot.
  - Available in Control Centre, the Lock Screen and the Action Button on iPhone, and Control Centre and the menu bar on the Mac.
- **Not in v1**: a widget for one project or area; configurable widgets; completing from the Lock Screen (accessory widgets can't hold buttons); a Mac-only design.

### Steps
1. **Snapshot and sync** (me). `WidgetSnapshot` (in a folder both targets build), the `AppModel` extension that builds it, `WidgetSync`, and a store protocol so tests record writes. Check: `TaDaTests/WidgetTests.swift`, written first: Today's rows and order, overdue, counts, the next days, the next task, the no-folder snapshot, the theme colours; a sync writes only on change; moving Today on at midnight.
2. **Widget views** (Home Screen, Lock Screen, empty and no-folder states), replacing the placeholder. Check: `#Preview(as:)` for each family and state; the iPhone simulator's Home Screen and Lock Screen, screenshots compared with the canvas, light and dark, two theme sets.
   *Delegate: `swift-dev`, with this file, the canvas boards and the snapshot type. After step 1. Runs in parallel with step 3.*
3. **Intents and controls** (me). `CompleteWidgetTaskIntent`, the two control intents, `OpenRequest.newTask` on Mac and iPhone, the URL scheme. Check: tests that the complete intent's model call sets Done and rewrites the snapshot, and that `.newTask` opens Quick Entry (Mac) and a new task (iPhone); in the simulator, ticking a task in the medium widget writes `status: Done` (`git diff SampleVault`), and each control opens the right place.
4. **Review**. The diff against this plan's decisions.
   *Delegate: `code-reviewer`, given the diff and this file, not my conclusions.*
5. **Docs and release** (me). `docs/architecture.md` (Widgets), the design framework's In the app table, the canvas's iOS and macOS reference pages updated from the Widgets & Controls page and that page deleted; release notes. Check: `xcodebuild … test -skip-testing:TaDaUITests` passes; a Sparkle update from the last release keeps the folder and shows the widgets; the iPhone build has them on the device.

### Risks
- `LiveActivityIntent` running in the app is how the intent reaches the folder; if the app can't open the folder in the background (iCloud not downloaded), the intent fails and the widget's tick reverts. The snapshot holds only what's in the index, so it never shows a task the app can't find.
- The extension's memory limit: the snapshot stays small (Today and 7 days, titles only).

## Part 3 — Share extension

### Decisions
- **Accepts**: one web URL (`NSExtensionActivationSupportsWebURLWithMaxCount` 1) or plain text (`NSExtensionActivationSupportsText`). Images and files aren't offered.
- **Sheet**: "Add to Ta Da", a one-line title field (focused, text selected), the link below it in `link` and truncated in the middle, and Cancel and Add (↵). Add is off while the title is empty. The theme's accent; system sheet chrome.
- **Title**: what the sharing app gives: the item's `attributedContentText` (Safari's page title) for a URL, else the URL's host; for text, the text with its line breaks as spaces. Nothing else is taken from the text.
- **Direct write (iPhone)**: the iPhone app keeps the open folder's bookmark in the group's `UserDefaults` (`vaultBookmark`, removed when no folder is open). The extension resolves it, starts access, and writes the task with `ShareInbox.addTask(_:to:today:)`: `QuickEntryDraft.text(today:)` with the URL appended, through `Vault(root:).create(_:in:title:)`. The app's folder watcher picks the file up as it does any file added from outside.
- **Inbox**: when there's no bookmark, it doesn't resolve, or the write fails, and always on the Mac (the folder's access belongs to the app alone), the extension leaves the share in `Inbox/` in the group container, one JSON file per share (`<UUID>.json`: `title`, `url?`, `sharedAt`), so the extension and the app never write the same file. A share is written to the folder or the inbox, never both. The type, `addTask(_:to:today:)` and the folder's location are in `ShareInbox.swift`, built by both targets. After writing either, the extension posts the Darwin notification `com.lobrenov.TaDa.share`.
- **Intake**: `ShareIntake` in `TaDa/Share/` takes the inbox when the folder is ready, when the app becomes active, and on the notification. For each file, oldest first: `addTask(title, in: nil, due: nil, tags: [], note: url)`, then the file is deleted. A file whose task wasn't written stays for the next intake; with no folder open, the inbox waits.
- **The task**: the same either way, as Siri's Add Task writes it: Loose tasks, `status: Not Started`, `createdDate` today, the file named from the title with the app's collision rules, the URL on its own line under the frontmatter.
- **Not in v1**: choosing a project or area, a due date, tags; page metadata (LinkPresentation); images and files; opening the task after sharing; Share… from inside Ta Da (its own item on the task note).

### Steps
1. **Target** (me). Add `TaDaShare`, linking TaDaCore, its Info.plist (activation rule above) and entitlements with the App Group. A placeholder sheet that, on iOS, resolves the group's bookmark and writes a file to the folder. Check: the app builds for Mac, the iPhone simulator and the iPhone; `codesign -d --entitlements -` shows the group on the appex; Ta Da is in Safari's share sheet on both; on the iPhone, with a folder from Files (On My iPhone and iCloud Drive), the placeholder's file appears in the folder with Ta Da not running. If it doesn't, the direct write is dropped and the inbox is the only path.
2. **Inbox and intake** (me). `ShareInbox` (entry type, write, read in order, delete, `addTask(_:to:today:)`), the iPhone app's group bookmark, and `ShareIntake`, with the Darwin notification observer. Check: `TaDaTests/ShareTests.swift`, written first: a URL share writes the title and the link in the body, directly and through the inbox; a text share has no body; a second share of the same title gets the next free name; each entry is written once and deleted; with no folder, entries stay until one opens; the group bookmark follows the open folder and is removed with it.
3. **Sheet** (iOS `UIViewController` and macOS `NSViewController`, each hosting one SwiftUI view). Reads the item, fills the title, writes the task to the folder (iOS) or the inbox entry, posts the notification, completes the request. Check: in the iPhone simulator, Safari ▸ Share ▸ Ta Da adds the task with Ta Da not running (`git diff SampleVault`), and with no folder open, when one next opens; on the Mac, from Safari with Ta Da running (the task appears at once) and quit (it appears at launch); sharing selected text from Notes.
   *Delegate: `swift-dev`, with this file and `ShareInbox.swift`. After `ShareInbox` exists in step 2; runs in parallel with the rest of step 2.*
4. **Review**. The diff against this plan's decisions.
   *Delegate: `code-reviewer`, given the diff and this file, not my conclusions.*
5. **Docs and release** (me). `docs/architecture.md` (Share extension), the design framework's In the app table; release notes. Check: `xcodebuild … test -skip-testing:TaDaUITests` passes; the release's Mac app and the iPhone build show Ta Da in the share sheet.

### Risks
- An extension resolving the app's bookmark isn't documented by Apple; step 1 proves it on the device, and an iOS update that stops it sends shares to the inbox, where they wait until Ta Da next opens.
- The Darwin notification reaches the Mac app only while it runs; the launch and activation intakes cover the rest.

## Part 4 — Ta Da folder

### Decisions
- **Container**: public to iCloud Drive (`NSUbiquitousContainers`: `NSUbiquitousContainerIsDocumentScopePublic` YES, `NSUbiquitousContainerName` "Ta Da", `NSUbiquitousContainerSupportedFolderLevels` Any) in both Info.plists. The folder Ta Da opens is the container's `Documents`, which iCloud Drive and Finder show as "Ta Da" with the app's icon.
- **Layout**: the container's `Documents` is the chosen folder, as any other, so Ta Da's own files are in iCloud Drive ▸ Ta Da ▸ Ta Da ▸ tasks (and projects, areas, attachments, logbook). No change to `docs/file-format.md`.
- **Onboarding** (`FolderPickerView`):
  - The text says what each choice is for: the Ta Da folder to keep tasks on their own, or a folder you choose (an Obsidian vault, say) to keep them beside your notes.
  - **Use the Ta Da Folder** (prominent, default) and **Choose Folder…** (bordered) below it.
  - With iCloud off or no account (`FileManager.ubiquityIdentityToken` nil), Use the Ta Da Folder is off, with "Sign in to iCloud to use the Ta Da folder." under it.
  - The same view shows when the saved folder is gone, so both choices are there too.
- **Opening it**: `AppModel.useTaDaFolder()` gets the container with `url(forUbiquityContainerIdentifier:)` off the main actor, makes `Documents` if it's missing, and opens it through `choose(_:)`, so it's remembered and listed with the other folders. An existing Ta Da folder (another device, a reinstall) opens as it is. A new one opens empty, as a new folder does today.
- **Name**: `displayName(for:)` and `RememberedVault` name the container's `Documents` "Ta Da", in "iCloud Drive", as they special-case iCloud Drive and Obsidian today. Settings' folder list and the folder line otherwise treat it as any other folder.
- **Not in v1**: starter tasks in a new folder; moving files between the Ta Da folder and another; Settings' own Use the Ta Da Folder (Choose Folder… can pick it in iCloud Drive).

### Steps
1. **Design** (me). Onboarding with both choices, and the iCloud-off state, on the Mac and iPhone, on a new canvas page. Check: you approve the boards.
2. **Container** (me). `NSUbiquitousContainers` in both Info.plists (with a new build number, so iCloud Drive picks up the folder's name). Check: `url(forUbiquityContainerIdentifier:)` returns a URL on the Mac and the iPhone.
3. **Onboarding** (me). `useTaDaFolder()`, the two buttons, the iCloud-off state, the folder's name. Check: `TaDaTests` for `useTaDaFolder` with an injected container URL (makes `Documents`, opens it, remembers it; an existing folder's files are read; no container is the iCloud-off state) and for the name ("Ta Da", in "iCloud Drive"); on the iPhone and the Mac, a first run with Use the Ta Da Folder, then a new task appears in iCloud Drive ▸ Ta Da ▸ Ta Da ▸ tasks on the other device.
4. **Docs and release** (me). The design framework (onboarding in As built and In the app), `docs/architecture.md`, the canvas's reference pages updated from the feature page and that page deleted; release notes. Check: `xcodebuild … test -skip-testing:TaDaUITests` passes; the release's Mac app shows the folder in Finder's iCloud Drive.

No subagents: the steps are short and each needs the one before.

### Risks
- On a second device the folder's files arrive from iCloud after it opens; the folder watcher picks them up as they download, as with any iCloud folder.
- The folder's name and icon show in iCloud Drive only after a build with a new `CFBundleVersion`.
- Obsidian on iPhone opens vaults only in its own folder, so the Ta Da folder suits people who use Ta Da on its own; the onboarding text says so.
