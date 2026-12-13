# Versioning

The Ta Da app (Mac and iPhone) is versioned `x.y.z (n)`. The Obsidian plugin is versioned `x.y.z`.

## Version x.y.z
- `x`: major version, bumped by decision. `y` and `z` reset to 0.
- `y`: feature, bumped when a build plan is completed (moved to `docs/build plans/archive/`) or by decision. `z` resets to 0.
- `z`: increment: a build plan stage, a logical group of commits, or a fix.

## Build n (app only)
- Goes up by one for each build from changed code that goes out: a release, or an install on a device. Bump it, and commit it, before that build. Building the same code again, on any Mac, keeps its number. Runs from Xcode during development don't count.
- Never resets, independent of the version. A new version always goes out with a new build.
- The Mac and iPhone apps share the version and build (one target), and its extensions take the app's, as do `tada` and the ta-da skill inside the Mac app (`tada --version`).

## Where they're set
- App: the TaDa project's build settings (project › TaDa › Build Settings), `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`; the app and its extensions inherit them. The test targets stay at 1.0 (1).
- Plugin: `version` in `manifest.json` and `package.json`, plus a `versions.json` entry (plugin version → Obsidian `minAppVersion`).

## Tags
- Version: each new version is tagged in its own repo, on the commit that sets it, when that commit is pushed: the app `v<x.y.z>`, the plugin `<x.y.z>` (from 0.5.1). A version's builds are the build numbers between its tag and the next.
- Release (app only): `scripts/make-release.sh` tags the commit it releases `v<x.y.z>-<n>` (`docs/releases.md`). A version is tagged whether or not it's released.
- The plugin's version tag is also its release: Obsidian downloads the release whose tag is the manifest version, and pushing the tag publishes it.

## Plugin pairing
Each plugin version is paired with the Ta Da version whose TaDaCore it ports, meaning the version whose conformance fixtures its tests pass. A TaDaCore or file format change in Ta Da is ported to the plugin, and the plugin version that ships it is paired with that Ta Da version.

| Plugin | Ta Da |
|---|---|
| 0.1.0 | 0.33.0 |
| 0.1.1 | 0.33.0 |
| 0.2.0 | 0.34.0 |
| 0.2.1 | 0.34.1 |
| 0.3.0 | 0.34.10 |
| 0.3.1 | 0.34.12 |
| 0.3.2 | 0.34.15 |
| 0.3.3 | 0.35.1 |
| 0.3.4 | 0.35.2 |
| 0.4.0 | 0.36.0 |
| 0.4.1 | 0.36.0 |
| 0.4.2 | 0.36.3 |
| 0.4.3 | 0.36.4 |
| 0.5.0 | 0.36.5 |
| 0.5.1 | 0.36.5 |
| 0.5.2 | 0.36.5 |
| 0.5.3 | 0.36.5 |
| 0.5.4 | 0.36.5 |
| 0.5.5 | 0.38.7 |
| 0.5.6 | 0.38.8 |
| 0.5.7 | 0.38.8 |
| 0.5.8 | 0.38.8 |
| 0.6.0 | 0.39.0 |
| 0.7.0 | 0.40.0 |
| 0.8.0 | 0.42.0 |
| 0.8.1 | 0.43.0 |
| 0.9.0 | 0.45.0 |
| 0.9.1 | 0.45.1 |
| 0.9.2 | 0.45.2 |
| 0.9.3 | 0.45.2 |
| 0.9.4 | 0.45.2 |
| 0.9.5 | 0.48.3 |
| 0.9.6 | 0.48.3 |
| 0.9.7 | 0.48.3 |
| 0.9.8 | 0.49.3 |
| 0.9.9 | 0.49.4 |
| 0.10.0 | 0.50.0 |
| 0.10.1 | 0.53.1 |
