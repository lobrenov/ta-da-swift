# Ta Da — tada-cli v1

## Context
Claude Code works on a Ta Da folder through two pieces:
- **The ta-da skill:** tells Claude what the folder holds and how to read it, and sends every change it can through `tada`.
- **`tada`:** a command-line tool over TaDaCore that queries the index and makes changes with the app's rules, including ticking subtasks as a multi-step task moves along.

Both are Mac only. The skill comes first and works with reads alone.

Starting point, as checked on 2026-12-06:
- TaDaCore has the loading, index and queries: `Vault.load`, `VaultIndex(_:)`, `today(_:)`, `agendaDay`, `agendaWeek`, `upcoming(after:)`, `isOverdue`, `tasks(in:)`, `openTasks(in:)`, `paths(carryingOrUnder:)`, `backlinks(to:)`, `links(from:)`, `warnings(for:)`.
- It has the splices:
  - `Completion.setStatus`, `Parent.set`
  - `FrontmatterEditor.set`/`clear`/`remove`, `addTag`/`removeTag`
  - `NewFile.task`, `DatePhrase.parse`
  - `ChecklistEditor.click`/`setMarker`
  - `SubtaskLine` (the `>` and `@` attributes)
- `Item.checkboxes` lists a body's boxes. Each has a marker, a 0-based `lineIndex` in the whole file, `title`, `due`, `parent` and `isNested`. `Checkbox.State` reads the marker as the spec does: ` ` `/` `>` `<` open, `x` done, `-` cancelled, others icons.
- It has the file moves: `Vault.unlog`, `renameProject`/`renameArea`, `moveToTrash`, `log`.
- `Vault` reads and writes through `CoordinatedFileIO`, and the app's `VaultWatcher` picks up changes made outside it.
- The order of steps in a status change was in `AppModel`, not TaDaCore (Part 2 moved its rules into `StatusRules`):
  - `setStatus`: a project with open tasks asks first.
  - `reopenParent`: a reopened logged file is unlogged, and its project is unlogged or set to Doing.
  - `answerCompletion`: the project's open tasks are set Done or Cancelled.
  - The Obsidian plugin has these rules as plans in `src/core/writing/statusRules.ts` (`planStatus`, `planToggle`, `planAnswer`), applied by `src/ui/statusActions.ts`.
- Ticking a subtask is one splice in `AppModel.tick` and `setMarker`, with no other rules.

## Decisions
- **Package:** `Packages/TaDaCLI/`, its own package with TaDaCore as a path dependency.
  - It has an executable product `tada` and a test target `TaDaCLITests`.
  - TaDaCore and the app don't link it, so they keep their dependencies and `Package.resolved`.
  - It depends on `swift-argument-parser`, pinned `exact:`, for subcommands, `--help`, `--experimental-dump-help` (every command as JSON) and `--generate-completion-script`.
  - `Packages/TaDaCLI/NOTICE.txt` holds argument-parser's licence. `TaDa/Acknowledgements.txt` stays the app's.
- **Status rules in TaDaCore:** `StatusRules` (`Writing/StatusRules.swift`) ports the plugin's `src/core/writing/statusRules.ts`, with its names.
  - `plan`, `toggle` and `answer` return `StatusPlan`: a `CompletionQuestion`, or the `StatusChange`s to make in order and an `UnlogRequest`.
  - `AppModel.setStatus`, `toggleCompletion` and `answerCompletion` apply its plans, keeping the undo, toasts and confirmation sheet. `reopenParent` and `setStatus`'s `confirmed` go.
  - An area's status isn't set, as the format says (the app set one before).
  - `status.json` in the conformance fixtures holds its plans and answers over DesignVault, HomeVault and LoggingVault; the plugin's `tests/statusConformance.test.ts` checks against it.
  - `tada` applies plans with `Vault` (Part 4).
- **Folder list:** `~/.config/ta-da/vaults` lists the user's Ta Da folders on this Mac.
  - One absolute path per line, optionally followed by a tab and a name; without one, the name is the last path component. `#` starts a comment.
  - The first folder is the default.
  - The skill writes the list on first use (see The skill), and `tada` reads it.
  - The app's bookmarks are in its sandbox container, so neither ever reads them.
- **Folder:** found in this order:
  1. `--vault <path or name>`, a name being one from the list
  2. `TADA_VAULT`
  3. The nearest parent of the working directory that has a top-level `Ta Da/` folder
  4. The first folder in the list
  5. Otherwise an error

  `tada vault` prints the folder and which of these found it. `tada vaults` prints the list, marking folders that no longer exist.
- **Today:** `--today YYYY-MM-DD`, else the local date. Every query and write takes it.
- **Files:** named by vault path (`Ta Da/tasks/Book the removalists.md`) or by title. A title that matches more than one file is an `AMBIGUOUS` error that lists the paths.
- **Subtasks:** a file's subtasks are its checkboxes that aren't icons, numbered from 1 in file order.
  - A command names a subtask by number or by text. The text must match within one title, ignoring case; more than one match is `AMBIGUOUS`.
  - Writes splice only the marker through `ChecklistEditor.setMarker`:
    - `tick` sets `x`
    - `reopen` sets a space
    - `cancel` sets `-`
    - `start` sets `/` (open, in progress)
  - A box already at the marker isn't written, and its command succeeds.
  - `subtask add` writes `- [ ] <text>` after the file's last checkbox and the lines indented under it, with that box's indent, or else as the body's last line. With `--due`, it appends `>YYYY-MM-DD` through `SubtaskLine.setDue`. It keeps the file's line endings.
  - Subtask lines in notes (the From notes cards) are named by the note's path, the same way.
- **Revisions:** every read of a file returns its revision, `sha256:` of its text's UTF-8.
  - Every write takes `--revision`. When the file's revision is different, the write is a `CONFLICT` error that returns the current revision, and nothing in that command is written.
  - Without `--revision`, a write still checks the text it read, through `Vault.write(_:to:ifUnchangedFrom:)`.
  - A subtask number is only safe with `--revision`, because lines can move. The skill always passes it.
- **Dry run:** every write takes `--dry-run`. It prints the files it would write and move, with a unified diff for each, and writes nothing.
- **Output:**
  - `--format text|json`. Text is the default in a terminal; JSON when output is piped, or with `--json`.
  - Text has one line per file (title, status, dates, parent) or per subtask (number, marker, title, due).
  - JSON is one envelope: `{ ok: true, data, meta: { today, vault, truncated } }`, or `{ ok: false, error: { code, message, hint, currentRevision? } }`.
  - A file in `data` has these fields: `path`, `title`, `kind`, `status` (null for areas and notes), `dueDate`, `deadline`, `agenda`, `repeat`, `project`, `area`, `tags`, `overdue`, `completedDate`, `logged`, `subtasks: { done, total }`.
  - `revision` is only in `show` and `subtask list`, which read the file's bytes; lists don't read files again.
  - A subtask is `{ number, marker, state, title, due, parent, nested, quoted, line }`, `line` 1-based in the file.
  - A write's `data` is `{ written: [{ path, revision }], moved: { old: new } }`. With `--dry-run` it's `{ dryRun: true, written: [{ path, diff }], moved }`, `moved` naming where each file would go.
  - `--limit n` caps a list and sets `truncated`.
- **Exit codes:**

  | Exit | Error code |
  |---|---|
  | 0 | Success |
  | 1 | `RUNTIME` |
  | 2 | `INVALID_ARGUMENT`, `AMBIGUOUS` |
  | 3 | `NOT_FOUND` |
  | 4 | `CONFLICT` (stale revision, or a file changed during the write), `NEEDS_ANSWER` (a project with open tasks and no `--tasks`) |
  | 5 | `NO_VAULT` |
- **Commands in v1:**
  - Reads:
    - `vault`
    - `today` (the Agenda's Today)
    - `agenda [<date>|--week <date>]`
    - `upcoming [--days n]`
    - `tasks [--project t] [--area t] [--tag t] [--status s] [--loose] [--logged]`: open tasks unless `--status` names one
    - `projects [--area t] [--all]`
    - `areas`
    - `tags`
    - `show <file> [--max-bytes n] [--no-body]`: properties, revision, numbered subtasks (`subtaskList`), headings with their 1-based file line, outgoing links (resolved path or null), backlinks, warnings, and the body up to 20,000 bytes (`bodyTruncated` when cut)
    - `subtask list <file>`
    - `doctor`: `warnings(for:)` for every file, which includes unresolved `project:` and `area:` links, in the app's words
  - Writes, each with `--revision` and `--dry-run`:
    - `add <title> [--project t|--area t] [--due phrase] [--deadline phrase] [--tag t]… [--subtask text]…`. The file is made as Quick Entry makes a task, and each `--subtask` becomes a `- [ ]` line in its body.
    - `status <file>… <status> [--tasks done|cancelled|keep]`. `complete`, `cancel` and `reopen` are shorthands for it.
    - `schedule <file>… <phrase|none>`
    - `deadline <file>… <phrase|none>`
    - `agenda-on <file>…` and `agenda-off <file>…`
    - `move <file>… <project or area|none>`
    - `tag <file>… +t -t` (`-#h` removes a one-letter tag `h`, since `-h` is help)
    - `subtask tick|reopen|cancel|start <file> <subtask>…`
    - `subtask add <file> <text>… [--due phrase]`
- **Status rules:** the app's, through `StatusRules`.
  - Completing or cancelling a project with open tasks is `NEEDS_ANSWER` unless `--tasks` says what happens to them: `done` or `cancelled` sets them too, `keep` sets only the project.
  - A file already at the status isn't written.
  - Completing a task with open subtasks completes it, as in the app.
  - Completing a repeating task sets Done. The next logging moves it forward, as in the app.
- **Dates:** phrases are read by `DatePhrase.parse`, the same as the date menus (`fri`, `next week`, `2026-12-24`). The order of day and month, and the first weekday, come from the system locale.
- **Install:** `scripts/install-cli.sh`, run once per Mac from a clone of the repo, links the skill as `~/.claude/skills/ta-da` when `~/.claude` exists (Part 1). From Part 5 it also builds `tada`'s release product and links it as `~/.local/bin/tada`. Running it again changes nothing, and it leaves alone a different file already at either place.
- **Shipping with the app (Part 6):** the Mac app carries `tada` and the skill, so they update with it through Sparkle.
  - `Packages/TaDaCLI` splits into a library, `TaDaCLI` (every command, with `Tada.execute()` public), and the executable `tada` (a `main.swift` calling it). The tests import the library.
  - The Xcode project gets a macOS Command Line Tool target, `tada-cli` (product `tada`, module `tada_cli`, so its build folder and module don't collide with `TaDa`'s on a case-insensitive disk), compiling the package's `main.swift` and linking the `TaDaCLI` product. The `TaDa` target depends on it and copies it to `Contents/Helpers/tada` (Code Sign On Copy), Mac only.
  - It's signed with Developer ID and the hardened runtime, without the App Sandbox, so it can read any Ta Da folder from Terminal. The archive, export and notarisation sign and check it with the app.
  - A copy phase on `TaDa` puts `skills/ta-da/` in `Contents/Resources/skills/ta-da/`, with `reference/file-format.md` a copy of `docs/file-format.md`.
  - `tada --version` prints the app's version and build (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, embedded in the tool's Info.plist section); a SwiftPM build prints `dev`.
  - Settings ▸ Integrations has a Command line section (Mac only) with the command that links `tada`, and the skill when `~/.claude` exists, naming the app where it is now, and a Copy button: `mkdir -p ~/.local/bin && ln -sfn "<app>/Contents/Helpers/tada" ~/.local/bin/tada && if [ -d ~/.claude ]; then mkdir -p ~/.claude/skills && ln -sfn "<app>/Contents/Resources/skills/ta-da" ~/.claude/skills/ta-da; fi`. The sandboxed app doesn't write or read either place.
  - Sparkle replaces the app in place, so the links follow each update. Moving the app breaks them; running the command again fixes them.
  - argument-parser gets its section in `TaDa/Acknowledgements.txt`.
  - When the App Store build is added, the `tada` dependency, both copy phases and the Command line section move to the Sparkle build only.
  - `scripts/install-cli.sh` stays for development, linking the repo's build.
- **The skill:** its source is `skills/ta-da/` in this repo, and `scripts/install-cli.sh` links it as `~/.claude/skills/ta-da`, so it works in any folder.
  - Folders: it reads the folder the user names, else as `tada` finds one.
    - When there's no list and the working directory isn't in a Ta Da folder, it searches for folders with a top-level `Ta Da/`: the home folder to depth 4 (not `~/Library`), and Ta Da's, iCloud Drive's and Obsidian's iCloud folders.
    - It asks which to keep and which is the default, and writes the list.
    - A listed folder that's gone is reported, and Claude offers to remove its line.
  - `SKILL.md` has the description that triggers it (tasks, projects, areas, subtasks, the Agenda, a Ta Da folder), what each kind of file is, `tada`'s commands with examples, the multi-step workflow and the rules below.
  - `reference/file-format.md` is a relative link to `docs/file-format.md`, so the format has one copy.
  - The multi-step workflow, for working through a task:
    1. `show` the task.
    2. `subtask add` the steps it doesn't have yet.
    3. For each step, `subtask start` it, do the work, then `subtask tick` it, passing the revision each write returns to the next.
    4. Ask before `complete`.
    5. On `CONFLICT`, `show` the file again and carry on from what it says.
  - Rules in `SKILL.md`:
    - Read with `tada`, and with `grep` or Read for notes. Write nothing outside a Ta Da folder except the folder list.
    - Change status, dates, Agenda, parent, tags and subtask markers only through `tada`, always with `--revision`.
    - Edit a body's other text by hand following the Writing rules.
    - Never create, rename, move or delete a Ta Da file by hand.
    - Run `--dry-run` first, and ask, before a write that touches more than 10 files.
    - Run `tada --experimental-dump-help` when a command isn't in `SKILL.md`.
- **Not in v1:** rename and move with link updates (they would need `--dry-run` from the start), delete and restore, logging (the app and the plugin do the daily run), repeat rules, Extract to task, subtask `@` parents, notes and daily notes beyond their subtask lines, iPhone, an MCP server (`tada mcp` on the same binary is the later shape), `tada` and the skill in an App Store build, and removing their links when the app is deleted.

## Part 1 — The skill, reads only
1. Write `skills/ta-da/SKILL.md` and the `reference/file-format.md` link.
   - In this part, its read recipes use `grep` over frontmatter (open tasks, due today or earlier, by project or tag) and over `- [ ]` lines, and it says writes aren't supported yet.

   Check: from a Claude Code session in `SampleVault/` with the skill linked:
   - "what's on my agenda today" lists what the app's Today lists for the same day.
   - "review the Pixel platformer project" lists its tasks with statuses and subtask counts, as the app does.
   - The skill makes no write.
2. Add `scripts/install-cli.sh`, linking the skill. Check:
   - With an empty home folder, it links `~/.claude/skills/ta-da`; run again, it changes nothing.
   - With a folder already at that place, it exits 1 and leaves it.
   - `/ta-da` is in a new session's skills list.
3. Add the folder list to `SKILL.md` and `scripts/items.sh` (`items.sh [name or path]`). Check:
   - `items.sh` picks the folder in the order above: argument (a path, a listed name, or a listed folder's last component), `TADA_VAULT`, the parent folder, then the list's first. With none, it exits 5.
   - The skill's search finds each Ta Da folder on this Mac.
   - In a session started outside any Ta Da folder with no list, the skill searches, asks, and writes the list. A later session reads it without asking.

## Part 2 — StatusRules in TaDaCore
1. Run the app and core tests. Check: they pass. Recorded: 539 and 622 tests, with UI tests skipped.
2. Add `StatusRules` to `Packages/TaDaCore/Sources/TaDaCore/Writing/`, with `StatusRulesTests.swift` porting the plugin's `statusRules.test.ts`. Check: the tests pass for each case:
   - completing a task sets only that task
   - reopening a task in a Done or Cancelled project sets the project to Doing
   - reopening a logged task puts it back, with its logged project as Doing
   - an open live task with a logged project puts the project back as Doing
   - completing a project with open tasks returns the question
   - answering it sets the project, unless it's already at that status, and each task it has open then
   - an area or a note changes nothing
3. Make `AppModel.setStatus`, `toggleCompletion` and `answerCompletion` apply its plans, and remove `reopenParent`. Check:
   - The app and core tests pass: 539 and 636 tests (the 14 new ones added).
   - In the app, complete, reopen and Undo each give the same files as before (`git diff SampleVault`).
4. Export `status.json` (`writeConformanceStatus`), and check the plugin against it in `tests/statusConformance.test.ts`. Check:
   - The export has 602 plans and 18 answers.
   - `npm test` and `npm run build` pass in `~/Projects/ta-da-obsidian`.

## Part 3 — tada, reads
1. Add `Packages/TaDaCLI` with `tada`, the folder lookup, `--today`, `--format`, `--json`, `--limit`, file resolution, the JSON envelope and the exit codes. Subtask resolution by number or text comes with the subtask writes in Part 4. Check:
   - `swift build --package-path Packages/TaDaCLI` passes.
   - `tada --help` lists the commands.
   - `tada vault`, run in `SampleVault/Ta Da/tasks/`, finds `SampleVault` from the working directory. Run in `/tmp`, it finds the list's first folder, and `--vault <name>` finds a listed folder by name.
   - A missing file exits 3 with `NOT_FOUND`, and a title that matches two files exits 2 with `AMBIGUOUS`.
2. Add the read commands, `subtask list` and `doctor`. `TaDaCLITests` runs them against DesignVault with a fixed `--today` and compares the text and JSON with golden files in `Tests/TaDaCLITests/Golden/`. Check:
   - The tests pass.
   - `today`, `agenda` and `projects` give the same counts as the design-count tests for that date.
   - `subtask list` numbers match the app's subtask counts, with icon boxes left out.
   - `tada today` in `SampleVault/` matches the app's Today.

   Recorded: 14 tests in 3 suites (16 goldens on DesignVault and 2 on TagVault, each JSON and text, in `Tests/TaDaCLITests/Golden/`; `TADA_UPDATE_GOLDEN=1` rewrites them). `tada today --today 2026-12-06` in `SampleVault/` gives the same 21 tasks as `VaultIndex.today`.
3. Time `tada today` on the 1,000-file test folder. Check: the time is recorded here. If it's over a second, a stored index is the next step, not part of v1.

   Recorded: 0.11 s for the release build on the generated folder (1,200 files), five runs alike.

## Part 4 — tada, writes
1. Add `--revision`, `--dry-run` and the write envelope, then `add`, `schedule`, `deadline`, `agenda-on`, `agenda-off`, `move` and `tag`. Tests run each on a temporary copy of DesignVault and compare the bytes with the app's splice for the same change. Check:
   - The tests pass.
   - Line endings and other bytes are kept (a CRLF fixture).
   - A stale `--revision` exits 4 with `CONFLICT` and the current revision, with nothing written.
   - A file changed between read and write exits 4, with nothing written.
   - `--dry-run` prints the same diff the write makes, and writes nothing.

   Recorded: `Writes.swift` (`WriteOptions`, `Edits`, `unifiedDiff`) and `WriteCommands.swift`; `PropertyWriteTests` in `Tests/TaDaCLITests/WriteCommandTests.swift`.
2. Add `status`, `complete`, `cancel` and `reopen` through `StatusRules`. Check: the Part 2 cases pass through the command, and a project with open tasks and no `--tasks` exits 4 with `NEEDS_ANSWER` and writes nothing.

   Recorded: `StatusWriteTests` sets every task and project in DesignVault and Conformance/LoggingVault to Done, Cancelled, Not Started and Doing, and compares each file with `StatusRules`' plan through `Completion.setStatus`.
3. Add `subtask tick`, `reopen`, `cancel`, `start` and `subtask add`, and `add --subtask`. Check, on a temporary copy of DesignVault:
   - Each marker write changes one byte, the same as `ChecklistEditor.setMarker` for that box.
   - A box already at the marker writes nothing and exits 0.
   - An icon box isn't numbered and can't be named.
   - A text that matches two subtasks exits 2.
   - A nested box keeps its indent, and a box in a quote keeps its `>`.
   - `subtask add` goes after the last box at its indent, or at the body's end when there's none, and with `--due` writes the same token `SubtaskLine.setDue` does. CRLF is kept.
   - A number given with a stale `--revision` exits 4, not a tick on the wrong line.
   - A subtask line in a note ticks the same way.

   Recorded: `SubtaskWriteTests`. The package's tests are 32 in 6 suites, 9.8 s.
4. With the app open on `SampleVault`, run each write. Check:
   - The app shows each change without a relaunch, including the subtask counts.
   - `git diff SampleVault` shows only the spliced lines.
   - An open file the app hasn't saved yet gives its conflict choice, not a lost edit.

## Part 5 — Skill and docs
1. Rewrite the skill's recipes to use `tada` (`tada vaults` in place of reading the list), remove `scripts/items.sh`, and add the multi-step workflow and its write rules. Check, in a `SampleVault/` session:
   - "complete Book a dentist check-up and move Hourly forecast chart to Pixel platformer" runs `tada`, and the diff matches doing the same in the app.
   - "work through Build a playable prototype" adds missing steps, starts and ticks one subtask at a time with `--revision`, and asks before completing the task. Each write shows in the app as it happens.
   - Editing the task in the app between two steps gives a `CONFLICT`, after which Claude reads it again and carries on.
   - "rename the Pixel platformer project" is declined as not supported.

   Recorded: `SKILL.md` rewritten (Reading and Changing tables, rules, Working through a task); `scripts/items.sh` removed. `tada <command> --help` and `tada help <command>` print that command's help (they printed the top-level help).
2. Make `scripts/install-cli.sh` also build and link `tada`. Check: with an empty home folder, it installs both, `which tada` finds it, and running it again changes nothing.

   Recorded: checked with an empty `HOME`; a file already at `~/.local/bin/tada` exits 1 and stays. `tada` reads `~/.config/ta-da/vaults` from the user's home folder, not `HOME`.
3. Update the docs:
   - `docs/architecture.md`: a tada-cli section with the package, the commands, the envelope and exit codes, `StatusRules` and the skill.
   - `CLAUDE.md`: under Commands, the build, test and install commands; under Layout, `Packages/TaDaCLI/` and `skills/ta-da/`.

   Check: the docs name `StatusRules`, `tada` and the skill as built.

## Part 6 — tada and the skill in the app
1. Split `Packages/TaDaCLI` into the `TaDaCLI` library and the `tada` executable. Check:
   - `swift test --package-path Packages/TaDaCLI` passes with the same tests.
   - `swift build -c release --package-path Packages/TaDaCLI` builds `tada`, and `tada --version` prints `dev`.

   Recorded: 44 tests pass. The entry point is `Tada.execute()`: a `main()` in the library resolved to argument-parser's own.
2. Add the `tada` Command Line Tool target and the `TaDaCLI` package to the project, the copy phases to `TaDa`, and `tada --version` from the build settings. Check:
   - The Mac app builds, with `Contents/Helpers/tada` and `Contents/Resources/skills/ta-da/` (the `file-format.md` a file, not a link).
   - The iOS app builds without either.
   - `Contents/Helpers/tada --version` prints the app's version and build.
   - `codesign -d --entitlements -` on the tool shows no sandbox, and `codesign --verify --deep --strict` passes on the app.
   - `TaDa/Acknowledgements.txt` has argument-parser's section, and Settings ▸ About lists it.

   Recorded: the Debug app's tool prints `0.50.0 (75)` and reads SampleVault; a local Release archive has a universal tool with the hardened runtime and only `com.apple.application-identifier`, and passes the strict verify. `AcknowledgementsTests` lists argument-parser. App and core tests: 541 and 640, with UI tests skipped.
3. Add the Command line section to Settings ▸ Integrations. Check:
   - Without `~/.claude`, its command links `tada` only and makes no `~/.claude`.
   - With it, its command links both; `which tada` finds the app's copy, and `/ta-da` is in a new Claude Code session's skills list.
   - Running it again changes nothing; with the app moved, its command names the new place and fixes the links.

   Recorded: `IntegrationsSettingsView.linkCommand` (single-quoted paths), tested in `CommandLineLinkTests`; the command's shape run in zsh with an empty `HOME` linked `tada` only, then both once `~/.claude` existed, and a rerun changed nothing. The section in the running app isn't checked yet.
4. Make `scripts/make-release.sh` run the archived app's `Contents/Helpers/tada --version` and stop unless it prints the release's version and build. Update `SKILL.md` (when `tada` isn't found, Settings ▸ Integrations ▸ Command line, or `scripts/install-cli.sh` from a clone), `docs/architecture.md` (Targets, and the tada section), `docs/releases.md` and `docs/versioning.md` (`tada` and the skill take the app's version). Check:
   - `make-release.sh --dry-run` notarises the app with the tool inside, and the check passes.
   - From the DMG's app, `tada vault` reads a folder outside the app's container.
   - A Sparkle update from the previous build to this one keeps the links, and `tada --version` shows the new build.

   Recorded: the check and the docs are in. `make-release.sh --dry-run`, the DMG check and the Sparkle update aren't run yet: they notarise with Apple and need a release.
