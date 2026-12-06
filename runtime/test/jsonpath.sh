#!/bin/sh
# jsonpath holds Json.Path (2026-12-05, a JSONPath subset, from the ICOS
# portal's preview client) to the compliance test suite of RFC 9535:
# jsonpath/cts.json, 738 cases (jsonpath/ORIGIN.md says where it is
# from).  jsonpath/JsonPathCts.m9 prints what Path did with every case
# and judges nothing; jsonpath.py knows the suite and judges: a case
# inside the subset must give the suite's first node, a valid case
# outside it must be refused as outside the subset, an invalid one
# must be refused.  The three counts are held below, so the subset
# cannot shrink unseen.  The judge's control (four tampered answers
# must be seen) runs first.  jsonpathsabotage.txt: the planted faults,
# each red.
set -e
cd "$(dirname "$0")"

. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
command -v python3 >/dev/null 2>&1 || { echo "SKIP: jsonpath (no python3)"; exit 0; }

export M9RUNTIME=$(cd .. && pwd)
export M9LIBRARY=$(cd ../../corpus && pwd)
W=$(mktemp -d "${TMPDIR:-/tmp}/m9jsonpath-build.XXXXXX")
trap 'rm -rf "$W"' EXIT INT TERM
( cd "$W" && "$M9C" --make -o JsonPathCts "$OLDPWD/jsonpath/JsonPathCts.m9" > build.log 2>&1 ) ||
  { echo "FAIL: jsonpath: JsonPathCts does not build"; cat "$W/build.log"; exit 1; }
# answered, outside the subset, invalid: 159 + 316 + 263 = 738
python3 -I jsonpath.py "$W/JsonPathCts" jsonpath/cts.json 159 316 263
