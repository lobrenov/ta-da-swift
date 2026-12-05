# Ta Da — Layout v2

## Context
Three window layouts, picked in Settings ▸ Appearance:
- **Roomy:** today's sidebar, browser and document, refined: inset panels and tabs over the document.
- **Comfortable:** a labelled 72pt rail, one list panel, the document.
- **Compact:** a 44pt icon rail under a title bar that spans the rail and the list panel, one list panel, the document.

Every layout has tabbed browsing. The designs are the Layout v2 boards (Roomy, Comfortable, Compact, Settings ▸ Appearance).

## Decisions
- **Layout setting:** device settings (`SettingsStore`), as the light/dark appearance is. Not in the folder's `settings.json`, so the Obsidian plugin and `docs/file-format.md` don't change.
  - `layout`: `roomy` (default), `comfortable`, `compact`.
  - `agendaPlacement`: `left` (default), `right`. Comfortable and Compact only.
  - `notesLayout`: `tree` (default), `twoPane`. Comfortable and Compact only. Roomy keeps today's two-pane Notes.
- **Roomy's sidebar:** Search, Agenda, the Tasks | Tags | Notes switch and its list; at the foot Logbook, Attachments, Trash, the vault switcher (folder line) and Settings.
- **Chrome:** the window is the `side` tone. The browser and document are inset panels: `bg`, a 1pt `border` ring, radius 10, 8pt gutters between and after them and 8pt below. A panel's title band (40pt) belongs to its column, so band and body edges line up.
- **Tabs:**
  - A tab shows what `DocumentPane` shows: a task, note, project or area file. Browser pages aren't tabs.
  - A plain click opens the file in the foreground tab, in place of its file.
  - ⌘-click a file or note opens it in a new background tab, after those already opened from the foreground tab; ⇧⌘-click in a new foreground tab. This replaces ⌘-click's add-to-selection in lists; several rows are picked with ⇧-click and ⌘A.
  - The file menu on a task, note, project or area adds Open in New Tab and Open in New Background Tab.
  - Shortcuts act on the foreground tab's file.
  - Picking another domain keeps the foreground tab, except a project's or area's own file when its page is picked.
  - ⌘W closes the foreground tab (the window when it's the last); ⌥⌘W is Close All. ⌃Tab / ⌃⇧Tab step tabs. No ⌘1–9 (⌘1–4 are taken).
  - The strip ends with +, the quick switcher opening its pick in a new tab. The browser's band has Back and Forward (⌘[ / ⌘]) through the domains shown.
  - The strip sits in the document panel's title band. Tabs are 28pt, radius 7, equal width (up to 220pt), narrowing only when the strip is full. The foreground tab is `bg` with a `border` ring.
  - Tabs are kept per window and restored on relaunch. A tab whose file is gone closes.
  - In-window tabs, not macOS window tabs (which repeat the sidebar).
- **Attachments → Files:** the sidebar row, view and menus are renamed in Part 3, with the rails.
- **iPhone:** unchanged.

## Part 1 — Settings ▸ Appearance design (canvas)
The Appearance boards on the canvas's Layout spike page. No repo change.

## Part 2 — Roomy with tabs
1. Chrome: the inset panels and the band per column, on `NavigationSplitView` if its sidebar takes the `side` tone and the gutters; else the sidebar becomes Ta Da's own column (Part 3 needs it). Check: design renders match the Roomy board.
2. Sidebar order: the switch under Agenda; Logbook, Attachments and Trash at the foot above the folder line and Settings; no New buttons (File ▸ New… and the notes folders' menus have them).
3. Tab model on `AppModel`: tabs, the foreground tab, open (foreground, background, in place), close, step, restore. Check: unit tests for each, and for a deleted or renamed file.
4. Clicks and menus: ⌘-click and ⇧⌘-click on file and note rows in the sidebar, browsers, search and the Agenda; the two file menu items; ⇧-click and ⌘A keep multi-pick. Check: unit tests for what each click opens.
5. Tab strip and keys: ⌘W, ⌃Tab, ⌃⇧Tab, the close button. Every document shortcut acts on the foreground tab. Check: unit tests; the suite passes.
6. Docs: `docs/architecture.md` (Window, Shortcuts), the design framework's As built, release notes and a minor version.

## Part 3 — Layout options
1. Settings: Themes becomes Appearance, with Layout (the three cards and the two sub-settings, off in Roomy) above the Themes sections.
2. Comfortable: the labelled rail, the list panel, Tasks' drill-in (root list, then a project; ‹ Tasks, ⌘[ and the mouse back button go up), Notes as a tree.
3. Compact: the 44 rail under the shared title bar.
4. Agenda on the right: a 320 panel, toggled from its band or the tab strip's end.
5. Attachments → Files.
6. Tests for each layout's sections, the drill-in stack and the sub-settings; design renders per layout.
7. Docs, release notes and a minor version. The boards move into the canvas's macOS reference page and the Layout spike page is deleted; this plan moves to `archive/`.
