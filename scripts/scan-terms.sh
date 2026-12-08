#!/bin/bash
# Lists each file in a folder whose text or name holds a word from a terms file, in any case and anywhere in a word.
# Terms are one a line. Blank lines, lines that start with #, CR line endings and the spaces around a term are ignored.
# It exits 0 when nothing holds a term and 1 when something does, after naming each file and term. It exits 2 when
# the terms file is missing or lists no terms, or the folder cannot be read, so a broken scan never reads as clean.
set -euo pipefail
[ "$#" = 2 ] || { echo "usage: scripts/scan-terms.sh TERMS FOLDER" >&2; exit 2; }
terms="$1"
folder="$2"
[ -f "$terms" ] || { echo "No terms file at $terms." >&2; exit 2; }
[ -d "$folder" ] || { echo "No folder at $folder." >&2; exit 2; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
awk '{ sub(/\r$/, ""); gsub(/^[ \t]+|[ \t]+$/, "") } $0 != "" && substr($0, 1, 1) != "#"' "$terms" > "$work/patterns"
[ -s "$work/patterns" ] || { echo "No terms in $terms." >&2; exit 2; }

status=0
(CDPATH= cd -- "$folder" && grep -rioaF -f "$work/patterns" .) > "$work/text" || status=$?
[ "$status" -le 1 ] || { echo "Could not read everything in $folder." >&2; exit 2; }
(CDPATH= cd -- "$folder" && find . -mindepth 1) | grep -iF -f "$work/patterns" | sed 's/$/: in its name/' > "$work/names" || true
sort -u "$work/text" "$work/names" | sed 's|^\./||' > "$work/found"
[ -s "$work/found" ] || exit 0
cat "$work/found"
exit 1
