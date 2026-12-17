#!/bin/sh
# regions holds the compiler review's checker repros both ways
# (2026-10-21; docs/region-plan.md, step 2).  runtime/test/regions/
# holds the review's checker programs.  24 of them the checker ACCEPTS,
# and they are memory-unsafe under ASan+UBSan (they read freed storage
# or write into read-only storage).  9 are refused companions of
# theirs.  Since 2026-10-26 it also holds the second review's (R2*).
# Each was accepted by 0.25.0 and unsafe, and each must be refused BY
# THE REGION JUDGEMENT (its text).  It holds the third review's
# ownership repros (R3Own*) too.  The owner walk beside the judgement
# refuses them, and its text ends the same way.  Since 2026-10-28 it
# holds the ownership probe's field and procedure-value copies
# (R5Own*), held to the owner walk's text too.  So par 4.2's refusal of
# the move through a selector is not what keeps them out.
#
#   A program in regions.owed is a hole of the old checker that the
#   core closes (docs/checker-core-plan.md; the core refuses by default
#   since 2026-12-14).  It must be refused by --check, by the core and
#   by nothing before it.  Under --no-core-refuse it must pass --check
#   AND still fail under the sanitizers: so the hole is real, and the
#   core is what closes it.
#   Any other program must be refused by --check.
cd "$(dirname "$0")" || exit 1
. ./lib/gen.sh          # runtime/gen is BUILT here, not found

ROOT=$(cd ../.. && pwd)
RT=$(cd .. && pwd)
HERE=$(pwd)
W=$(mktemp -d /tmp/m9regions.XXXXXX)
trap 'rm -rf "$W"' EXIT

gcc -std=c11 -O2 -iquote .. -iquote ../gen ../m9rt.c $COMPILERC -lm -o "$W/m9c" || { echo "regions: FAIL building m9c"; exit 1; }
M9C="$W/m9c"
export M9RUNTIME="$RT" M9LIBRARY="$ROOT/corpus" M9CACHE="$W/cache"
export ASAN_OPTIONS=detect_leaks=0:abort_on_error=0
export UBSAN_OPTIONS=print_stacktrace=1
# The limit covers the compile under the sanitizers too: a loaded
# hosted runner took more than 60 s on one (2026-12-15).
TMO=; command -v timeout > /dev/null 2>&1 && TMO="timeout 180"
OWED="$HERE/regions.owed"
owed () { grep -v '^#' "$OWED" | awk 'NF { print $1 }' | grep -qx "$1"; }
# regions.safe lists the repros the GENERATOR made safe: the checker
# accepts them, and each must run clean under the sanitizers and end
# with the line the list gives after its name.
SAFE="$HERE/regions.safe"
safe () { grep -v '^#' "$SAFE" | awk 'NF { print $1 }' | grep -qx "$1"; }

for name in $(grep -v '^#' "$OWED" | awk 'NF { print $1 }'); do
  [ -f "regions/$name.m9" ] || { echo "regions: FAIL regions.owed names $name: no such program"; exit 1; }
done

fail=0 ; n=0 ; nowed=0 ; nsafe=0
bad () { echo "regions: FAIL $1"; fail=$((fail+1)); }
for f in regions/*.m9; do
  name=$(basename "$f" .m9)
  n=$((n+1))
  if owed "$name"; then
    nowed=$((nowed+1))
    if "$M9C" --check "$f" > "$W/$name.check" 2>&1; then
      bad "$name is owed to the core and is accepted"; continue
    fi
    if ! grep -q '^m9c: the core refuses' "$W/$name.check" || grep -q ' errors in ' "$W/$name.check"; then
      bad "$name is owed to the core and is refused, but not by the core alone:"
      sed 's/^/    /' "$W/$name.check" | head -2; continue
    fi
    if ! "$M9C" --no-core-refuse --check "$f" > "$W/$name.old" 2>&1; then
      bad "$name is owed to the core and the old checker refuses it now -- remove it from regions.owed:"
      sed 's/^/    /' "$W/$name.old" | head -2; continue
    fi
    st=0
    cp "$f" "$W/$name.m9"
    ( cd "$W" && CC="$HERE/lib/sancc" $TMO "$M9C" --no-core-refuse --run "$name.m9" < /dev/null ) > "$W/$name.run" 2>&1 || st=$?
    if [ "$st" = 124 ]; then
      bad "$name is owed and its run under the sanitizers timed out (180 s): no verdict"
    elif ! grep -q -e 'ERROR: AddressSanitizer' -e 'runtime error:' "$W/$name.run" && [ "$st" -le 128 ]; then
      bad "$name is owed but runs clean under the sanitizers (exit $st) -- read it: fixed elsewhere, or no longer a hole"
    fi
    continue
  fi
  if "$M9C" --check "$f" > "$W/$name.check" 2>&1; then
    if safe "$name"; then
      nsafe=$((nsafe+1))
      st=0
      cp "$f" "$W/$name.m9"
      ( cd "$W" && CC="$HERE/lib/sancc" $TMO "$M9C" --run "$name.m9" < /dev/null ) > "$W/$name.run" 2>&1 || st=$?
      want=$(grep -v '^#' "$SAFE" | awk -v n="$name" '$1 == n { sub (/^[^ ]+ +/, ""); print }')
      if grep -q -e 'ERROR: AddressSanitizer' -e 'runtime error:' "$W/$name.run" || [ "$st" != 0 ]; then
        bad "$name is listed safe and the sanitizers report it (exit $st)"
      elif [ "$(tail -1 "$W/$name.run")" != "$want" ]; then
        bad "$name is listed safe and ends with '$(tail -1 "$W/$name.run")', not '$want'"
      fi
      continue
    fi
    bad "$name is accepted by the checker and is not owed"; continue
  elif safe "$name"; then
    bad "$name is listed safe and is refused now:"
    sed 's/^/    /' "$W/$name.check" | head -2
  else
    # The second review's programs (R2*) are held to the REGION
    # judgement's own refusal.  Any refusal used to pass, and 9 of the
    # first review's are refused by an older analysis's text alone.
    case $name in
    # A repro whose hole is a character written into a STR is refused
    # by the type since STR is the UTF-8 type (2026-10-31): a STR has no
    # subscript, so the write cannot be written (nine of them, R2N21
    # and the R4 read-only rows).  Either refusal closes the hole.
    # Since the region walk went (2026-12-14) the core is the region
    # judgement: its refusal stands for the walk's.  A check that runs
    # before it may refuse first (a type error since the UTF switch, an
    # older analysis); then the core must still find the program, so
    # that it stays refused when that check goes.
    R2*|R3Own*|R4*|R5Own*)
      if ! grep -q -e ', regions)' -e 'a UTF has no subscript' -e '^m9c: the core refuses' "$W/$name.check"; then
        "$M9C" --core "$f" 2>&1 > /dev/null | sed -n '/^m9c: the core finds/,$p' | sed 1d | grep -q . ||
          { bad "$name is refused, but not by the region judgement or the core, and the core finds nothing:"; sed 's/^/    /' "$W/$name.check" | head -2; }
      fi ;;
    esac
  fi
done
if [ "$fail" != 0 ]; then echo "regions: $fail FAILED of $n programs"; exit 1; fi
echo "regions: $n review repros; $((n - nowed - nsafe)) refused by the checker, $nowed refused by the core alone and unsafe under ASan without it (regions.owed), $nsafe accepted and safe by the generator (regions.safe)"
