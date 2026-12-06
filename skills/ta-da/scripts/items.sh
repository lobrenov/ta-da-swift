#!/bin/sh
# Prints one tab-separated line per task, project and area in the Ta Da folder:
# path, kind, status, dueDate, deadline, agenda, project, area, completedDate, subtasks (done/total).
# The folder is the first argument, else the nearest parent of the working directory with a top-level "Ta Da/" folder.
dir=${1:-$PWD}
if [ -z "$1" ]; then
  while [ "$dir" != "/" ] && [ ! -d "$dir/Ta Da" ]; do dir=$(dirname "$dir"); done
  [ -d "$dir/Ta Da" ] || { echo "No Ta Da folder above $PWD" >&2; exit 5; }
fi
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
