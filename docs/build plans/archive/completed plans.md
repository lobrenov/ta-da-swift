# Completed plans

Finished build plans, kept for their decisions and milestones. A finished plan moves here and gets a line below.

| Plan | Covers | Archived |
| --- | --- | --- |
| `macOS MVP.md` | The Mac app's first release: the file format, index, browser, editors, themes and Settings. | 2026-10-04 |
| `iOS MVP.md` | The iPhone POC on the same code as the Mac app. | 2026-10-09 |
| `areas v1.md` | Areas above projects, on Mac and iPhone; contexts deprecated. | 2026-10-09 |
| `tags v1.md` | Tags from frontmatter and bodies: the tag sidebar, pages, menus and editor bubbles, on Mac and iPhone. | 2026-10-12 |
| `quick-entry v1.md` | The global hotkey and Quick Entry panel on the Mac, and Settings ▸ Hotkeys. | 2026-10-12 |
| `notes v1.md` | Notes: untyped markdown files browsed by folder in a third sidebar domain, folder operations and converting a note, on the Mac. | 2026-10-12 |
| `integrations v1.md` | Calendar events and reminders, read only, in Today and Upcoming, and Settings ▸ Integrations, on Mac and iPhone. | 2026-10-13 |
| `date phrases v1.md` | Typed dates in the Mac's date menu: `DatePhrase` in TaDaCore and the calendar's field. | 2026-10-13 |
| `tables v2.md` | The Mac's live table grid: cells edited in place with markdown, Tab and arrow keys, grab handles to move rows and columns, and rightClickMenu. | 2026-10-15 |
| `group and filter v1.md` | Group (Project, Status, Date, Open) on Today, Loose tasks and projects, and the tag filter on those, areas and Notes folders, on Mac and iPhone. | 2026-10-16 |
| `Daily Agenda.md` | Daily and week notes, and one Agenda in place of Today and Upcoming (a day or ISO week, with a week strip and month), Settings ▸ Daily notes, and the iPhone's Agenda, Tasks, Tags, Notes and Other tabs, on Mac and iPhone. | 2026-10-19 |
| `vault structure.md` | Ta Da's own `Ta Da/` folder for the files it creates (tasks, projects, areas, attachments, a visible Logbook), the old layout still read, and a one-time question to move it in, on Mac and iPhone. | 2026-10-19 |
| `ux consolidation v1.md` | One-line task rows (glyphs and one date), bolder group headers, and the area and project pages' quiet layout, on Mac and iPhone. | 2026-10-21 |
| `attachments v1.md` | Attachments: the images in `Ta Da/attachments/` listed by whether an open file embeds them, a detail pane or screen per image, and Clean Up to move the unused ones to Trash, on Mac and iPhone. | 2026-10-23 |
| `markdown fork v1.md` | The editor as the public fork `swift-markdown-engine-extended` tracking upstream, its Foundation-only `MarkdownEngineSyntax` target and `spec/`, and TaDaCore reading bodies with it in place of swift-markdown. Saga-Swift's move (M8) runs in that repo. | 2026-10-24 |
| `fork v0.15 iterations.md` | After merging upstream 0.15.0: Writing Tools leave tags, task boxes and callout markers as written, `isFocused` on the iOS editor, and `LiveEditor`'s focus through it, on Mac and iPhone. | 2026-10-24 |
| `Obsidian POC.md` | Ta Da as an Obsidian plugin (`ta-da-obsidian`) over the same vault: TaDaCore ported to TypeScript and kept in step by conformance fixtures, the Ta Da header on task, project and area files, the Agenda, Tasks and Tags views with daily and week notes, New task, commands and the apps' status rules, on desktop and iPhone. | 2026-10-25 |
| `Data structure v3.md` | Logged files in `Ta Da/logbook/`, and the old top-level layout no longer read or moved, in the apps and the Obsidian plugin. | 2026-10-25 |
| `Type Promotion.md` | Extract to task and Convert to project in the Obsidian plugin, and its items in Obsidian's file menu (Status…, Convert to project…), which a navigator row's right-click now opens. | 2026-10-26 |
| `recurrence v1.md` | Repeating tasks: `repeat` rules, logging moving a completed repeating task forward, their occurrences in the Agenda, and the Repeat section of the due date menu and the iPhone date sheet, on Mac and iPhone; the plugin ports the rules, next dates and occurrences. | 2026-10-26 |
| `Obsidian Recurrence.md` | Recurrence UI in the Obsidian plugin (0.4.0): rules typed in the due date modal, the repeat chip, "↻" on done rows, "Skip this time" and "moves to" in the status menu, the Agenda's Repeats group, and the Logbook leaving out tasks that move forward. | 2026-10-27 |
| `Obsidian Logging and File Actions.md` | Logging in the Obsidian plugin (0.5.0), as one more app on the folder: the daily run and Log now, with names picked at each move; picking rows, the files menu, Move…, Schedule…, Set deadline… and Tags… in the file menu, the Schedule and Set deadline commands, drag to move, and Delete project and Delete area. | 2026-10-31 |
| `textMenu and tocPanel v1.md` | textMenu, the Mac Live editor's right-click menu with Format, Paragraph and Insert submenus, Add Link and Extract to Task on a selection; and tocPanel, a file's headings, links and backlinks from a rail over the Mac editor and a drawer on iPhone. | 2026-11-08 |
| `tag editing v1.md` | Renaming and deleting a tag, with its children, across every file that carries it, in `tags:` and the body: from the Mac sidebar's tag tree (rename in place), the iPhone's Tags tab and the Obsidian plugin's Ta Da: Tags view; editor 0.16.0-live.5's tag positions and `TagEdit`. | 2026-11-23 |
| `checkbox grep v1.md` | Subtasks from notes: a checkbox line's `>YYYY-MM-DD` due date and `@[[Title]]` project or area, drawn as a pill and a chip and typed with the date and move menus; open subtasks in notes listed as cards in the Agenda, on their project or area and in Loose tasks (Settings ▸ Editor), on Mac and iPhone and in the Obsidian plugin; editor 0.16.0-live.9. | 2026-11-23 |
| `performance and file safety v1.md` | Before a broader release: folders removed only when empty, iCloud placeholders reserving their names, unsaved edits kept, partial subtask extraction undone, atomic new files; the folder read in parallel batches and shown sooner, refreshes scanning only what changed, stored index data, lazy list rows and quicker search, on Mac and iPhone; the Obsidian plugin's permanent-delete warnings, counted failures and change notifications. | 2026-11-24 |
| `auto-update v1.md` | The Mac app updates itself with Sparkle 2 from GitHub releases (on open, daily and Check for Updates…), with `make-release.sh` publishing a Developer ID signed, notarised and stapled app, DMG and feed; the iPhone signed by the paid team. | 2026-11-30 |
