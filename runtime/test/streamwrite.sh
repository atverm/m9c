#!/bin/sh
# streamwrite.sh holds Parquet's stream writer (StreamBegin, StreamAdd,
# StreamEnd) to WriteOpt and to pyarrow.
#
# streamwrite.m9 writes the same rows by WriteOpt and as a stream, in
# frames whose rows are whole multiples of the row group and in ragged
# ones, and meets the two refusals; streamcheck.py compares the bytes
# and reads every file.  PY is $COLUMNAR_PY, else python3; it needs
# pyarrow, or the gate SKIPs.
set -e
cd "$(dirname "$0")"

REPO=$(cd ../.. && pwd)
. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
PY=${COLUMNAR_PY:-python3}
command -v "$PY" >/dev/null 2>&1 || { echo "SKIP: streamwrite (no $PY)"; exit 0; }
"$PY" -c "import pyarrow" 2>/dev/null || { echo "SKIP: streamwrite (no pyarrow)"; exit 0; }

OUT=$(mktemp -d /tmp/m9streamwrite.XXXXXX)
mkdir -p "$OUT/data"
cp streamwrite.m9 "$OUT/"
export M9RUNTIME="$REPO/runtime"
export M9LIBRARY="${M9LIBRARY_OVERRIDE:-$REPO/corpus}"
( cd "$OUT" && "$M9C" --make -o streamwrite streamwrite.m9 >/dev/null 2>&1 ) \
  || { echo "FAIL: streamwrite does not build"; exit 1; }
said=$("$OUT/streamwrite" "$OUT/data") || { echo "FAIL: streamwrite"; exit 1; }
[ "$said" = "refused other columns
refused no frame" ] || { echo "FAIL: streamwrite: the refusals were not met: $said"; exit 1; }
"$PY" -I streamcheck.py "$OUT/data" || { echo "FAIL: streamcheck"; exit 1; }
rm -rf "$OUT"
echo "PASS -- streamwrite (pyarrow $("$PY" -c 'import pyarrow; print(pyarrow.__version__)') judges StreamBegin, StreamAdd, StreamEnd)"
