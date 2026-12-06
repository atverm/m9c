#!/bin/sh
# iolinks holds Io's links and directory removal (Io.Symlink, ReadLink,
# IsLink, IsDir, RemoveDir, RemoveTree; 2026-12-05, from the maps port's
# release publishing) to Python's os.  iolinks/IoLinks.m9 does one call
# a run and prints Io's answer; iolinks.py makes the fixtures in a
# scratch folder of its own and judges them: links both ways (Io reads
# what Python made, Python reads what Io made), lstat's view of links
# and directories, and RemoveTree removing a tree with links into and
# out of it while what they point to stays whole.  It never hands
# RemoveTree a real root.  The judge's control (a changed fixture must
# be seen) runs first.  iolinkssabotage.txt: 7 planted faults, each red.
set -e
cd "$(dirname "$0")"

. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
command -v python3 >/dev/null 2>&1 || { echo "SKIP: iolinks (no python3)"; exit 0; }

export M9RUNTIME=$(cd .. && pwd)
export M9LIBRARY=$(cd ../../corpus && pwd)
W=$(mktemp -d "${TMPDIR:-/tmp}/m9iolinks-build.XXXXXX")
trap 'rm -rf "$W"' EXIT INT TERM
( cd "$W" && "$M9C" --make -o IoLinks "$OLDPWD/iolinks/IoLinks.m9" > build.log 2>&1 ) ||
  { echo "FAIL: iolinks: IoLinks does not build"; cat "$W/build.log"; exit 1; }
python3 -I iolinks.py "$W/IoLinks"
