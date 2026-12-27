#!/bin/sh
# sqlite holds corpus/Sqlite.m9 against Python's sqlite3 module, both
# ways (2026-12-25, for M9 Studio's data controls).  sqlite.py writes a
# database with the hard cases -- the extremes of an integer, a real's
# last digit, -0.0, the smallest double, infinity, text with quotes,
# line ends, characters outside the BMP and 70,000 octets, blobs, NULL
# -- and sqlite/SqliteGate.m9 must read every cell as Python does.  Then
# SqliteGate writes with parameters (affinity making numbers of text,
# NULL, a transaction rolled back, a long text) and Python reads the
# file.  Four statements must fail with SQLite's own codes.
#
# It needs the system's libsqlite3 to link (libsqlite3-dev on Debian),
# and python3; without them it says so and skips with 77.
cd "$(dirname "$0")" || exit 1
. ./lib/freshm9c.sh                      # M9C, built from runtime/gen

command -v python3 > /dev/null || { echo "sqlite: SKIP -- no python3"; exit 77; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
RT=$(cd .. && pwd)
LIB=$(cd ../../corpus && pwd)
cp sqlite/SqliteGate.m9 "$W/"
if ! ( cd "$W" && M9RUNTIME="$RT" M9LIBRARY="$LIB" "$M9C" --make -o SqliteGate SqliteGate.m9 ) > "$W/build.log" 2>&1; then
  if grep -q "lsqlite3" "$W/build.log"; then echo "sqlite: SKIP -- no libsqlite3 to link"; exit 77; fi
  echo "sqlite: FAIL building SqliteGate"; tail -8 "$W/build.log"; exit 1
fi
python3 -I sqlite.py "$W/SqliteGate" "$W"
