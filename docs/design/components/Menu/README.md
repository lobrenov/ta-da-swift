# Menu

A themed list of actions in a floating panel. Two densities share one look: the full menu for the slash, link, checkbox and callout menus in the editor and the property chips' status, move, area, tag and date menus, and the compact file menu for a right-clicked area, project, task or note, the compact rightClickMenu and the compact textMenu.

## Anatomy

- `td-menu` — `size-menu` (288px) wide, padding 6px, `radius-lg`, 1px `surface` border, on `side` in dark schemes and `bg` in light ones. A soft drop shadow: the one shadow in the app, since the menu floats above the window.
- `td-menu-item` — `size-menu-item` (34px), padding 0 10px, `radius-md`, `task` text in `fg`, a 16px glyph in `muted` on the left and its syntax or shortcut on the right in `muted`.
- `td-menu-label` — an uppercase group label (`label` style, `muted`): Blocks, Subtasks, Icons, Type, Fold.
- `td-menu-search` — the move, area and tag menus' field above the list (the date menu's above its month): 30px, `surface`, `radius-md`, a `muted` glyph (`magnifyingglass`, `calendar`), 13px `strong` text and an optional `muted` note on the right. It has the keyboard.
- `td-menu-foot` — the key hints under a hairline: each key on a `td-key` cap (10.5px 500 `fg` on `surface`, 4px corners) and what it does: ↑↓ Navigate, ↵ Insert or Set, esc Close.
- `td-menu-sep` — a 1px `border` line with 3px above and below, before destructive items.
- Submenu — a row with children shows a `chevron.right` in `muted` on the right and opens a compact menu beside itself, level with the row.

`td-menu.is-compact` is the file menu: `size-menu-compact` (196px), padding 4px, items `size-menu-item-compact` (26px) with padding 0 8px, `radius-sm`, `body` text and 14px glyphs. No group labels and no footer; shortcuts sit on the right.

## States

- `is-active` — the highlighted item: `surface` fill, `strong` label, glyph in `accent`. The arrow keys and the pointer move it.
- `is-danger` — Delete and Delete Forever: label and glyph in `deadline`; highlighted, a `deadline` tint (14% on light schemes, 22% on dark).
- Disabled — a row drawn at 45% opacity, which the highlight, typed letters, hover and click skip.
- A submenu opens on hover over its row, or → (↵) on the highlighted row, which then highlights its first row; ←, esc or moving onto another row closes it. Its row stays highlighted while it's open.
- The slash, link, checkbox and callout menus open with an item highlighted (the first, the current marker or the current type). The file menu opens with none, as macOS context menus do.

## File menu

- Opens at the pointer on a right-click or control-click; the right-clicked row gets a 2px `accent` inset ring (`td-row.is-target`, `td-nav-item.is-target`) while it's open.
- A task's or project's menu starts with its status boxes in a row spread across its width: Not Started, Doing, Ongoing (projects only), Blocked, Done and Cancelled, each 16px in a 28px square (`radius-sm`), then a separator. The current status has an `accent` tint (14% light, 22% dark), the hovered box `surface`; each says its status in a tooltip; on a repeating task Cancelled's says "Skip this time", and Done's and Skip's where it moves ("moves to Mon 9 Nov", or "ends the repeat"). A click sets it and closes the menu. On picked rows the boxes set every picked file; Ongoing shows only when they're all projects, and the tint only when they share a status.
- Items for a task or project: Move (⌘P; the area menu for a project), Schedule (⌘S), Deadline (⌘D), Tags (⌘T, one file only), then after a separator Convert ▸ Project or Note (one task), Copy ▸ markdown link (⇧⌘C), path from vault folder or path from system root, Reveal in Finder (no shortcut) and Delete (⌘⌫). A project's starts with New Task in it. For an area: New Task in and New Project in it, Area File, Tags, Copy, Reveal in Finder and Delete. For a note: Convert ▸ Task, Project and Area (the folder each goes to on the right), Tags, Move to Folder, Copy, Reveal in Finder and Delete. For Loose: New Note and Reveal in Finder. For the notes list's background: New Note (in Loose) and New Folder. For the Tasks list's background: New Area, New Project and New Task; for its Loose row: New Task. In the Agenda, a project's or area's heading: New Task in it; the empty list: New Task. A background's menu draws no ring. In Trash: Restore (⌘⌫), Copy, Reveal in Finder and, after a separator, Delete Forever (⌥⌘⌫).
- A right-click on a picked row acts on every picked row; no item names the count. Reveal in Finder selects every picked file in one Finder window; Copy copies every picked file's link or path, one per line. A right-click on any other row acts on that row only.
- Move opens the project menu, Schedule and Deadline the date menu, and Tags tagMenu, at the pointer in the file menu's place; the row stays ringed until it closes. For several files the date menu fills a date only when they all share it.

## Date menu

- A task's due date menu reads a phrase starting with `every` as a repeat rule as it's typed; ↵ sets it. The month shows the rule's coming occurrences on a faint `due` fill (30%, 26% on dark schemes).
- Its Repeat section sits under the month after a hairline: a REPEAT label (Stop on the right once a rule is set), the rule spelled out (`muted` while only typed), the helper text, then When done (a switch) and Ends ("Never" or the date).
- Ends swaps the menu to the end date: a "‹ Repeat ends" label, the field, Never, In 4 weeks and End of year, the month, and a line giving the rule with its end.

## Link menu

- Opens under the `[[` (files to link) or `![[` (images to embed) as it's typed, or after the slash menu's Wikilink or Image; the text typed after it is the query. The footer's ↵ says Link or Embed.
- `[[` rows: a task's status box with its project or area (or Loose task) on the right, a project's ring with Project, an area's cube with Area. An empty query lists up to 8 recently opened files under Recent, leaving out the open file, or every file when none has been opened; a query ranks recent files first, then the rest by title.
- `![[` rows: each image's thumbnail and filename, newest first, under Attachments while the query is empty.
- Up to 50 rows. With no matches it says "No matching files" and ↵ goes to the editor. A click elsewhere or a scroll closes it and keeps the typed text.
- On iPhone the choices are a list above the keyboard bar; a tap picks one.

## Embed menu

- Opens at the pointer on a right-click on a drawn image, which is selected and gets a 2px `accent` ring while the menu is open. A click selects an image the same way.
- Items: Copy (⌘C), Cut (⌘X), then Rename, Reveal in Finder and Delete (⌘⌫). The shortcuts work on a selected image without the menu; ⌫ removes only the `![[ ]]`.
- On iPhone a press and hold opens Copy, Cut, Edit Markdown, Rename and Show in Files, then Delete in `deadline`.

## Delete dialogs

- **Delete image** (the embed menu's Delete): a 500px sheet with a 64px thumbnail, “Delete “name”?”, what happens to the embeds, and the path and size in mono `muted`. Under an EMBEDDED IN label, each file that embeds it: its icon, title, project or area, a This file badge for the open file and the embed count when it's more than one. Then Cancel and Delete (`danger`). On iPhone, a sheet ending in Move to Trash.
- **Delete with attachments** (deleting files that embed images): a 540px sheet listing each file's images, under a header per file when there are several. Each row is a tick (a 16px rounded square; a 24px circle on iPhone), a thumbnail (34px; 44px on iPhone), the name and a note of the other files that embed it. An image another file still embeds starts unticked. A summary counts the files and ticked images; Cancel and Delete (`danger`), or Move to Trash in `deadline` on iPhone. Files without images ask with an alert, or not at all.

## rightClickMenu

- A compact menu in sections with a divider between, opened under what was right-clicked: on a table's row or column grip, which gets the 2px `accent` ring while it's open. Items have a title, an optional glyph, an optional shortcut hint on the right and a tick for the current choice. Later uses add items, not menus.
- Row grip (the header's too): Insert above, Insert below, Delete row, Delete table. Deleting the header makes the next row the header.
- Column grip: Insert left, Insert right, Delete column, Delete table, then Align left, Align centre, Align right (the current one ticked).
- Delete table is `deadline` with the table glyph; while it's highlighted the ring moves to the whole table.
- Deleting a table's last row or only column deletes the table.
- On iPhone the same items are Table options, in the keyboard's place from the keyboard bar's table key, for the caret's cell: Row n and Column · its header (insert and delete each), Align (the current one in `accent` on its tint), then Delete table. It stays open after an item; Delete table gives the text the keyboard and closes it.

## textMenu

- A compact menu at the pointer on a right-click on text in the Mac's Live editor that no other menu takes, in sections with a divider between, opened with nothing highlighted. Source mode keeps the system menu.
- On a link, Open Link and Copy Link (the link as written) lead. Then Cut (⌘X), Copy (⌘C), Paste (⌘V), Paste as Plain Text (⌥⇧⌘V) and Select All (⌘A); Cut and Copy are disabled with no selection. On a selection of one line, Add Link (not on a link) and Extract to Task (⌥⌘E). Then Format ▸, Paragraph ▸ and Insert ▸.
- Format ▸: Bold, Italic, Strikethrough, Highlight and Inline code, with their keys. Paragraph ▸: Heading 1–3 and Body, then Bulleted list, Numbered list, Task and Quote. Insert ▸: Wikilink, Link and Image, then Table, Callout, Code block and Divider. Rows use the slash menu's names and icons. Format and Paragraph tick what the selection (or the word at the caret) or line already is, in `accent`; a ticked format removes it. Insert ▸ Link on a selection writes `[selection]()` with the caret between the parentheses.
- Add Link opens the full link menu under the selection, its field holding the selected text, selected. A pick writes `[[Title|selection]]`, or `[[Title]]` when they match but for case; the last row, Link “selection” (New on the right), writes `[[selection]]`. esc leaves the text.
- Extract to Task makes a task named by the selection and replaces it with its `[[link]]`; a selected subtask line extracts the subtask, as the checkbox menu's row does.

## Callout menu

- Opens under a callout's icon on a right-click or control-click on its title line; the callout gets the same 2px `accent` inset ring (`td-callout.is-target`).
- Groups: Type (the thirteen callout types, icons in their colours, `[!type]` on the right) and Fold (Always open, Foldable, open, Foldable, folded). Ticks mark the current type and fold. Rules are in `components/Callout/README.md`.
