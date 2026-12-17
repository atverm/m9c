#!/bin/sh
# coregold holds the lowering into the core (docs/checker-core-plan.md,
# step 1) to what is recorded: `m9c --core' of every program in
# genforms/, of corefix/ and of every program regions.owed names, byte for byte
# against runtime/test/coregold/DIR-NAME.core.
#
# It also holds that the lowering knows every form of them: a program
# with a form not lowered is red.  And a record whose program is gone
# or refused now is red, so the records follow the fixtures.
#
# It holds what the shadow interpreter finds as well (step 2): the
# findings `m9c --core' prints for a program, against DIR-NAME.find.  A
# program without findings has no such record.  Nothing is refused by a
# finding yet, so the record says what the interpreter sees today, not
# what is right: a changed record is read, as a changed core is.
#
# And it holds what the interpreter finds in the probes, the programs
# the checker refuses, against the one record probes.find.  This is the
# measure that counts: a probe that had a finding and lost it is red.
# `m9c --core' prints a refused program's findings and no core.
#
# And it holds the refused counterparts in corerefused/ against the
# record refused.find: each must have a finding.
#
# And it holds that the interpreter finds nothing in the corpus.
#
# The records are made by coregen.sh, never here: a gate that
# regenerates what it compares against cannot fail.  Read the diff
# coregen.sh makes, and commit it with the change that made it.
#
#   coregold.sh           compare
#   coregold.sh RECORD    coregen.sh calls it so: write the records
cd "$(dirname "$0")" || exit 1
. ./lib/gen.sh          # runtime/gen is BUILT here, not found

ROOT=$(cd ../.. && pwd)
RT=$(cd .. && pwd)
HERE=$(pwd)
W=$(mktemp -d "${TMPDIR:-/tmp}/m9coregold.XXXXXX")
trap 'rm -rf "$W"' EXIT

gcc -std=c11 -O2 -iquote .. -iquote ../gen ../m9rt.c $COMPILERC -lm -o "$W/m9c" ||
  { echo "coregold: FAIL building m9c"; exit 1; }
M9C="$W/m9c"
export M9RUNTIME="$RT" M9LIBRARY="$ROOT/corpus" M9CACHE="$W/cache"
GOLD="$HERE/coregold"
mode=${1:-compare}
[ "$mode" = RECORD ] && mkdir -p "$GOLD"

fail=0 ; n=0 ; nf=0
bad () { echo "coregold: FAIL $1"; fail=$((fail+1)); }

# COREGOLD_ONLY names the sections to run: fixtures, probes, corpus.
# A sabotage that expects one section red runs that one.  A partial run
# says so in its last line and records nothing.
only=${COREGOLD_ONLY:-fixtures probes corpus}
want () { case " $only " in *" $1 "*) return 0 ;; esac ; return 1 ; }
[ "$mode" = RECORD ] && [ -n "${COREGOLD_ONLY:-}" ] &&
  { echo "coregold: FAIL RECORD writes every section, COREGOLD_ONLY is set"; exit 1; }

# Every program is interpreted first, COREGOLD_JOBS at a time, each
# with a cache of its own.  The loops below read what the runs left:
# KEY.core, KEY.err and KEY.rc.  They compare in the order they always
# did, so the report is the same.
jobs=${COREGOLD_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}
cat > "$W/run1" <<'RUN1'
#!/bin/sh
# run1 W M9C DIR FILE KEY
# A folder lib beside the programs holds the modules they import.
# Those are not programs of the gate: today's checker refuses some.
cd "$3" || { echo 1 > "$1/$5.rc"; exit 0; }
inc="" ; [ -d lib ] && inc="-I lib"
M9CACHE="$1/cache/$5" "$2" --core $inc "$4" > "$1/$5.core" 2> "$1/$5.err"
echo $? > "$1/$5.rc"
RUN1
owed=$(grep -v '^#' regions.owed | awk 'NF { print "regions/" $1 ".m9" }')
{
  if want fixtures; then
    for f in genforms/*.m9 corefix/*.m9 $owed; do
      d=$(dirname "$f") ; b=$(basename "$f" .m9)
      printf '%s\n%s\n%s\n' "$HERE/$d" "$b.m9" "$d-$b"
    done
  fi
  if want probes; then
    for f in "$ROOT"/probes/*.m9; do
      b=$(basename "$f" .m9) ; printf '%s\n%s\n%s\n' "$ROOT/probes" "$b.m9" "p-$b"
    done
    for f in corerefused/*.m9; do
      b=$(basename "$f" .m9) ; printf '%s\n%s\n%s\n' "$HERE/corerefused" "$b.m9" "r-$b"
    done
  fi
  if want corpus; then
    for f in "$ROOT"/corpus/*.m9; do
      b=$(basename "$f" .m9) ; printf '%s\n%s\n%s\n' "$ROOT/corpus" "$b.m9" "c-$b"
    done
  fi
} | tr '\n' '\0' | xargs -0 -n 3 -P "$jobs" sh "$W/run1" "$W" "$M9C" ||
  { echo "coregold: FAIL the runs did not all start"; exit 1; }
ran () { [ "$(cat "$W/$1.rc" 2>/dev/null)" = 0 ]; }
: > "$W/keys"
fixtures="" ; want fixtures && fixtures="$(echo genforms/*.m9 corefix/*.m9) $owed"
for f in $fixtures; do
  d=$(dirname "$f") ; b=$(basename "$f" .m9) ; key="$d-$b"
  echo "$key" >> "$W/keys"
  n=$((n+1))
  if ! ran "$key"; then
    bad "$f has no core: $(grep -m1 . "$W/$key.err")"; continue
  fi
  if grep -q '^m9c: not lowered' "$W/$key.err"; then
    bad "$f holds a form the lowering does not know:"
    sed -n '2,4p' "$W/$key.err" | sed 's/^/    /'
    continue
  fi
  if [ "$mode" = RECORD ]; then
    cp "$W/$key.core" "$GOLD/$key.core"
  elif [ ! -f "$GOLD/$key.core" ]; then
    bad "$f has no record -- read its core, then runtime/test/coregen.sh"
  elif ! cmp -s "$W/$key.core" "$GOLD/$key.core"; then
    bad "$f: its core is not the one recorded (< recorded, > this tree) -- read it, then runtime/test/coregen.sh"
    diff "$GOLD/$key.core" "$W/$key.core" | head -8 | sed 's/^/    /'
  fi
  sed -n '/^m9c: the core finds/,$p' "$W/$key.err" | sed 1d > "$W/$key.find"
  [ -s "$W/$key.find" ] && nf=$((nf+1))
  if [ "$mode" = RECORD ]; then
    rm -f "$GOLD/$key.find"
    [ -s "$W/$key.find" ] && cp "$W/$key.find" "$GOLD/$key.find"
  else
    [ -f "$GOLD/$key.find" ] && cp "$GOLD/$key.find" "$W/$key.want" || : > "$W/$key.want"
    if ! cmp -s "$W/$key.find" "$W/$key.want"; then
      bad "$f: its findings are not the ones recorded (< recorded, > this tree) -- read them, then runtime/test/coregen.sh"
      diff "$W/$key.want" "$W/$key.find" | head -8 | sed 's/^/    /'
    fi
  fi
done
for g in "$GOLD"/*.core "$GOLD"/*.find; do
  want fixtures || continue
  [ -f "$g" ] || continue
  [ "$(basename "$g")" = probes.find ] && continue
  [ "$(basename "$g")" = refused.find ] && continue
  k=$(basename "$g") ; k=${k%.core} ; k=${k%.find}
  if ! grep -qx "$k" "$W/keys"; then
    if [ "$mode" = RECORD ]; then rm -f "$g"
    else bad "the record $(basename "$g") has no program: it is gone, or no longer owed -- runtime/test/coregen.sh"
    fi
  fi
done
np=0 ; npf=0
: > "$W/probes.find"
for f in "$ROOT"/probes/*.m9; do
  want probes || continue
  b=$(basename "$f" .m9) ; np=$((np+1))
  [ -f "$W/p-$b.rc" ] || { bad "probes/$b.m9 was not run"; continue; }
  cp "$W/p-$b.err" "$W/p.err"
  sed -n '/^m9c: the core finds/,$p' "$W/p.err" | sed 1d | grep . > "$W/p.find"
  if ran "p-$b" && [ ! -s "$W/p.find" ]; then
    # Every probe is refused.  The checker accepts some since the region
    # walk went (2026-12-14): then the core refuses them, by its
    # findings.  Accepted with none, the probe would pass.
    bad "probes/$b.m9 is accepted under --core and the core finds nothing"
  fi
  if [ -s "$W/p.find" ]; then
    npf=$((npf+1))
    echo "== $b" >> "$W/probes.find"
    cat "$W/p.find" >> "$W/probes.find"
  fi
done
if ! want probes; then :
elif [ "$mode" = RECORD ]; then
  cp "$W/probes.find" "$GOLD/probes.find"
elif ! cmp -s "$W/probes.find" "$GOLD/probes.find"; then
  bad "probes: the findings are not the ones recorded (< recorded, > this tree) -- read them, then runtime/test/coregen.sh"
  diff "$GOLD/probes.find" "$W/probes.find" | head -8 | sed 's/^/    /'
fi
# The programs in corerefused/ are refused, by the checker or by the
# core, and each is the counterpart of a rule that lets the interpreter
# find less: the case where the rule must not apply.  Each must have a
# finding, and the findings are held against the one record
# refused.find.
nr=0
: > "$W/refused.find"
for f in corerefused/*.m9; do
  want probes || continue
  b=$(basename "$f" .m9) ; nr=$((nr+1))
  [ -f "$W/r-$b.rc" ] || { bad "corerefused/$b.m9 was not run"; continue; }
  sed -n '/^m9c: the core finds/,$p' "$W/r-$b.err" | sed 1d | grep . > "$W/r.find"
  if [ -s "$W/r.find" ]; then
    echo "== $b" >> "$W/refused.find"
    cat "$W/r.find" >> "$W/refused.find"
  else
    bad "corerefused/$b.m9: a refused counterpart the interpreter does not find"
  fi
done
if ! want probes; then :
elif [ "$mode" = RECORD ]; then
  cp "$W/refused.find" "$GOLD/refused.find"
elif ! cmp -s "$W/refused.find" "$GOLD/refused.find"; then
  bad "corerefused: the findings are not the ones recorded (< recorded, > this tree) -- read them, then runtime/test/coregen.sh"
  diff "$GOLD/refused.find" "$W/refused.find" | head -8 | sed 's/^/    /'
fi
# The corpus has no finding at all (2026-12-10): every module of it is
# a program the checker accepts and the interpreter finds nothing in.
# A finding there is a fault of the interpreter or of the module, and
# it is read before anything is recorded.  Nothing records this: it is
# a count that must be zero, in RECORD mode too.
nc=0
for f in "$ROOT"/corpus/*.m9; do
  want corpus || continue
  b=$(basename "$f") ; nc=$((nc+1))
  cp "$W/c-${b%.m9}.err" "$W/c.err" 2>/dev/null || : > "$W/c.err"
  ran "c-${b%.m9}" ||
    { bad "corpus/$b has no core: $(grep -m1 . "$W/c.err")"; continue; }
  sed -n '/^m9c: the core finds/,$p' "$W/c.err" | sed 1d | grep . > "$W/c.find"
  if [ -s "$W/c.find" ]; then
    bad "corpus/$b: the interpreter finds something in the corpus"
    head -4 "$W/c.find" | sed 's/^/    /'
  fi
done
# Every owed repro is found (2026-12-10): a program the checker accepts
# and ASan faults has a finding on record.  The record holds its text.
no=0
for r in $(grep -v '^#' regions.owed | awk 'NF{print $1}'); do
  want fixtures || continue
  no=$((no+1))
  [ -s "coregold/regions-$r.find" ] ||
    bad "regions/$r: an owed repro the interpreter does not find"
done

# --core-refuse (stage 1 of the switch, 2026-12-14): an owed repro is
# refused with the core's findings, and a program the core finds clean
# still passes the check.  One of each, a control pair.
if want fixtures; then
  ( cd regions && "$M9C" --core-refuse --check R10RoElemField.m9 ) > "$W/cr.out" 2>&1 &&
    bad "--core-refuse: regions/R10RoElemField is accepted"
  grep -q '^m9c: the core refuses' "$W/cr.out" && grep -q 'core findings in R10RoElemField.m9' "$W/cr.out" ||
    bad "--core-refuse: regions/R10RoElemField is not refused by the core: $(grep -m1 . "$W/cr.out")"
  ( cd corefix && "$M9C" --core-refuse --check CfElemOwnField.m9 ) > "$W/cr.out" 2>&1 ||
    bad "--core-refuse: corefix/CfElemOwnField is refused: $(grep -m1 . "$W/cr.out")"
fi

if [ "$fail" != 0 ]; then echo "coregold: $fail FAILED of $n programs"; exit 1; fi
if [ -n "${COREGOLD_ONLY:-}" ]; then
  echo "coregold: PARTIAL ($only): $n programs, $np probes, $nc corpus modules, nothing red in them"
elif [ "$mode" = RECORD ]; then
  echo "coregen: $n cores written to runtime/test/coregold, findings of $nf programs, of $npf of $np probes and of $nr refused counterparts"
else
  echo "coregold: $n programs, each core as recorded, no form unknown, findings of $nf as recorded; $npf of $np probes with a finding, as recorded; $nr refused counterparts found, as recorded; nothing found in $nc corpus modules; all $no owed repros found; --core-refuse refuses an owed repro and passes a clean one"
fi
