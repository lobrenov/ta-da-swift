# Ta Da — tada-cli v2

## Context
The Mac app carries `tada` (`Contents/Helpers/tada`) and the ta-da skill (`Contents/Resources/skills/ta-da`). Settings ▸ Integrations shows a command for each, which links it: `~/.local/bin/tada` and `~/.claude/skills/ta-da` (tada-cli v1 Part 6). A Sparkle update replaces the app at the same path, so the links lead to the new build without running anything again.

v2 has Settings say when each is already linked to this copy of the app, and installs the skill with `tada claude-skill install`.

## Decisions
- **Links, not copies:** the skill stays as files in the app, and `tada claude-skill install` links to them. Updates keep following the app, so there's no version to compare: linked to this copy of the app is current.
- **Reading the links:** the sandbox lets the app read a link and a file's attributes anywhere, so it needs no entitlement. It finds the user's home folder with `getpwuid`, since the sandbox's home is its container.
- **Row state:** `CommandLineLink.state(at:expected:)` in `TaDa/Settings/` reads the path and compares standardised paths:
  - `.linked`: the link resolves to `expected`. The row says "Ta Da CLI detected!" or "Ta Da Claude Code skill detected!", with no command.
  - `.missing`: nothing at the link's path. The row shows the command.
  - `.elsewhere`: a link to another place (another copy of the app, the repo's build, a broken link), or a file or folder. The row shows the command.
- **When:** the rows read the links on appear and when the app becomes active, so a command run in Terminal shows on returning to Settings.
- **`tada claude-skill install`:**
  - Finds the app from tada's own path, symlinks resolved (it runs as `~/.local/bin/tada`): `<app>/Contents/Helpers/tada` → `<app>/Contents/Resources/skills/ta-da`.
  - Links `~/.claude/skills/ta-da` to it, making `~/.claude/skills` when needed. A link to anywhere else is replaced.
  - Exits 3 (`NOT_FOUND`) and writes nothing when `~/.claude` doesn't exist, or when tada isn't inside an app (the SwiftPM build). Exits 4 (`CONFLICT`) and writes nothing when a file or folder (not a link) is at the path.
  - Already linked: exits 0 and changes nothing.
  - `--dry-run` says what it would link. Output is the envelope: `{link, target, changed}`.
  - Needs no folder: it reads `Environment.home`, not `--vault`.
- **Claude Code skill row:** its command is `'<app>/Contents/Helpers/tada' claude-skill install`, by full path, so it works without the Command line tool linked. `IntegrationsSettingsView.skillCommand` returns it.
- **Command line tool row:** its command stays `mkdir -p ~/.local/bin && ln -sfn '<app>/Contents/Helpers/tada' ~/.local/bin/tada`.
- **`install-cli.sh`:** unchanged. It links the repo's `skills/ta-da`, so edits there apply at once. Settings shows that as `.elsewhere`.
- **Not in v2:** a `tada` command that links itself, an uninstall command, and tada outside the app.

## Part 1 — Detection in Settings
1. Run the app and core tests. Check: they pass. Record the counts.

   Recorded: 542 and 640 tests, with UI tests skipped.
2. Add `CommandLineLink` with `CommandLineLinkTests` cases. Check, for the tool and the skill paths:
   - no file is `.missing`;
   - a link to this app's path, written with or without a trailing `/` or through `..`, is `.linked`;
   - a link to another app, to the repo, and a broken link are `.elsewhere`;
   - a file or folder at the path is `.elsewhere`.

   Recorded: `CommandLineLinkStateTests`, for both paths.
3. Add the states to both rows of `IntegrationsSettingsView`, read on appear and on `NSApplication.didBecomeActiveNotification`. Check, in the running app:
   - with both links to this app, both rows say detected;
   - with `~/.local/bin/tada` removed, the tool row shows its command, and after running it and returning to Settings, says detected;
   - with `~/.claude/skills/ta-da` linked to the repo (`install-cli.sh`), the skill row shows its command.

   Recorded: an ad-hoc signed sandboxed binary reads both links and their attributes with no entitlement, and can't read `~/.zshrc`. Debug and test-host builds carry a read-only exception for `/`, so they can't show this. App and core tests: 543 and 640.

## Part 2 — `tada claude-skill install`
1. Add `ClaudeSkillCommand` (`claude-skill`) with `ClaudeSkillInstallCommand` (`install`) to `Packages/TaDaCLI/Sources/TaDaCLI/`, taking the app path from `Environment` (tada's resolved executable path in `Environment.current`). Check, in `ClaudeSkillTests` with a temporary home and app:
   - it links `~/.claude/skills/ta-da` to the app's skill and reports `changed: true`; again, `changed: false`;
   - a link to another place is replaced;
   - no `~/.claude`, or no app, exits 3 and writes nothing;
   - a folder at the path exits 4 and leaves it;
   - `--dry-run` writes nothing;
   - `tada claude-skill --help` and `tada help claude-skill install` print their help.

   Recorded: `ClaudeSkillTests`; the package's tests are 50 in 8 suites. `Environment.executable` is `Bundle.main.executableURL`, symlinks resolved.
2. Make `skillCommand` return the full-path `tada claude-skill install`, and update `CommandLineLinkTests`. Check, in the running app:
   - the skill row's command, run in Terminal, links the skill, and the row says detected on returning;
   - from the Debug app, with `~/.claude` absent (`HOME` set to an empty folder), it exits 3 and makes nothing.

   Recorded: the Debug app's `tada claude-skill install --dry-run` would link `~/.claude/skills/ta-da` to its skill; the SwiftPM build exits 3. The real install and the row weren't run in the running app, to keep `~/.claude/skills/ta-da` on the repo; `ClaudeSkillTests` covers the link, and HOME doesn't move tada's home folder.
3. Update `SKILL.md` (when `tada` isn't found), `docs/architecture.md` (the tada section: the commands, `CommandLineLink`), `docs/releases.md` (First install), CLAUDE.md's install line, and tip jar v1 (`CommandLineLink` moves behind `#if GITHUB_BUILD` with the rows). Check: the docs name `tada claude-skill install` and `CommandLineLink` as built.
4. Run the app, core and TaDaCLI tests. Check: they pass, with UI tests skipped.

   Recorded: 543 app, 640 core and 50 TaDaCLI tests.
