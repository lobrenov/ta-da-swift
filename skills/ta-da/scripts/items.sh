#!/bin/sh
# Prints one tab-separated line per task, project and area in a Ta Da folder:
# path, kind, status, dueDate, deadline, agenda, project, area, completedDate, subtasks (done/total).
# The folder is, in order: the first argument (a path, or a name from the folder list), TADA_VAULT, the nearest parent of
# the working directory with a top-level "Ta Da/" folder, or the first folder in the list.
# The folder list is ~/.config/ta-da/vaults: one folder path per line, then optionally a tab and its name (else its last
# path component); # starts a comment.
list="$HOME/.config/ta-da/vaults"
listed() { [ -f "$list" ] && grep -Ev '^[[:space:]]*(#|$)' "$list"; }
dir=
if [ -n "$1" ]; then
  if [ -d "$1/Ta Da" ]; then dir=$1
  else
    want=$(printf %s "$1" | tr '[:upper:]' '[:lower:]')
    dir=$(listed | while IFS="$(printf '\t')" read -r p n; do
      [ "$(printf %s "${n:-$(basename "$p")}" | tr '[:upper:]' '[:lower:]')" = "$want" ] && { echo "$p"; break; }
    done)
  fi
  [ -n "$dir" ] || { echo "No Ta Da folder named or at $1" >&2; exit 5; }
elif [ -n "$TADA_VAULT" ]; then dir=$TADA_VAULT
else
  dir=$PWD
  while [ "$dir" != "/" ] && [ ! -d "$dir/Ta Da" ]; do dir=$(dirname "$dir"); done
  [ -d "$dir/Ta Da" ] || dir=$(listed | head -n 1 | cut -f 1)
  [ -n "$dir" ] || { echo "No Ta Da folder above $PWD, and no folder in $list" >&2; exit 5; }
fi
[ -d "$dir/Ta Da" ] || { echo "$dir has no Ta Da/ folder" >&2; exit 5; }
cd "$dir" || exit 5
find . -name '*.md' -not -path '*/.*' -print0 | xargs -0 awk '
function flush() {
  t = tolower(v["type"])
  if (t == "task" || t == "project" || t == "area")
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%d/%d\n", substr(f, 3), t, (t == "area" ? "" : (v["status"] == "" ? "Not Started" : v["status"])),
      v["dueDate"], v["deadline"], v["agenda"], v["project"], v["area"], v["completedDate"], done, done + open
}
FNR == 1 {
  if (f != "") flush()
  f = FILENAME; split("", v); open = 0; done = 0; fence = 0
  line = $0; sub(/^[^-]*/, "", line); fm = (line ~ /^---[ \t]*\r?$/); next
}
fm == 1 && /^---[ \t]*\r?$/ { fm = 2; next }
fm == 1 && /^[A-Za-z]+:/ {
  k = $0; sub(/:.*/, "", k); val = $0; sub(/^[^:]*:[ \t]*/, "", val); sub(/\r$/, "", val)
  gsub(/^"|"$/, "", val); gsub(/\[\[|\]\]/, "", val); sub(/\|.*/, "", val); v[k] = val; next
}
fm == 1 { next }
/^[ \t>]*(```|~~~)/ { fence = !fence; next }
fence { next }
/^[ \t>]*([-*+]|[0-9]+[.)]) \[[ \/<>]\]([ \t]|\r?$)/ { open++ }
/^[ \t>]*([-*+]|[0-9]+[.)]) \[[xX]\]([ \t]|\r?$)/ { done++ }
END { if (f != "") flush() }'
