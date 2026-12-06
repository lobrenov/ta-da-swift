# Releases

The Mac app is released on GitHub (`lobrenov/ta-da-swift`), one release per build, tagged `v<version>-<build>`. Each release has three files: the update zip, the DMG for first installs, and `appcast.xml`, the Sparkle feed, which lists that build. Installed copies read the latest release's feed (`releases/latest/download/appcast.xml`) on open and daily, and update themselves (Updates in `docs/architecture.md`).

The app is signed with Developer ID (team `U398Z5XX5X`) and notarised, and the app and the DMG are stapled, so a first install opens without unblocking. The signature keeps the same identity from build to build, so the chosen folder is remembered across updates. The app and its widget extension each embed a Developer ID provisioning profile, which carries their capabilities: the App Group `group.com.lobrenov.TaDa` (both) and the iCloud container `iCloud.com.lobrenov.TaDa` (the app, in the production environment). The export makes and renews the profiles (`-allowProvisioningUpdates`).

## Notarisation
Each Mac that releases needs, in its login Keychain:
- the **Developer ID Application** certificate (Xcode › Settings › Accounts › Manage Certificates…, or a `.p12` exported from another Mac), with codesign's access set to Always Allow;
- the notary profile `Notary`, stored once with an app-specific password from account.apple.com:
  ```bash
  xcrun notarytool store-credentials Notary --apple-id <Apple ID> --team-id U398Z5XX5X
  ```

`notarytool history --keychain-profile Notary` checks it.

## Signing key
Updates are signed with an EdDSA key. Its public half is `SUPublicEDKey` in `TaDa/Info.plist`; its private half is in the login Keychain of each Mac that releases (item `https://sparkle-project.org`, account `ed25519`), with a copy in Apple Passwords (Ta Da Sparkle EdDSA key). Without it, installed copies can't update. Sparkle's tools are in the package's artifacts: `<DerivedData>/SourcePackages/artifacts/sparkle/Sparkle/bin`.

To add the key to another Mac, copy it from Passwords, then run, with `<bin>` that Mac's tools folder:
```bash
pbpaste > key.txt && <bin>/generate_keys -f key.txt; rm -f key.txt; pbcopy < /dev/null
```
`generate_keys -p` prints the Keychain's public key. `make-release.sh` stops if it isn't `SUPublicEDKey`.

## Releasing
1. Bump Build (the TaDa project's `CURRENT_PROJECT_VERSION`), and Version as `docs/versioning.md` says.
2. Write the release notes in `docs/release notes/<version>.md`, from the commits since the last release tag (`git log --format=%s <tag>..HEAD`) and the plans archived since. They are for people using Ta Da: what they can now do or will notice, one line each, in the design framework's names, under `## New`, `## Changed` and `## Fixed` (only those with items). No steps, review fixes, versions, tests, docs or code names. A later build of the same version adds to its file. Commit and push.
3. Check:
   ```bash
   scripts/make-release.sh --dry-run
   ```
   It archives, exports with Developer ID, notarises and staples the app and the DMG, then writes `TaDa-<version>-<build>.zip`, `.dmg` and `.html` (the notes file) and `appcast.xml` to `build/release/`, and prints the feed. `build/` is gitignored.
4. Release:
   ```bash
   scripts/make-release.sh
   ```
   It needs a clean tree at `origin/main` and the version's notes file, and stops if the build already has a release. It creates the release as latest, with the notes, zip, DMG and feed. A failed upload leaves a draft release; delete it before running again.

## First install
Requires macOS 26 or later.
1. Download the `.dmg` from the latest release. Double-click it, drag **Ta Da** onto **Applications**, then eject the disk image. A copy opened from Downloads or the disk image can't update itself.
2. Open Ta Da and choose the tasks folder.

Later builds arrive through Ta Da's update window, on open or with Ta Da ▸ Check for Updates…. The folder is remembered.

The app carries `tada` (`Contents/Helpers/tada`) and the ta-da skill; Settings ▸ Integrations gives a command for each that links it (Command line tool; Claude Code skill, which runs `tada claude-skill install`), or says it's detected, and the links follow each update. `make-release.sh` stops unless the exported app's `tada --version` prints the release's version and build.
