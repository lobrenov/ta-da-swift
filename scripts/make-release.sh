#!/bin/bash
# Archives Ta Da, exports it with Developer ID, notarises and staples the app and the DMG,
# and publishes build/release/ as a GitHub release: DMG, update zip, notes and the Sparkle feed.
# --dry-run builds, notarises and prints the files, and creates no release.
set -euo pipefail
cd "$(dirname "$0")/.."

REPO=lobrenov/ta-da-swift
TEAM=U398Z5XX5X
NOTARY_PROFILE=Notary
DRY=0
case "${1:-}" in
  "") ;;
  --dry-run) DRY=1 ;;
  *) echo "usage: $0 [--dry-run]" >&2; exit 1 ;;
esac

git fetch -q --tags origin main
if [ $DRY -eq 0 ]; then
  [ -z "$(git status --porcelain)" ] || { echo "Working tree isn't clean." >&2; exit 1; }
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "HEAD isn't origin/main." >&2; exit 1; }
fi

check_unreleased() {
  if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    echo "$TAG already has a release." >&2
    exit 1
  fi
}

SETTINGS=$(xcodebuild -workspace TaDa.xcworkspace -scheme TaDa -configuration Release -destination 'generic/platform=macOS' -showBuildSettings 2>/dev/null) \
  || { echo "xcodebuild -showBuildSettings failed." >&2; exit 1; }
BUILD_DIR=$(awk '$1=="BUILD_DIR"{print $3}' <<<"$SETTINGS")
SPARKLE_BIN="${BUILD_DIR%/Build/Products}/SourcePackages/artifacts/sparkle/Sparkle/bin"
[ -x "$SPARKLE_BIN/generate_appcast" ] || { echo "Sparkle's generate_appcast isn't in $SPARKLE_BIN; resolve packages in Xcode first." >&2; exit 1; }
TAG="v$(awk '$1=="MARKETING_VERSION"{print $3}' <<<"$SETTINGS")-$(awk '$1=="CURRENT_PROJECT_VERSION"{print $3}' <<<"$SETTINGS")"
check_unreleased
NOTES_FILE="docs/release notes/$(awk '$1=="MARKETING_VERSION"{print $3}' <<<"$SETTINGS").md"
[ -s "$NOTES_FILE" ] || { echo "No release notes at $NOTES_FILE (docs/releases.md)." >&2; exit 1; }

ARCHIVE=build/TaDa.xcarchive
EXPORT=build/export
STAGING=build/dmg
OUT=build/release

xcodebuild -workspace TaDa.xcworkspace -scheme TaDa -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" archive

rm -rf "$EXPORT"
mkdir -p "$EXPORT"
cat > build/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>iCloudContainerEnvironment</key><string>Production</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$TEAM</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
  -exportOptionsPlist build/ExportOptions.plist -allowProvisioningUpdates

APP="$EXPORT/TaDa.app"
ditto -c -k --keepParent "$APP" "$EXPORT/notarise.zip"
xcrun notarytool submit "$EXPORT/notarise.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute -vv "$APP"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")
MINIMUM=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")
[ "$("$SPARKLE_BIN/generate_keys" -p)" = "$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP/Contents/Info.plist")" ] \
  || { echo "The Keychain's Sparkle key doesn't match the archived app's SUPublicEDKey." >&2; exit 1; }
[ "$("$APP/Contents/Helpers/tada" --version)" = "$VERSION ($BUILD)" ] \
  || { echo "The archived app's Contents/Helpers/tada doesn't print $VERSION ($BUILD)." >&2; exit 1; }
TAG="v$VERSION-$BUILD"
check_unreleased
NAME="TaDa-$VERSION-$BUILD"

rm -rf "$STAGING" "$OUT"
mkdir -p "$STAGING" "$OUT/feed"
ditto "$APP" "$STAGING/Ta Da.app"
codesign --verify --deep --strict "$STAGING/Ta Da.app"

ditto -c -k --keepParent "$STAGING/Ta Da.app" "$OUT/$NAME.zip"

ln -s /Applications "$STAGING/Applications"
cat > "$STAGING/Read Me First.txt" <<README
Ta Da beta (requires macOS ${MINIMUM%.0} or later)

1. Drag Ta Da onto the Applications folder in this window.
2. Open Ta Da and choose your tasks folder.

Later builds arrive by themselves through Ta Da's update window (Check for Updates... in the Ta Da menu), and the folder is remembered.
README
hdiutil create -volname "Ta Da" -srcfolder "$STAGING" -format UDZO "$OUT/$NAME.dmg"
codesign --sign "Developer ID Application: LEON OBRENOV ($TEAM)" --timestamp "$OUT/$NAME.dmg"
xcrun notarytool submit "$OUT/$NAME.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$OUT/$NAME.dmg"
spctl --assess --type open --context context:primary-signature -vv "$OUT/$NAME.dmg"

# The notes file: "## " headings, "- " items and paragraphs.
{
  inList=0
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line//&/&amp;}; line=${line//</&lt;}; line=${line//>/&gt;}
    if [[ $line == "- "* ]]; then
      [ $inList -eq 1 ] || { echo "<ul>"; inList=1; }
      echo "<li>${line#- }</li>"
      continue
    fi
    [ $inList -eq 0 ] || { echo "</ul>"; inList=0; }
    if [[ $line == "## "* ]]; then echo "<h3>${line#\#\# }</h3>"
    elif [ -n "$line" ]; then echo "<p>$line</p>"
    fi
  done < "$NOTES_FILE"
  [ $inList -eq 0 ] || echo "</ul>"
} > "$OUT/$NAME.html"

cp "$OUT/$NAME.zip" "$OUT/$NAME.html" "$OUT/feed/"
"$SPARKLE_BIN/generate_appcast" --maximum-deltas 0 --embed-release-notes \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" "$OUT/feed"
mv "$OUT/feed/appcast.xml" "$OUT/appcast.xml"
rm -rf "$OUT/feed"

if [ $DRY -eq 1 ]; then
  echo "$PWD/$OUT/$NAME.zip"
  echo "$PWD/$OUT/$NAME.dmg"
  echo "$PWD/$OUT/appcast.xml"
  cat "$OUT/appcast.xml"
  exit 0
fi

gh release create "$TAG" --repo "$REPO" --target "$(git rev-parse HEAD)" --latest \
  --title "Ta Da $VERSION ($BUILD)" --notes-file "$NOTES_FILE" \
  "$OUT/$NAME.zip" "$OUT/$NAME.dmg" "$OUT/appcast.xml"
