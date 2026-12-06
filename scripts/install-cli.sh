#!/bin/bash
# Links the ta-da Claude skill (skills/ta-da) as ~/.claude/skills/ta-da, so Claude Code loads it in every folder, when
# ~/.claude exists. Builds tada's release product and links it as ~/.local/bin/tada.
# Running it again changes nothing. A different file or link already at either place is left alone.
set -euo pipefail
cd "$(dirname "$0")/.."

# link <name> <target> <link>
link() {
  if [ -L "$3" ] && [ "$(readlink "$3")" = "$2" ]; then
    echo "$1: already linked"
  elif [ -e "$3" ] || [ -L "$3" ]; then
    echo "$1: $3 exists and isn't a link to $2; remove it and run again" >&2
    return 1
  else
    mkdir -p "$(dirname "$3")"
    ln -s "$2" "$3"
    echo "$1: linked $3"
  fi
}

if [ -d "$HOME/.claude" ]; then
  link "ta-da skill" "$PWD/skills/ta-da" "$HOME/.claude/skills/ta-da"
else
  echo "ta-da skill: no ~/.claude, so Claude Code isn't set up; skipped"
fi
swift build -c release --package-path Packages/TaDaCLI --product tada >/dev/null
link tada "$PWD/Packages/TaDaCLI/.build/release/tada" "$HOME/.local/bin/tada"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "tada: add ~/.local/bin to PATH" >&2 ;;
esac
