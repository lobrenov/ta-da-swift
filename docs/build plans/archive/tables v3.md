# Ta Da — Tables v3 build plan

## Context
The Mac's Live table grid takes the theme's colours, its grip menus gain Delete table, and edge strips add a column or row. Task: `tasks/Tables v3.md`. Design: Table grid · theme alignment, rightClickMenu · Delete table, Table grid · add a row or column.

Starting point, as checked on 2026-12-08 (editor `0.16.0-live.15`):
- `TableGridView.draw` (Live, macOS) and `MarkdownStyler.renderTable` (the image, on iPhone) draw the header fill as `theme.mutedText` at 8%, the frame and lines at 50%, with square corners.
- The app already passes `code` (`CodeBlockStyle(background:)`), `border` (`imageEmbed.file.border`) and `accent` (`tableAccent`) to the engine in `LiveEditor`.
- `TableGridView+Handles.showMenu` builds the grip menus: row (Insert above, Insert below, Delete row), column (Insert left, Insert right, Delete column; Align left, centre, right). `deleteTable(actionName:)` exists: deleting the last row or only column calls it.
- `insertRow(at:)` and `insertColumn(at:)` commit one undo step and keep the caret where it was.

## Decisions
- **Scope**: the Mac's Live editor, and the table image's colours on both platforms. iOS menus, sideways scroll and typing are a later plan.
- **Theme**: the grid and the image draw `td-md-table`: a 1px `border` frame at `radius-lg` (10pt), the header row on `code` with its text in `strong` at semibold, and `border` hairlines between rows and between columns. The engine takes these as `MarkdownEditorConfiguration.TableStyle` (`border`, `headerFill`, `headerText`, `cornerRadius`), nil colours falling back to today's muted tints, as `FileEmbedStyle` does. The image's cache key includes them.
- **Delete table**: the last item of each grip menu's first section, after Delete row or Delete column: destructive, `tablecells` symbol, one undo step ("Delete Table"). While it is highlighted the ring moves from the row or column to the whole table: `RightClickMenuItem` gains an `onHighlight` callback, which `RightClickMenu` calls as its highlight changes.
- **Add strips**:
  - With the pointer over a table (grips' gutter and strips included), a 16pt strip fades in 4pt right of its right edge (the table's height) and 4pt below its bottom edge (the table's width): 6pt radius, `border` outline, a `muted` plus.
  - Over a strip it fills with `code`, the plus turns `accent`, and a 2pt `accent` line marks the new column's or row's place (`tableAccent`). Tooltips: "Add column", "Add row".
  - A click inserts a blank column after the last, or a row after the last, as one undo step ("Add Column", "Add Row"), with the caret in its first cell (the header cell for a column). Undo puts the caret back.
  - The grid always reserves the strips' space (20pt right and below), so hovering never moves text.
  - While a cell is being edited the strips hide until the pointer moves.
  - In a wide table the right strip sits after the last column, inside the sideways scroll.
  - Adding elsewhere stays the grip menus' Insert items.

## Milestones
The milestones run in order on `feat/tables-v3` here and `tables-v3` in the fork. Each ends with its check passing, then commits, is reviewed and fixed per the stage loop. Fork work follows its Workflow: the fork folder dragged into `TaDa.xcworkspace` while working, a `-live.16` tag at the end, then the pin bumped here.

### V1 — Theme (fork, app)
- Fork: `TableStyle` on the configuration; `TableGridView.draw` and `renderTable` draw from it (rounded frame clipping the header fill, `border` lines, header text colour and weight); the cache key adds its colours.
- App: `LiveEditor` sets `config.table` from `border`, `code` and `strong` on both platforms.
- Check: fork tests: a configured style draws its colours (pixel samples of the grid and image), nil keeps today's tints, the cache misses on a style change; macOS and iOS fork tests pass. `DesignRenderTests` renders, compared with the theme board in each theme set, light and dark. App builds for macOS and iOS.

### V2 — Delete table (fork, app)
- Fork: Delete table in both grip menus; `RightClickMenuItem.onHighlight`; the grid rings the whole table while it fires with true.
- App: `RightClickMenu` calls `onHighlight` on hover and arrow-key highlight, and with false on close.
- Check: fork tests: each menu lists Delete table last in its first section; its action removes the table and line break in one undo step, and undo restores it; `onHighlight(true)` sets the table ring and `false` clears it. Manual: the ring follows the highlight.

### V3 — Add strips (fork)
- `TableGridView`: strip rects, reserved size, hover tracking and fade, drawing, tooltips, clicks; `insertColumn` and `insertRow` at the end with the new cell as the commit's after-focus.
- `WideTableOverlay`: the content width includes the right strip.
- Check: fork tests: the grid's size includes the strips; a click on the right strip adds a column, focused in its header cell, and on the bottom strip a row, focused in its first cell; the file's lines stay padded; one undo removes it and restores the caret; strips hidden while editing until a mouse move; a wide table's scroll content reaches the strip. Manual: hover feel, tooltips, a wide table, each theme.

### V4 — Docs and beta
- Fork: `FORK.md` change 23 (table style, Delete table, strips, `onHighlight`) and its tests; tag `0.16.0-live.16`, bump the pin and `TaDa/Acknowledgements.txt` if its notice changed.
- `docs/architecture.md`: tables under Live. `docs/design/design-framework.md`: the table grid's In the app row and As built notes. `docs/design/components/Menu/README.md`: rightClickMenu's Delete table and `onHighlight`.
- Canvas: fold the Tables v3 boards into the macOS, Menus and Editors reference pages; delete the Tables v3 page.
- Build bump and beta. Move this plan to `docs/build plans/archive/` and list it in `completed plans.md`.
