# Ta Da — Tables v3 iOS build plan

## Context
On the iPhone a Live table edits as a grid, as on the Mac: a tap puts the caret in a cell, the keyboard bar's Table options key opens the table's options, a wide table scrolls sideways and holds still while you type in it, and strips add a column or row. Task: `tasks/Tables v3.md` (iOS support). Follows `docs/build plans/archive/tables v3.md`.

Starting point, as read in the code on 2026-12-08 (editor `0.16.0-live.16`, app 0.52.0):
- The iPhone draws a table as one image in the table style (`MarkdownStyler.renderTable`). A caret in its lines reveals the `|` source, which wraps at the phone's width.
- The grid (`TableGridView`, `TableGridView+Handles`, `+Strips`), `TableCellEditor`, the host's reconcile and edit guard (`NativeTextView+TableGrid.swift`) and `WideTableOverlay` are `#if os(macOS)`; the coordinator's caret stepping is `canImport(AppKit)`. Only `TableGridView+Handles` (hover, drag, cursors, `NSEvent`) and `+Strips`' hover and tooltips use AppKit beyond `NSView`; `TableCellEditor` is a `NativeTextView`, which iOS has.
- A wide table (wider than the column once its minimums don't fit) is a `collapsedSourceScrollable` block, whose image the fragment leaves to `WideTableOverlay`, which iOS doesn't have: at rest the iPhone shows blank space for it, and a caret in it reveals its wrapped source (simulator render, I1).
- `LiveEditor` sets `liveTables` and `tableAccent` only on the Mac. On the iPhone, press and hold on a checkbox or callout title opens `CheckboxMenu` or `CalloutMenu` as a popover (`MenuRequest`), with a medium tap; the keyboard bar (`EditorKeyboardBar`) is the editor's `inputAccessoryView`, acting through `SlashCommandProxy`; undo is UIKit's text undo manager.

## Decisions
- **Scope**: the iPhone's Live editor. iPad follows the same code later. Source mode shows the raw markdown.
- **Same grid**: `liveTables` on iOS too. Cells, writes (one splice of the changed lines, padded as the source is), undo steps, widths, the table style and the caret never entering the source are the Mac's. The iPhone draws no grips and has no row or column selection, copy or drag.
- **Tap**: a tap in a cell gives it the keyboard with the caret at the tap point; the focused cell shows only the caret, as on the Mac; the keyboard bar (formats, `/`, `#`, undo and redo, hide keyboard) acts on that cell, as on the Mac's cell editor. Return adds a line break (`<br>`). A hardware keyboard's Tab, Shift-Tab and arrows move as on the Mac.
- **Table options**: while a cell has the keyboard, the keyboard bar shows a Table options key after `#`. It swaps the keyboard for a panel at the keyboard's height, as Aa swaps in the formatting keyboard (one replaces the other). The panel is for the caret's cell: Row n (Insert above, Insert below, Delete row); Column · its header (Insert left, Insert right, Delete column); Align (left, centre, right; the current one in `accent` on its tint); Delete table. Its titles are the engine's menu items'; the deletes are `deadline` red. It stays open after an action and follows the caret, which an insert or delete moves with its cell (a deleted cell's to the one in its place); Delete table gives the text the keyboard and closes it. A tap beside a table, which lands at its start, puts the caret at the end of the line above (into the first cell when the table starts the document). Press and hold in a cell stays the text's (loupe, selection); the iPhone has no table menu popover, rings, blur or lift.
- **Sideways scroll**: a wide table sits in its own horizontal scroll view; the page scrolls vertically. Its offset is kept through edits, relayouts and file switches (`tableHorizontalScrollOffsets`). While typing, it scrolls sideways only when the caret leaves its visible part, by the least that shows it, and the page moves only to keep the caret 12pt above the keyboard bar, as it does for text. A relayout (a cell growing, a column widening) never scrolls the page or the table by itself.
- **Strips**: no hover, so the strips show while a cell of that table has the keyboard. Same look and 16pt size as the Mac's, each with a 32pt touch target; a tap adds the column or row with the caret in its first cell.
- **Design**: the iOS Tables boards (a cell editing with the keyboard bar and strips; a wide table scrolled sideways while typing; Table options in the keyboard's place), approved 2026-12-08; Table options replaced press and hold after testing on the iPhone, 2026-12-08.

## Milestones
The milestones run in order on `feat/tables-v3-ios` here and `tables-v3-ios` in the fork. Each ends with its check passing, then commits, is reviewed and fixed per the stage loop. Fork work follows its Workflow: the fork folder dragged into `TaDa.xcworkspace` while working, a `-live.<n>` tag at the end, then the pin bumped here.

### I1 — Design
- Confirm on the simulator what a narrow table, a wide table and a caret in a table show today.
- A canvas page of iPhone boards: a cell being edited with the keyboard bar and the strips; a wide table scrolled sideways while typing; Table options in the keyboard's place.
- Check: the user reviews the boards; Decisions updated from them.

### I2 — Shared grid (fork)
- `TableGridView`'s layout, cells, writes, keys and adds, `TableCellEditor`, the edit guard, undo and focus, and the coordinator's caret stepping move to shared code with the `Platform/Platform.swift` names. Hover, grips, drag, cursors, the strips' drawing and tooltips, and the key dispatch by `NSResponder` selector stay macOS-only. The reconcile stays with `WideTableOverlay` until I3 gives iOS a host; until then iOS has no grids (`hasTableGrids` false).
- Check: macOS tests pass unchanged; the fork builds for iOS.

### I3 — The grid on iOS (fork, app)
- Fork: an iOS host for the grid (the horizontal scroll view `WideTableOverlay` is on the Mac) and the reconcile shared to place it; the styler's grid reservation (`appendTableGrid`) on iOS; taps focus cells; the iOS `becomeFirstResponder` and `resignFirstResponder` call the grid's focus hooks; the cell editors take the host's `inputAccessoryView`, input view and `SlashCommandProxy`; table edits register with UIKit's undo manager; hardware keys (the caret's rect from `caretRect(for:)` for the edge-line and column checks).
- App: `LiveEditor` sets `liveTables` and `tableAccent` on iOS.
- Check: iOS tests driving the text view: a tap focuses a cell, typing (`**b**`, `- [ ] x`, a wikilink) writes padded lines, Return makes `<br>`, undo and redo through the undo manager restore table and caret, the caret never lands in the source. Manual on the iPhone: SampleVault tables, keyboard bar on a cell.

### I4 — Sideways scroll and steady typing (fork, app)
- The scroll per Decisions: kept offset, least scroll to the caret, no scroll from a relayout; the app's caret-above-the-bar rule follows a cell's caret.
- Check: iOS tests: typing in a cell scrolled into view keeps the table's and the page's offsets; a growing cell keeps them; the offset survives a file switch. Manual on the iPhone: a wide table, typing at its right edge, rotating.

### I5 — Table options (fork, app)
- Fork: a table cell's text view gives the caret's row, its column's header text and the menu items in groups (row, column, alignment, Delete table). No press-and-hold menu on iOS. A structural change keeps the cell's keyboard. A caret at a table's start moves off it.
- App: the Table options key in `EditorKeyboardBar` and its panel in the keyboard's place, per Decisions.
- Check: iOS tests: the groups follow the caret; each action is one undo step and keeps the cell focused; press and hold on a cell opens no menu; a caret at a table's start goes to the line above. Manual: each item, Delete table, alignment, Aa and Table options swapping.

### I6 — Strips (fork)
- Strips shown while a cell of the table has the keyboard, with 32pt touch targets; a tap adds per Decisions.
- Check: iOS tests: strips show with a focused cell and hide without; a tap adds a column or row with the caret in its first cell, one undo step. Manual on the iPhone.

### I7 — Docs and release
- Fork: `FORK.md` change 23 (iOS grid, scroll, table options, strips) and its tests; tag the next `-live.<n>`; bump the pin.
- `docs/architecture.md` (Tables, and the iPhone editor's paragraph), `docs/design/design-framework.md` (table grid's In the app row and As built), `docs/design/components/Menu/README.md` (the keyboard bar's Table options).
- Canvas: fold the iPhone boards into the iOS reference page; delete the feature page.
- Version, Build bump and release notes (`docs/versioning.md`); the release itself is the user's call. Move this plan to `docs/build plans/archive/`, list it in `completed plans.md`, and mark the task done.
