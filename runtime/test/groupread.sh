#!/bin/sh
# groupread.sh holds Parquet.Footer and Parquet.ReadGroups to pyarrow.
#
# It writes groups.parquet with M9 (columnarout.m9) and two files with
# pyarrow's own writer (groupcheck.py write), reads each with
# groupread.m9, and compares that with pyarrow's reading
# (groupcheck.py check).  PY is $COLUMNAR_PY, else python3; it needs
# pyarrow, or the gate SKIPs.
set -e
cd "$(dirname "$0")"

REPO=$(cd ../.. && pwd)
. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
PY=${COLUMNAR_PY:-python3}
command -v "$PY" >/dev/null 2>&1 || { echo "SKIP: groupread (no $PY)"; exit 0; }
"$PY" -c "import pyarrow" 2>/dev/null || { echo "SKIP: groupread (no pyarrow)"; exit 0; }

OUT=$(mktemp -d /tmp/m9groupread.XXXXXX)
mkdir -p "$OUT/data"
cp columnarout.m9 groupread.m9 "$OUT/"
export M9RUNTIME="$REPO/runtime"
export M9LIBRARY="${M9LIBRARY_OVERRIDE:-$REPO/corpus}"
( cd "$OUT" && "$M9C" --make -o columnarout columnarout.m9 >/dev/null 2>&1 \
             && "$M9C" --make -o groupread groupread.m9 >/dev/null 2>&1 ) \
  || { echo "FAIL: groupread or columnarout does not build"; exit 1; }
"$OUT/columnarout" "$OUT/data" || { echo "FAIL: columnarout"; exit 1; }
"$PY" -I groupcheck.py write "$OUT/data"
args=""
for f in groups groups-one foreign-v1 foreign-v2; do
  "$OUT/groupread" "$OUT/data/$f.parquet" > "$OUT/data/$f.json" \
    || { echo "FAIL: groupread $f.parquet"; exit 1; }
  # the same through a footing parsed once and copied (ReadGroupsFrom)
  "$OUT/groupread" "$OUT/data/$f.parquet" --footing > "$OUT/data/$f.footing.json" \
    || { echo "FAIL: groupread --footing $f.parquet"; exit 1; }
  cmp -s "$OUT/data/$f.json" "$OUT/data/$f.footing.json" \
    || { echo "FAIL: groupread --footing $f.parquet reads otherwise than ReadGroups"; exit 1; }
  args="$args $OUT/data/$f.parquet $OUT/data/$f.json"
done
# shellcheck disable=SC2086
"$PY" -I groupcheck.py check $args
rm -rf "$OUT"
