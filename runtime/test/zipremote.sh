#!/bin/sh
# zipremote holds Zip.OpenUrl, an archive read by HTTP ranges (2026-12-05,
# from the maps port's Koppen-Geiger download), to Python's zipfile.
# zipremote/ZipRemote.m9 lists an archive or reads a member by URL;
# zipremote.py writes the archives, serves them by ranges from a thread
# of its own (with redirects, a loop, a server without ranges and one
# answering another range), and judges: names, sizes and CRC-32s, every
# member's SHA-256, a small member's cost in bytes, the redirects
# followed, the bad servers refused by name.  A ZIP64 directory is built
# by hand, as zipfile writes one only past 4 GB.  A control runs first.
# zipremotesabotage.txt: 7 planted faults, each red.
set -e
cd "$(dirname "$0")"

. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
command -v python3 >/dev/null 2>&1 || { echo "SKIP: zipremote (no python3)"; exit 0; }

export M9RUNTIME=$(cd .. && pwd)
export M9LIBRARY=$(cd ../../corpus && pwd)
W=$(mktemp -d "${TMPDIR:-/tmp}/m9zipremote-build.XXXXXX")
trap 'rm -rf "$W"' EXIT INT TERM
( cd "$W" && "$M9C" --make -o ZipRemote "$OLDPWD/zipremote/ZipRemote.m9" > build.log 2>&1 ) ||
  { echo "FAIL: zipremote: ZipRemote does not build"; cat "$W/build.log"; exit 1; }
python3 -I zipremote.py "$W/ZipRemote"
