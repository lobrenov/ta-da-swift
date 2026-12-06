---
name: ta-da
description: Read, review and change a Ta Da folder (markdown tasks, projects and areas with YAML frontmatter, as the Ta Da app and its Obsidian plugin keep them) through the tada command. Use when the user asks about or wants to change their tasks, projects, areas, subtasks, the Agenda, Today, what's due or overdue, to review a project or area, or to work through a task's steps, in a folder with a top-level "Ta Da/" folder.
---

# Ta Da

A Ta Da folder is a folder of markdown files, one per task, project, area or note, with a `Ta Da/` folder at its top level. `tada` reads it and changes it with the app's rules. When `tada` isn't found, tell the user to run the Command line tool command in Ta Da's Settings ▸ Integrations, or `scripts/install-cli.sh` from a clone of the Ta Da repo.

## Folders

`tada` reads, in order: `--vault <path or name>`, `TADA_VAULT`, the nearest parent of the working directory with a top-level `Ta Da/`, then the first folder in `~/.config/ta-da/vaults`. Pass `--vault` when the user names a folder. `tada vault` prints the folder and how it was found; `tada vaults` prints the list, marking missing folders.

`~/.config/ta-da/vaults` has one absolute path per line, the first being the default. A line can add a tab and a name; without one, the folder is named by its last path component. `#` starts a comment. Ta Da's own iCloud folder ends in `Documents`, so give it a name (`Ta Da`).

When `tada vault` exits 5 (`NO_VAULT`) and the list is missing:
1. Look for folders with a top-level `Ta Da/`:
   - `find ~ -maxdepth 4 -type d -name 'Ta Da' -not -path '*/.*' -not -path "$HOME/Library/*"`
   - `find ~/Library/Mobile\ Documents/{iCloud~com~lobrenov~TaDa,com~apple~CloudDocs,iCloud~md~obsidian} -maxdepth 4 -type d -name 'Ta Da'`
2. Ask the user which of their parents to keep, and which is the default.
3. Write them to `~/.config/ta-da/vaults`, the default first.

When `tada vaults` marks a folder missing, say so and offer to remove its line.

## Files

- **Kind** is `type: task`, `project` or `area` in the frontmatter. A `.md` file without one is a note.
- **Title** is the filename without `.md`. `tada` takes a file by title or by path (`Ta Da/tasks/Book the removalists.md`).
- **Status:** `Not Started`, `Doing`, `Ongoing`, `Done`, `Blocked` or `Cancelled`. Done and Cancelled are *completed*; the others are *open*. Areas have none.
- **Parents:** a task's `project` or `area`, a project's `area`. A task in a project is in that project's area.
- **Logged** files are under `Ta Da/logbook/`: completed history, left out of lists unless asked for (`tasks --logged`).
- **Subtasks** are the body's checkboxes, numbered from 1: `[ ]`, `[/]` (doing), `[>]`, `[<]` open; `[x]` done; `[-]` cancelled. Other markers are icons. A line can carry `>YYYY-MM-DD` (due) and `@[[Title]]` (its project or area).

`reference/file-format.md` is the full format.

## Reading

| Ask | Command |
|---|---|
| Today, overdue | `tada today` |
| A day or week of the Agenda | `tada agenda <date>`, `tada agenda --week <date>` |
| Upcoming | `tada upcoming [--days n]` |
| Tasks | `tada tasks [--project t] [--area t] [--tag t] [--status s] [--loose] [--logged]` |
| Projects, areas, tags | `tada projects [--area t] [--all]`, `tada areas`, `tada tags` |
| A file | `tada show <file>`: properties, revision, numbered subtasks, headings, links, backlinks, body |
| Subtasks | `tada subtask list <file>` |
| Problems | `tada doctor` |

Dates are phrases as the date menus read them (`fri`, `next week`, `2026-12-24`). `--today YYYY-MM-DD` reads the folder as of another day. Output is JSON when piped: `{ok, data, meta}`, or `{ok: false, error: {code, message, hint, currentRevision}}`. `--format text` gives one line per file.

For a project review, `tada show` the project and `tada tasks --project <title>`. Flag overdue and Blocked tasks, open tasks with no date, and open tasks whose subtasks are all done. Read notes and bodies with Read or `grep`.

Name files by title in replies, not by path.

## Changing

| Change | Command |
|---|---|
| New task | `tada add <title> [--project t\|--area t] [--due d] [--deadline d] [--tag t]… [--subtask text]…` |
| Status | `tada complete`, `cancel`, `reopen <file>…`; `tada status <file>… <status> [--tasks done\|cancelled\|keep]` |
| Dates | `tada schedule <file>… <date\|none>`, `tada deadline <file>… <date\|none>` |
| Agenda | `tada agenda-on <file>…`, `tada agenda-off <file>…` |
| Parent | `tada move <file>… <project or area\|none>` |
| Tags | `tada tag <file>… +t -t` (`-#h` removes a tag named `h`) |
| Subtasks | `tada subtask tick\|reopen\|cancel\|start <file> <number or text>…`, `tada subtask add <file> <text>… [--due d]` |

Every write takes `--revision` and `--dry-run`, and returns `{written: [{path, revision}], moved: {old: new}}`.

Rules:
- Change status, dates, Agenda, parent, tags and subtask markers only through `tada`, with `--revision` from the last `show` or write of that file. A write naming several files can't take `--revision`; `show` each first.
- Completing or cancelling a project with open tasks exits 4 with `NEEDS_ANSWER`: ask the user, then pass `--tasks done`, `cancelled` or `keep`.
- On `CONFLICT` (exit 4), the file changed: `show` it again and carry on from what it says now.
- Run `--dry-run` first, and ask, before a write that touches more than 10 files.
- Edit a body's other text by hand, splicing lines and keeping the rest byte for byte.
- Never create, rename, move or delete a Ta Da file by hand, and never edit its frontmatter by hand. Renaming, deleting, logging and repeat rules aren't supported: tell the user to do them in Ta Da or the Obsidian plugin.
- Write nothing outside a Ta Da folder except the folder list.
- When a command isn't here, `tada --experimental-dump-help` lists them all.

## Working through a task

1. `tada show <task>`.
2. `tada subtask add` the steps it doesn't have yet.
3. For each step: `tada subtask start` it, do the work, then `tada subtask tick` it. Pass the revision each write returns to the next.
4. Ask before `tada complete <task>`.
