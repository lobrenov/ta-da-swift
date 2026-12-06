#!/bin/bash
# Links the ta-da Claude skill (skills/ta-da) as ~/.claude/skills/ta-da, so Claude Code loads it in every folder.
# Running it again changes nothing. A different file or link already there is left alone.
set -euo pipefail
cd "$(dirname "$0")/.."

skill="$PWD/skills/ta-da"
link="$HOME/.claude/skills/ta-da"
if [ -L "$link" ] && [ "$(readlink "$link")" = "$skill" ]; then
  echo "ta-da skill: already linked"
elif [ -e "$link" ] || [ -L "$link" ]; then
  echo "ta-da skill: $link exists and isn't a link to $skill; remove it and run again" >&2
  exit 1
else
  mkdir -p "$(dirname "$link")"
  ln -s "$skill" "$link"
  echo "ta-da skill: linked $link"
fi
