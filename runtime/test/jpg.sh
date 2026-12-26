#!/bin/sh
# This gate holds corpus/Jpg.m9 to libjpeg-turbo, through Pillow: the
# pixels of every picture, byte for byte.
#
# Pillow writes the JPEG files (jpgcheck.py make): many sizes, three
# qualities, 4:4:4, 4:2:2, 4:2:0 and grey, restart markers, and a
# progressive file that Jpg must refuse by name.  JPEG files named on
# the command line are added as they are (NASA's Blue Marble, from M9
# Studio's tools/mapdata.sh).  jpgout decodes each with Jpg; Pillow
# decodes each and compares (jpgcheck.py check).  Without Pillow the
# gate is skipped, and says so.
set -e
cd "$(dirname "$0")"

REPO=$(cd ../.. && pwd)
. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
python3 -I -c 'import PIL' 2>/dev/null || { echo "SKIP: jpg (no Pillow)"; exit 0; }

OUT=$(mktemp -d "${TMPDIR:-/tmp}/m9jpg.XXXXXX"); mkdir -p "$OUT/data"   # a fresh folder each run
cp jpgout.m9 "$OUT/"
export M9RUNTIME="$REPO/runtime"
export M9LIBRARY="$REPO/corpus"
( cd "$OUT" && "$M9C" --make -o jpgout jpgout.m9 > build.log 2>&1 ) \
  || { cat "$OUT/build.log"; echo "FAIL: jpgout does not build"; exit 1; }

python3 -I jpgcheck.py make "$OUT/data" "$@"
for f in "$OUT"/data/*.jpg; do
  "$OUT/jpgout" "$f" "${f%.jpg}.out" || { echo "FAIL: jpgout $(basename "$f")"; exit 1; }
done
python3 -I jpgcheck.py check "$OUT/data"
