---
name: ta-da
description: Read and review a Ta Da folder (markdown tasks, projects and areas with YAML frontmatter, as the Ta Da app and its Obsidian plugin keep them). Use when the user asks about their tasks, projects, areas, subtasks, the Agenda, Today, what's due or overdue, or to review a project or area, in a folder with a top-level "Ta Da/" folder.
---

# Ta Da

A Ta Da folder is a folder of markdown files, one per task, project, area or note. The folder's top level has a `Ta Da/` folder; it's the nearest parent of the working directory that has one.

**This version only reads.** Don't change any file. When the user asks for a change, tell them to make it in Ta Da or the Obsidian plugin.

## Files

- **Kind** is `type: task`, `project` or `area` in the frontmatter (any case). A `.md` file without one is a note. Hidden folders, `.obsidian` and `.trash` are skipped.
- **Title** is the filename without `.md`.
- **Keys:**
  - `status`: `Not Started`, `Doing`, `Ongoing`, `Done`, `Blocked` or `Cancelled`, in any case. Missing means Not Started. Done and Cancelled are *completed*; any other status is *open*.
  - `project: "[[Title]]"`: the task's project.
  - `area: "[[Title]]"`: a project's area, or a task's area when it has no project.
  - `dueDate`, `deadline`, `completedDate`: `YYYY-MM-DD`.
  - `agenda: true`: puts a task on the Agenda.
  - `repeat`: a rule such as `every week on Fri`.
  - `tags`
- **Parents:** a task in a project is in that project's area, which isn't written in the task. A link resolves by title, ignoring case. A link that doesn't resolve places the file nowhere.
- **Logged** files are under `Ta Da/logbook/`. They're completed history: leave them out of every list unless the user asks about past work.
- **Subtasks** are the body's checkboxes, outside code:
  - `[ ]`, `[/]` (doing), `[>]` and `[<]` are open.
  - `[x]` and `[X]` are done.
  - `[-]` is cancelled and left out of the total.
  - Other markers are icons, not subtasks.
  - A subtask's line can carry `>YYYY-MM-DD` (its due date) and `@[[Title]]` (its project or area).

`reference/file-format.md` is the full format. Read it for anything this page doesn't cover.

## Reading

`scripts/items.sh` (in this skill's folder) prints one tab-separated line per task, project and area, logged ones included:

```
path  kind  status  dueDate  deadline  agenda  project  area  completedDate  subtasks
```

Run it once, then filter its output. Compare `status` ignoring case. Today is the local date unless the user names one.

- **Today** (the Agenda's Today): tasks not logged that are either:
  - open, with `agenda` `true` or a `dueDate` or `deadline` on or before today; or
  - completed today.

  Sort by the earliest of those dates, counting an Agenda task as today.
- **Overdue:** open, with a `dueDate` or `deadline` before today.
- **A day or week of the Agenda:** tasks not logged, open or Done, with a `dueDate` or `deadline` in it.
- **Upcoming:** open tasks dated after today, by date.
- **Loose tasks:** open tasks whose `project` and `area` don't resolve to a live project or area.
- **A project:** the tasks whose `project` is its title, not logged.
  - Progress is Done over all of its tasks, logged ones included, leaving out Cancelled ones.
  - For a review, list each open task with status, dates and subtasks.
  - Flag overdue and Blocked tasks, open tasks with no date, and open tasks whose subtasks are all done.
- **An area:** its projects (`area` is its title), and its tasks: those filed in its projects plus those whose `area` is its title.
- **Subtasks of a file:** `grep -nE '^[[:space:]>]*([-*+]|[0-9]+[.)]) \[.\]' "<path>"`. The line number from grep is 1-based.
- **Tags:** `grep -rn` the `tags:` lines and the body's `#tags`. A tag matches ignoring case, and `home/garden` is a child of `home`.
- **Bodies and notes:** read the file.

Name files by title in replies, not by path.
