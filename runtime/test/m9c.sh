#!/bin/sh
# This gate tests m9c: the compiler as a PROGRAM, not a library.
#
# It builds m9c from the generated toolchain, then has it compile a
# handful of modules, including Gen, which generates code, and M9c
# itself.  It compares every byte against runtime/gen, which the FPC
# host produced.  gendiff already proves the M9 generator agrees with
# the oracle.  This gate proves the same thing end to end, through
# argument handling, file reading, and file writing, in a process
# with no FPC in it.
set -e
cd "$(dirname "$0")"
C=../../corpus
G=../gen
OUT=/tmp/m9c-out

# runtime/gen is BOTH the source m9c is built from and the reference
# every byte is compared against.  So this gate must produce it rather
# than find whatever an earlier run left behind.  A stale gen reports
# DIVERGES against agreeing generators (that is how this was noticed,
# after Gen.m9 gained a case).  A stale gen consistent with a stale
# m9c built from it reports agreement that is not there.  bootstrap.sh
# had the same hole.  lib/gen.sh produces runtime/gen (or proves by
# its stamp that it is what the generator writes from these sources).
. ./lib/gen.sh

M9CNEW=$(mktemp -d ./m9cnew.XXXXXX)
gcc -std=c11 -Wall -Wextra -Werror -Wno-unused-label -Wno-unused-parameter \
    -iquote .. -iquote ../gen ../m9rt.c $COMPILERC -o "$M9CNEW/m9c"
# Replace m9c only when it differs.  So a gate in another lane running
# m9c keeps its file, and --run's cache keeps its entries; that cache's
# key holds m9c's mtime.
if cmp -s "$M9CNEW/m9c" m9c; then rm -r "$M9CNEW"; else mv -f "$M9CNEW/m9c" m9c; rmdir "$M9CNEW"; fi

M9C=$(pwd)/m9c
GEN=$(cd "$G" && pwd)
SRC=$(cd "$C" && pwd)
rm -rf "$OUT"; mkdir -p "$OUT"

check () {                      # check MODULE [DEP ...]
  m=$1; shift
  deps=""
  for d in "$@"; do deps="$deps $SRC/$d.m9"; done
  ( cd "$OUT" && "$M9C" "$SRC/$m.m9" $deps )
  cmp "$OUT/$m.h" "$GEN/$m.h" || { echo "DIVERGES: $m.h"; exit 1; }
  cmp "$OUT/$m.c" "$GEN/$m.c" || { echo "DIVERGES: $m.c"; exit 1; }
}

check DynStr
check Dict Text
check Json DynStr Text
check Lex DynStr Text
check Parse Ast Lex Text
check Gen Ast DynStr Text
check Core DynStr Text
check Sem Ast Core DynStr Print Text
check Io DynStr
check M9c Io Ast Parse Gen Sem DynStr Doc Review Lex M9f System Text Explain ExplainTab

# Usage and exit status are part of the tool, so they are checked too.
# A request for help SUCCEEDS.  The usage you get because you gave no
# arguments FAILS.  Scripts that conflate the two end up parsing
# output instead of reading status.
if ./m9c >/dev/null 2>&1; then echo "FAIL: no-args should exit 1"; exit 1; fi
if ./m9c /nonexistent.m9 >/dev/null 2>&1; then
  echo "FAIL: missing file should exit 1"; exit 1
fi
for h in --help -h -\? --usage; do
  ./m9c "$h" >/dev/null 2>&1 || { echo "FAIL: $h should exit 0"; exit 1; }
done
./m9c --help | grep -q 'checks are semantics' ||
  { echo "FAIL: --help text missing"; exit 1; }

echo "m9c: 9 modules compiled by M9 itself, byte-identical to the oracle"

# THE FLAGLESS LINK OF A PROGRAM THAT MAKES AN Http REQUEST.  Http
# binds the TLS shim from every request path, plain http included, and
# the supplied line named neither tlsshim.c nor OpenSSL.  A loopback
# POST failed on four undefined tls_* against the installed 0.11.0
# package and this tree alike (2026-09-28).  The m9c of that day shows
# the check able to fail.  M9RUNTIME names the runtime because the
# work directory is not a source tree.  Nothing comes after --, so the
# line is the one a first-time user types.
LINK=/tmp/m9c-link
RT=$(cd .. && pwd)
rm -rf "$LINK"; mkdir -p "$LINK"
cp HttpPing.m9 "$LINK/"
( cd "$LINK" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -v -o httpping HttpPing.m9 2>"$LINK/cc.txt" ) || {
  echo "FAIL: a program that makes an Http request did not build flagless:"
  tail -12 "$LINK/cc.txt"; exit 1; }
grep -q 'tlsshim.c' "$LINK/cc.txt" && grep -q -- '-lssl' "$LINK/cc.txt" || {
  echo "FAIL: the supplied line names neither the TLS shim nor OpenSSL"; cat "$LINK/cc.txt"; exit 1; }
out=$("$LINK/httpping" 2>/dev/null)
[ "$out" = "linked: the loopback port refused, as expected" ] || {
  echo "FAIL: httpping printed '$out'"; exit 1; }
echo "m9c: a plain-http request program links flagless (tlsshim + OpenSSL supplied)"

# --cflag ADDS TO THE SUPPLIED LINE (2026-12-30, M9 Studio's request:
# `-- -O2' took the whole line over and m9rt.h was not found).  The
# words come after m9c's own, so an -O3 wins over the supplied -O2, and
# --make passes them on to each module it rebuilds.  A word that cc
# refuses shows the words reach cc.  With --, --check or --run, and
# without a value, it is refused by name.
CF=$(mktemp -d "${TMPDIR:-/tmp}/m9gate.XXXXXX")
cp runfix/RunHelper.m9 runfix/RunEcho.m9 "$CF/"
( cd "$CF" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -v -c --cflag -O3 --cflag -DM9CFLAG=7 RunEcho.m9 2>"$CF/v.txt" ) || {
  echo "FAIL: --make -c --cflag did not build"; tail -8 "$CF/v.txt"; exit 1; }
grep -q -- ' -O2 .* -O3 -DM9CFLAG=7 RunEcho.c' "$CF/v.txt" || {
  echo "FAIL: --cflag words are not after the supplied flags"; cat "$CF/v.txt"; exit 1; }
grep -q -- '--cflag -O3 --cflag -DM9CFLAG=7 ./RunHelper.m9' "$CF/v.txt" || {
  echo "FAIL: --make did not pass --cflag on to the dependency"; cat "$CF/v.txt"; exit 1; }
if ( cd "$CF" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" -c --cflag -include --cflag m9nosuch.h RunEcho.m9 >"$CF/bad.txt" 2>&1 ); then
  echo "FAIL: a --cflag the C compiler refuses did not fail the build"; exit 1
fi
grep -q 'm9nosuch.h' "$CF/bad.txt" || { echo "FAIL: the refused --cflag did not reach cc"; cat "$CF/bad.txt"; exit 1; }
for bad in "-c --cflag -O3 RunEcho.m9 -- -O2" "--check --cflag -O3 RunEcho.m9" "--cflag -O3 --run RunEcho.m9" "-c RunEcho.m9 --cflag"; do
  # shellcheck disable=SC2086
  if ( cd "$CF" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" $bad >"$CF/r.txt" 2>&1 ); then
    echo "FAIL: m9c $bad was accepted"; exit 1
  fi
  grep -q -e '--cflag' -e '--run builds' "$CF/r.txt" || { echo "FAIL: m9c $bad was not refused by name"; cat "$CF/r.txt"; exit 1; }
done
rm -rf "$CF"
echo "m9c: --cflag adds after the supplied flags, passes through --make, and is refused where it means nothing"

# A FOR "C" UNIT REACHED ONLY THROUGH ANOTHER MODULE'S IMPLEMENTATION
# (2026-10-10).  Its LINK words go on the line only when the libraries
# they name are on this machine.  linkfar/FarLib binds m9nosuchlib,
# which is on none.  FarUse reaches it only through FarMid (the
# Frame-and-NetCDF shape), so it links, and -v says the unit was left
# out.  FarDirect imports FarLib itself and must FAIL naming the
# library.  NbUse reaches Parquet (and libzstd, which is everywhere)
# only through NbCells and must have zstd on its line.  Every gate
# machine has netCDF, so this is the only check of the case where a
# library is missing.
FAR=/tmp/m9c-linkfar
rm -rf "$FAR"; mkdir -p "$FAR"
cp linkfar/*.m9 "$FAR/"
( cd "$FAR" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -v -o faruse FarUse.m9 2>"$FAR/use.txt" ) || {
  echo "FAIL: a program reaching a missing library through an implementation does not link"
  tail -12 "$FAR/use.txt"; exit 1; }
grep -q 'm9nosuchlib' "$FAR/use.txt" && {
  echo "FAIL: the missing library went on the line"; grep m9nosuchlib "$FAR/use.txt"; exit 1; }
grep -q "^m9c: not linking what cfar names" "$FAR/use.txt" || {
  echo "FAIL: -v did not say the unit was left out"; cat "$FAR/use.txt"; exit 1; }
[ "$("$FAR/faruse")" = "far 84" ] || { echo "FAIL: faruse printed the wrong thing"; exit 1; }
if ( cd "$FAR" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -o fardirect FarDirect.m9 >"$FAR/direct.txt" 2>&1 ); then
  echo "FAIL: a program importing the unit itself linked without its library"; exit 1
fi
grep -q 'm9nosuchlib' "$FAR/direct.txt" || {
  echo "FAIL: the direct import's failure does not name the library"; tail -8 "$FAR/direct.txt"; exit 1; }
( cd "$FAR" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -v -o nbuse NbUse.m9 2>"$FAR/nb.txt" ) || {
  echo "FAIL: a program reaching Parquet through NbCells does not link"; tail -12 "$FAR/nb.txt"; exit 1; }
grep -q 'zstd' "$FAR/nb.txt" || {
  echo "FAIL: libzstd is not on the line of a program reaching Parquet through NbCells"; exit 1; }
rm -rf "$FAR"
echo "m9c: a unit reached through an implementation links its library when it is there, and only then"

# AN ARRAY TYPE EXPORTED WITH A CONST COUNT (2026-10-29).  An importer
# read BndDef's `Vec = ARRAY N OF F64' with N looked up among ITS OWN
# constants.  With none, the generator said `array count form
# unsupported'.  With one of the same name, Vec silently had the
# importer's length.  The checker spelled the same type `ARRAY N' read
# whole and `ARRAY BndDef.N' through a record's field, and refused
# the assignment of one to the other.  And a count over CONST names,
# ARRAY 2 * N, was refused even at home.  BndUse holds every exported
# form beside a CONST N of its own.  The checker, not the C compiler,
# must refuse BndClash/BndClash2.
BND=/tmp/m9c-arrbound
rm -rf "$BND"; mkdir -p "$BND"
cp arrbound/*.m9 "$BND/"
for p in BndUse BndHome; do
  ( cd "$BND" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -o "$p" "$p.m9" >"$BND/$p.txt" 2>&1 ) || {
    echo "FAIL: $p does not build"; tail -8 "$BND/$p.txt"; exit 1; }
done
[ "$("$BND/BndUse")" = "6.0 32 70 32 6.0 2.5 6.0
4 4 3 8 3 9 4 5 15 10 99 10" ] || { echo "FAIL: BndUse printed the wrong thing"; "$BND/BndUse"; exit 1; }
[ "$("$BND/BndHome")" = "8 70 13 12" ] || { echo "FAIL: BndHome printed the wrong thing"; "$BND/BndHome"; exit 1; }
for p in BndClash BndClash2; do
  if ( cd "$BND" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -o "$p" "$p.m9" >"$BND/$p.txt" 2>&1 ); then
    echo "FAIL: $p built: an importer's ARRAY N taken for BndDef's"; exit 1
  fi
  # The message gives counts by value since 2026-10-30 (report M8):
  # BndDef's 4 against this 9.
  grep -q "body: cannot assign ARRAY \(4 OF F64 to ARRAY 9\|8 OF I32 to ARRAY 18\) OF" "$BND/$p.txt" || {
    echo "FAIL: $p was not refused by the checker naming both counts"; cat "$BND/$p.txt"; exit 1; }
done
# ONE VALUE, ONE TYPE (2026-10-30, a port's report M8): ARRAY N with N
# = 3, ARRAY 3 and ARRAY 2 + 1 are one type.  The checker compared the
# counts as written, and refused ARRAY N where ARRAY 3 was expected.
( cd "$BND" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -o BndShape BndShape.m9 >"$BND/shape.txt" 2>&1 ) || {
  echo "FAIL: BndShape does not build"; tail -8 "$BND/shape.txt"; exit 1; }
[ "$("$BND/BndShape")" = "6.0 6.0 6.0" ] || { echo "FAIL: BndShape printed the wrong thing"; "$BND/BndShape"; exit 1; }
# A generator error in an imported declaration names the EXPORTER's
# file (Gen.ErrModAt); it said BndZeroUse.m9:9 until 2026-10-29.  When
# m9c compiles BndZero itself, the checker refuses the count (decision
# 78).  When it compiles only the importer, the definition's
# declarations are not checked again, and the generator meets it.
( cd "$BND" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" BndZeroUse.m9 >"$BND/zero.txt" 2>&1 ) &&
  { echo "FAIL: BndZeroUse generated: a count dividing by a CONST of 0"; exit 1; }
grep -q "BndZero\.m9:9: gen: array count form unsupported yet" "$BND/zero.txt" &&
  ! grep -q "BndZeroUse\.m9:9:" "$BND/zero.txt" || {
  echo "FAIL: the generator error in BndZero was not named BndZero.m9:9"; cat "$BND/zero.txt"; exit 1; }
( cd "$BND" && M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --check BndZero.m9 >"$BND/zero2.txt" 2>&1 ) &&
  { echo "FAIL: BndZero accepted: a count dividing by a CONST of 0"; exit 1; }
grep -q "BndZero\.m9:9:[0-9]*: .*count has no value: N DIV Z" "$BND/zero2.txt" || {
  echo "FAIL: BndZero not refused for its count"; cat "$BND/zero2.txt"; exit 1; }
rm -rf "$BND"
echo "m9c: an exported array's CONST count is the exporter's, read whole, through a field, in an expression"

# This is the point of connecting Sem: a compiler that translates what
# it knows to be wrong is a translator.  A program with a semantic
# error must produce diagnostics on stderr, NO output files, and exit
# 1.
BAD=/tmp/m9c-bad
rm -rf "$BAD"; mkdir -p "$BAD"
printf 'MODULE bad ;\nVAR x : F64 ; i : I64 ;\nBEGIN\n  i := I64 (x)\nEND bad.\n' \
  > "$BAD/bad.m9"
( cd "$BAD" && "$M9C" bad.m9 >/dev/null 2>"$BAD/err.txt" ) && \
  { echo "FAIL: m9c accepted a program the checker rejects"; exit 1; }
grep -q 'unhandled RAISES ValueRange from I64 conversion' "$BAD/err.txt" || \
  { echo "FAIL: m9c did not report the diagnostic"; exit 1; }
[ -f "$BAD/bad.c" ] && { echo "FAIL: m9c emitted C for a rejected program"; exit 1; }
echo "m9c: rejects what the checker rejects, and emits nothing"

# -c / -o / --keep-c: the C is the OUTPUT until a C compiler has been
# run over it, and a BY-PRODUCT afterwards.  This checks not that cc
# works but that m9c is honest about what it leaves on disk.  With a
# flag that quietly keeps or drops files, build scripts start
# describing something other than what happened.
RT=$(cd .. && pwd)
BLD=/tmp/m9c-build
rm -rf "$BLD"; mkdir -p "$BLD"
cd "$BLD"

"$M9C" -c "$SRC/DynStr.m9" -- -iquote "$RT" -iquote .
[ -f DynStr.o ] || { echo "FAIL: -c produced no object"; exit 1; }
[ -f DynStr.c ] && { echo "FAIL: -c left the C behind"; exit 1; }
# The header is the module's INTERFACE, not a by-product.  The next
# module's generated C includes it, so -c must keep it.
[ -f DynStr.h ] || { echo "FAIL: -c removed the header"; exit 1; }

"$M9C" -c --keep-c "$SRC/Io.m9" "$SRC/DynStr.m9" -- -iquote "$RT" -iquote .
[ -f Io.c ] || { echo "FAIL: --keep-c did not keep the C"; exit 1; }
[ -f Io.o ] || { echo "FAIL: --keep-c skipped the compile"; exit 1; }

# m9c names a NAME.h beside the source that is not the one just
# written to --out-dir (a C driver there would include the stale one,
# 2026-09-15).  It does not name a copy identical to it.
rm -rf staleh && mkdir -p staleh/src staleh/out
cp "$SRC/Hello.m9" staleh/src/
printf '/* an old header */\n' > staleh/src/Hello.h
M9LIBRARY="$SRC" "$M9C" --out-dir staleh/out staleh/src/Hello.m9 > staleh/said.txt 2>&1 ||
  { echo "FAIL: Hello did not generate"; cat staleh/said.txt; exit 1; }
grep -q 'staleh/src/Hello.h is not the header just written' staleh/said.txt ||
  { echo "FAIL: a stale Hello.h beside the source was not said:"; cat staleh/said.txt; exit 1; }
cp staleh/out/Hello.h staleh/src/Hello.h
M9LIBRARY="$SRC" "$M9C" --out-dir staleh/out staleh/src/Hello.m9 > staleh/said2.txt 2>&1
if grep -q 'is not the header' staleh/said2.txt; then
  echo "FAIL: an identical Hello.h beside the source was called stale"; exit 1
fi
rm -rf staleh
# Link a whole program, with no make and no build script in sight.
"$M9C" -o hello "$SRC/Hello.m9" "$SRC/Io.m9" "$SRC/DynStr.m9" \
       -- -iquote "$RT" -iquote . "$RT/m9rt.c" Io.o DynStr.o
[ -f hello ] || { echo "FAIL: -o produced no executable"; exit 1; }
# -o leaves nothing downstream, so the header goes too.
if [ -f Hello.c ] || [ -f Hello.h ]; then
  echo "FAIL: -o left C behind"; exit 1
fi
[ "$(./hello)" = "hello, world
1" ] || { echo "FAIL: the linked program printed the wrong thing"; exit 1; }
[ "$(./hello Ada)" = "hello, Ada
1" ] || { echo "FAIL: arguments did not reach the linked program"; exit 1; }

# A MODULE BODY IS INITIALISATION, AND IT RUNS.  InitState sets its
# sum to 42 in its implementation body.  Before 2026-09-15 that body
# was accepted and silently never emitted, so an importer read zero.
# InitMain prints InitState.Total (), which must be 42, not 0.
M9RUNTIME="$RT" "$M9C" --make -o initmain "$RT/test/InitMain.m9" \
    -I "$RT/test" -I "$SRC"
[ "$(./initmain)" = "42" ] \
  || { echo "FAIL: an implementation-module body did not run (init dropped)"; exit 1; }

# AN OBJECT OLDER THAN THE COMPILER IS STALE (2026-10-08).  A build
# directory from before a generator change kept a stale .h/.o and
# failed on `implicit declaration of Mod_m9init' (2026-09-15).  An
# unchanged tree makes nothing twice.  The same tree under a FRESH
# COPY of the compiler (a newer binary, an upgrade) makes it again.
rm -rf stale && mkdir stale && ( cd stale &&
  M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -c -v "$SRC/Hello.m9" > first.txt 2>&1 &&
  M9LIBRARY="$SRC" M9RUNTIME="$RT" "$M9C" --make -c -v "$SRC/Hello.m9" > second.txt 2>&1 &&
  sleep 1 && cp "$M9C" ./m9c-newer &&
  M9LIBRARY="$SRC" M9RUNTIME="$RT" ./m9c-newer --make -c -v "$SRC/Hello.m9" > third.txt 2>&1 ) ||
  { echo "FAIL: the staleness build did not run"; exit 1; }
grep -q 'make Io' stale/first.txt || { echo "FAIL: the first --make did not make Io"; exit 1; }
grep -q 'make Io' stale/second.txt && { echo "FAIL: an unchanged tree was made twice"; exit 1; }
grep -q 'make Io' stale/third.txt || { echo "FAIL: a newer compiler binary did not make the objects again"; exit 1; }
# A HEADER IS A PRODUCT TOO (2026-10-09).  A build directory whose
# generated headers were deleted but whose objects stayed regenerated
# only the stale module and failed on a fresh one's missing DynStr.h.
( cd stale && rm -f Io.h &&
  M9LIBRARY="$SRC" M9RUNTIME="$RT" ./m9c-newer --make -c -v "$SRC/Hello.m9" > fourth.txt 2>&1 ) ||
  { echo "FAIL: the missing-header build did not run"; exit 1; }
grep -q 'make Io' stale/fourth.txt || { echo "FAIL: a missing generated header did not make its module again"; exit 1; }
[ -f stale/Io.h ] || { echo "FAIL: the header was not written back"; exit 1; }
# --dev BUILDS AT -O0 WITHOUT -flto, AND A MODE SWITCH REBUILDS
# (2026-12-18).  The objects above were built without --dev.  A --dev
# build must make them again, and a build without --dev after it must
# make them again too: a -O0 object kept in a benchmark's build makes
# it slow, and nothing says so.
( cd stale &&
  M9LIBRARY="$SRC" M9RUNTIME="$RT" ./m9c-newer --dev --make -c -v "$SRC/Hello.m9" > dev1.txt 2>&1 &&
  { [ ! -f Io.o.dev ] || touch devstamp.seen ; } &&
  M9LIBRARY="$SRC" M9RUNTIME="$RT" ./m9c-newer --dev --make -c -v "$SRC/Hello.m9" > dev2.txt 2>&1 &&
  M9LIBRARY="$SRC" M9RUNTIME="$RT" ./m9c-newer --make -c -v "$SRC/Hello.m9" > dev3.txt 2>&1 ) ||
  { echo "FAIL: the --dev builds did not run"; exit 1; }
grep -q 'make Io' stale/dev1.txt || { echo "FAIL: --dev did not make an -O2 object again"; exit 1; }
grep -q -- ' -O0 .* Hello.c ' stale/dev1.txt || { echo "FAIL: --dev did not compile at -O0:"; cat stale/dev1.txt; exit 1; }
grep -q -- '-flto' stale/dev1.txt && { echo "FAIL: --dev compiled with -flto"; exit 1; }
[ -f stale/devstamp.seen ] || { echo "FAIL: a dependency was not built by --dev"; exit 1; }
grep -q 'make Io' stale/dev2.txt && { echo "FAIL: an unchanged --dev tree was made twice"; exit 1; }
grep -q 'make Io' stale/dev3.txt || { echo "FAIL: a build without --dev kept the -O0 objects"; exit 1; }
[ -f stale/Io.o.dev ] && { echo "FAIL: the --dev stamp outlived an -O2 build"; exit 1; }
echo "m9c: --dev builds at -O0 without -flto, and a switch of mode makes the objects again"
# A --dev LINK TAKES THE RUNTIME'S CACHED OBJECTS (2026-12-19).  A link
# from a source tree compiled m9rt.c and the shims every time.  Under
# --dev the objects come from the cache (M9CACHE, here the gate's own
# folder), compiled once.  A link without --dev still compiles the
# sources, so the -flto link can inline the runtime.
( cd stale &&
  M9CACHE="$BLD/stale/cache" M9LIBRARY="$SRC" M9RUNTIME="$RT" ./m9c-newer --dev --make -v -o hello "$SRC/Hello.m9" > devlink.txt 2>&1 &&
  ./hello > devhello.txt &&
  M9CACHE="$BLD/stale/cache" M9LIBRARY="$SRC" M9RUNTIME="$RT" ./m9c-newer --make -v -o hello "$SRC/Hello.m9" > rellink.txt 2>&1 ) ||
  { echo "FAIL: the --dev link did not run"; cat stale/devlink.txt; exit 1; }
grep -q -- "stale/cache/rt-[^ ]*/m9rt\.o" stale/devlink.txt ||
  { echo "FAIL: a --dev link did not take the cached runtime objects:"; grep -- '-o hello' stale/devlink.txt; exit 1; }
grep -- ' -O0 .*-o hello' stale/devlink.txt | grep -q 'm9rt\.c' &&
  { echo "FAIL: a --dev link compiled m9rt.c"; exit 1; }
grep -- ' -O2 .*-o hello' stale/rellink.txt | grep -q 'm9rt\.c' ||
  { echo "FAIL: a link without --dev did not compile m9rt.c"; exit 1; }
[ -s stale/devhello.txt ] || { echo "FAIL: the --dev hello printed nothing"; exit 1; }
[ -z "$(ls stale/cache/tmp 2>/dev/null)" ] || { echo "FAIL: the --dev link left its scratch folder"; exit 1; }
echo "m9c: a --dev link takes the runtime's cached objects; a link without it compiles the sources"

# A C compiler that fails must fail m9c, and must not be reported as
# success just because the M9 half went fine.
if "$M9C" -c "$SRC/DynStr.m9" -- -iquote . -DM9_NO_SUCH 2>/dev/null; then
  echo "FAIL: cc errors did not fail m9c"; exit 1
fi

# -g adds debug information and changes NOTHING else.  Both halves are
# checked.  An assumption gets the plain half wrong: that a plain
# build has none.  The objects are not stripped, so symbols are there,
# and it is easy to believe the line tables are too.
# Set $M9RUNTIME so the flagless commands below can find m9rt.h.  The
# section above deliberately spells every path out after --, and -g
# has to be tested WITHOUT --, because -- turns it off.
export M9RUNTIME="$RT"
export M9LIBRARY="$SRC"

# CHECKED ON THE PROGRAM, NOT THE OBJECT, for the reason --pic already
# taught.  m9c compiles with -flto, so a -c object holds intermediate
# code (26 .gnu.lto_* sections and no .debug_info at all).  The DWARF
# is produced when the program is LINKED.  An assertion of .debug_info
# on the object asserts the wrong artifact, and so this test failed
# the first time it ran.
if command -v readelf >/dev/null 2>&1; then
  rm -f DynStr.o DynStr.c Io.o Io.c hello hellog Hello.c Hello.h
  "$M9C" -c "$SRC/DynStr.m9"
  "$M9C" -c "$SRC/Io.m9"
  "$M9C" -o hello "$SRC/Hello.m9"
  [ "$(readelf -S hello | grep -c debug_info)" = 0 ] ||
    { echo "FAIL: a plain build carries debug information"; exit 1; }

  rm -f DynStr.o DynStr.c Io.o Io.c
  "$M9C" -g -c "$SRC/DynStr.m9"
  # -g implies --keep-c, and must: the debug information NAMES this
  # file.
  [ -f DynStr.c ] ||
    { echo "FAIL: -g did not keep the C its debug info names"; exit 1; }
  "$M9C" -g -c "$SRC/Io.m9"
  "$M9C" -g -o hellog "$SRC/Hello.m9"
  [ "$(readelf -S hellog | grep -c debug_info)" != 0 ] ||
    { echo "FAIL: -g produced no debug information"; exit 1; }
  readelf --debug-dump=info hellog | grep -q 'Hello\.c' ||
    { echo "FAIL: the debug information does not name the generated C"; exit 1; }
  # It is still the same program.
  [ "$(./hellog M9)" = "hello, M9
1" ] || { echo "FAIL: -g changed the program"; exit 1; }
fi

# -g is an OPTION, not a source file.  ScanArgs and SourceAt keep two
# independent lists of the option spellings, and nothing checks that
# they agree.  So a flag added to one and not the other becomes a file
# name, and this asserts against that.
rm -f DynStr.o DynStr.c
"$M9C" -g -c "$SRC/DynStr.m9" 2>/tmp/m9c-g.txt
grep -q 'cannot find' /tmp/m9c-g.txt &&
  { echo "FAIL: -g was taken for a source file"; exit 1; }

# It is off unless asked for, and off again after --.
"$M9C" -v -g -c "$SRC/DynStr.m9" 2>/tmp/m9c-g.txt
[ "$(sed -n 's/.*\( -g\).*/x/p' /tmp/m9c-g.txt | wc -l)" = 1 ] ||
  { echo "FAIL: -g not on the compiler line exactly once"; exit 1; }
"$M9C" -v -c "$SRC/DynStr.m9" 2>/tmp/m9c-nog.txt
grep -q -- ' -g' /tmp/m9c-nog.txt &&
  { echo "FAIL: -g appeared without being asked for"; exit 1; }
"$M9C" -v -g -c "$SRC/DynStr.m9" -- -c -O2 -iquote "$RT" -iquote . 2>/tmp/m9c-gd.txt
grep -q -- ' -g' /tmp/m9c-gd.txt &&
  { echo "FAIL: -- did not turn -g off with the other defaults"; exit 1; }

echo "m9c: -g adds debug information, keeps the C it names, and"
echo "     changes nothing else"

echo "m9c: -c, -o and --keep-c leave exactly what they say they leave"

# The search path: IMPORT names a module, and m9c translates that to
# a file so the caller does not have to.  Everything above named its
# dependencies explicitly and still produced oracle-identical bytes.
# This part names NOTHING and must produce the same program.
PATHT=/tmp/m9c-path
rm -rf "$PATHT"; mkdir -p "$PATHT"; cd "$PATHT"

# With no -I, no $M9LIBRARY and no deps, the main file's own directory
# is on the path, because a module's neighbours are almost always its
# imports.
"$M9C" -c "$SRC/DynStr.m9" -- -iquote "$RT" -iquote .
"$M9C" -c "$SRC/Io.m9"     -- -iquote "$RT" -iquote .
"$M9C" -o hello "$SRC/Hello.m9" \
       -- -iquote "$RT" -iquote . "$RT/m9rt.c" Io.o DynStr.o
[ "$(./hello M9)" = "hello, M9
1" ] || { echo "FAIL: resolved-import build behaves differently"; exit 1; }

# Test $M9LIBRARY, and the argument as a MODULE rather than a path.
rm -rf "$PATHT/lib"; mkdir -p "$PATHT/lib"; cd "$PATHT/lib"
M9LIBRARY="$SRC" "$M9C" -c DynStr -- -iquote "$RT" -iquote .
[ -f DynStr.o ] || { echo "FAIL: \$M9LIBRARY did not resolve"; exit 1; }
# Text first: Json imports it since STR is the UTF-8 type (2026-10-31).
"$M9C" "-I$SRC" -c Text -- -iquote "$RT" -iquote .
[ -f Text.o ] || { echo "FAIL: -IDIR joined did not resolve"; exit 1; }
"$M9C" -I "$SRC" -c Json -- -iquote "$RT" -iquote .
[ -f Json.o ] || { echo "FAIL: -I did not resolve"; exit 1; }

# A module that cannot be found is fatal BEFORE generation.  Without
# its source everything downstream is guesswork, and the fourteen
# generator errors this produced the first time were one problem said
# fourteen times.  Every missing module is still named: errors are
# values, and a list of them beats the first one.
#
# The imports are named so that nothing can satisfy them.  The search
# path ends at /usr/lib/m9.  So a test that hid the real Io and DynStr
# would pass on a developer's machine and fail on one with the package
# installed, and that is exactly what happened the first time this ran.
rm -rf "$PATHT/only"; mkdir -p "$PATHT/only"; cd "$PATHT"
cat > only/Orphan.m9 <<'M9'
MODULE Orphan ;
IMPORT NoSuchModuleAnywhere ;
IMPORT NorThisOne ;
BEGIN
END Orphan.
M9
if "$M9C" -I only Orphan 2>"$PATHT/miss.txt"; then
  echo "FAIL: unresolved imports should exit 1"; exit 1
fi
grep -q 'cannot find module NoSuchModuleAnywhere' "$PATHT/miss.txt" || {
  echo "FAIL: missing module not named"; exit 1; }
grep -q 'cannot find module NorThisOne' "$PATHT/miss.txt" || {
  echo "FAIL: only the first missing module was named"; exit 1; }
if [ -f Orphan.c ]; then echo "FAIL: emitted C despite a missing module"; exit 1; fi

echo "m9c: imports resolve through -I, \$M9LIBRARY and the source dir"

# ---- the flags nobody should have to type ----
#
# Every command above named every include path and every object after
# --, which is four flags of which three were the same every time.
# This checks that with nothing after --, m9c supplies them by
# LOOKING.  It also checks that the program it builds is the same
# program, byte for byte the same behaviour as the spelled-out one.
DEF=/tmp/m9c-default
rm -rf "$DEF"; mkdir -p "$DEF"; cd "$DEF"

# A source tree needs $M9RUNTIME.  This runs in a scratch directory, so
# neither runtime/ nor ../runtime/ is the runtime.  /usr/include/m9 is
# the INSTALLED answer, and a source tree must not depend on its being
# present or absent.
export M9RUNTIME="$RT"
export M9LIBRARY="$SRC"

"$M9C" -c DynStr
"$M9C" -c Io
"$M9C" -v -o hello Hello 2>verbose.txt
[ "$(./hello M9)" = "hello, M9
1" ] || { echo "FAIL: the default build produced a different program"; exit 1; }

# -v prints the command, the only way to check WHAT was supplied
# rather than merely that something linked.
grep -q -- "-iquote $RT" verbose.txt ||
  { echo "FAIL: the runtime include path was not supplied"; exit 1; }
grep -q -- '-iquote \.' verbose.txt ||
  { echo "FAIL: the working directory was not on the include path"; exit 1; }
for o in DynStr.o Io.o; do
  grep -q "$o" verbose.txt ||
    { echo "FAIL: $o, in the import closure, was not linked"; exit 1; }
done
grep -q 'm9rt.c' verbose.txt ||
  { echo "FAIL: the runtime was not linked"; exit 1; }
grep -q -- '-lm' verbose.txt || { echo "FAIL: -lm was not supplied"; exit 1; }
# The module being compiled is not one of its own dependencies.
grep -q ' Hello.o' verbose.txt &&
  { echo "FAIL: m9c tried to link the object it is producing"; exit 1; }

# A missing object is NAMED, with the command that makes it.  The
# alternative is the C linker explaining our omission in its own
# vocabulary ("undefined reference to DynStr_New").
rm -f DynStr.o hello
if "$M9C" -o hello Hello 2>miss.txt; then
  echo "FAIL: a missing object should fail the link"; exit 1
fi
grep -q 'DynStr.o is missing' miss.txt ||
  { echo "FAIL: the missing object was not named"; exit 1; }
grep -q 'm9c -c DynStr' miss.txt ||
  { echo "FAIL: the command that makes it was not given"; exit 1; }
# It is refused BEFORE cc runs, so nothing half-built appears.
[ -f hello ] && { echo "FAIL: a program was linked anyway"; exit 1; }

# -- turns every one of these off.  The same link, with the caller's
# own line, must fail for want of the objects m9c would have added.
# A default that survives underneath a flag someone chose is worse
# than no default at all.
"$M9C" -c DynStr
if "$M9C" -o hello Hello -- -iquote "$RT" -iquote . 2>/dev/null; then
  echo "FAIL: -- did not turn the defaults off"; exit 1
fi

# $M9RUNTIME pointing at the wrong directory is answered by the
# compiler that read the variable, not by cc failing over a missing
# include three steps later.  Only the diagnostic is asserted.  The
# search's next step depends on whether this machine has the package
# installed, and a test that cared would pass on a developer's machine
# and fail on a user's.
mkdir -p "$DEF/nort"; cd "$DEF/nort"
M9RUNTIME=/nonexistent "$M9C" -c DynStr 2>nort.txt || true
grep -q 'M9RUNTIME' nort.txt ||
  { echo 'FAIL: a wrong $M9RUNTIME was not reported'; exit 1; }
cd "$DEF"

echo "m9c: with nothing after --, the include paths, the closure's"
echo "     objects and the runtime are found rather than typed"

# ---- the closure as a LIBRARY: --ar, --so, --pic ----
#
# "Distribute the compiler without sources" is the ask, so that is
# what is checked.  Build the compiler's whole import closure and
# archive it.  Then LINK AND RUN A COMPILER out of the archive alone, in
# a directory with no .m9 in it, and require the C it emits to be
# byte-identical to the oracle's.  A library that produces different
# bytes from the program built the same afternoon is not the same
# compiler however well it links.
LIB=/tmp/m9c-lib
rm -rf "$LIB"; mkdir -p "$LIB"; cd "$LIB"
export M9RUNTIME="$RT"
export M9LIBRARY="$SRC"

for m in DynStr Text Io System Lex M9f Ast Parse Print Core Sem Gen Doc Review ExplainTab Explain; do "$M9C" -c $m; done
"$M9C" -v --ar libm9.a M9c 2>ar.txt
[ -f libm9.a ] || { echo "FAIL: --ar produced no archive"; exit 1; }
# The members are the closure m9c just resolved, and its own object.
for o in M9c.o DynStr.o Io.o System.o Lex.o M9f.o Ast.o Parse.o Print.o Core.o Sem.o Gen.o Doc.o Review.o; do
  ar t libm9.a | grep -qx "$o" ||
    { echo "FAIL: $o is not in the archive"; exit 1; }
done
# The runtime is NOT in it.  It is its own deliverable, and that rule
# exists to prevent two copies of m9rt in one link.
ar t libm9.a | grep -q 'm9rt' &&
  { echo "FAIL: the runtime was buried in the archive"; exit 1; }
# The headers are the other half of the deliverable.
for h in M9c.h DynStr.h Sem.h Gen.h; do
  [ -f "$h" ] || { echo "FAIL: --ar did not keep $h"; exit 1; }
done

mkdir -p fromlib && cd fromlib
gcc -std=c11 -O2 -iquote "$RT" -iquote .. "$RT/m9rt.c" ../libm9.a -lm \
    -o m9c-from-lib 2>/dev/null
[ -f m9c-from-lib ] || { echo "FAIL: the archive would not link"; exit 1; }
./m9c-from-lib "$SRC/Json.m9" || { echo "FAIL: the library compiler failed"; exit 1; }
cmp Json.c "$GEN/Json.c" ||
  { echo "DIVERGES: a compiler built from the archive emits different C"; exit 1; }
cmp Json.h "$GEN/Json.h" ||
  { echo "DIVERGES: a compiler built from the archive emits a different header"; exit 1; }
cd "$LIB"

# --so.  BOTH halves of the -fPIC story are checked, because an
# assumption got the working one wrong.  This was written believing
# every member of a shared object must be built -fPIC, and that is
# only half true.  m9c compiles with -flto, so a -c object is
# LTO IR and the code generation happens at LINK time, where -shared
# asks for position-independent code and gets it.  So the closure
# built above with a plain `m9c -c` goes into a .so and WORKS.
#
# The callable half uses Json rather than M9c.  A shared object
# carrying main() links, but a LIBRARY is the thing worth proving, so
# a C program calls into it.
SO=/tmp/m9c-so
rm -rf "$SO"; mkdir -p "$SO"; cd "$SO"
"$M9C" -c DynStr                    # NO --pic, on purpose
"$M9C" -c Text                      # Json imports it since the switch
"$M9C" --so libm9json.so Json
[ -f libm9json.so ] || { echo "FAIL: --so produced no shared object"; exit 1; }
cat > use.c <<'USE'
#include <stdio.h>
#include <string.h>
#include "Json.h"
/* A STR is UTF-8 octets since the switch (2026-10-31). */
static m9_sl_UTF8 S (const char *s)
{ return (m9_sl_UTF8){ (uint8_t *) s, (int64_t) strlen (s) }; }
int main (void)
{
  m9_state e = {0};   /* no frame: Parse builds in HEAP for a C caller */
  Json_Node *root = Json_Parse (S ("{\"a\":[1,2,{\"b\":true}]}"), &e);
  Json_Node *a = Json_Field (root, S ("a"), &e);
  Json_Node *b = Json_Field (Json_Item (a, 2, &e), S ("b"), &e);
  printf ("%lld %s %s\n", (long long) Json_Count (a, &e),
          Json_AsBool (b, &e) ? "true" : "false",
          e.exc ? e.exc->name : "none");
  return 0;
}
USE
gcc -std=c11 -O2 -iquote . -iquote "$RT" use.c ./libm9json.so \
    -Wl,-rpath,"$SO" -lm -o use 2>/dev/null
[ -f use ] || { echo "FAIL: the shared object would not link"; exit 1; }
[ "$(./use)" = "3 true none" ] ||
  { echo "FAIL: calling M9 through the shared object gave the wrong answer"; exit 1; }
# Use ldd on GNU/Linux and otool on macOS (the gate stopped here on
# the MacBook until 2026-10-09).
if [ "$(uname)" = Darwin ]; then loaded=$(otool -L use); else loaded=$(ldd use); fi
echo "$loaded" | grep -q libm9json.so ||
  { echo "FAIL: the program did not actually load the shared object"; exit 1; }

# Now the other half.  With the caller's own flags after --, LTO goes
# with the rest of the defaults, the object really is machine code,
# and ld refuses it.  m9c must fail and must name the flag that fixes
# it, rather than leaving the C linker to explain our omission in its
# own vocabulary.
# (Not on macOS.  There the C compiler emits position-independent code
# whether asked or not, the link succeeds, and there is nothing for
# m9c to refuse.  That was the gate's next Mac-only red once the ldd
# line was passed, 2026-10-09.)
if [ "$(uname)" != Darwin ]; then
NOLTO=/tmp/m9c-nolto
rm -rf "$NOLTO"; mkdir -p "$NOLTO"; cd "$NOLTO"
# Json imports DynStr and, since the UTF-8 switch, Text: both are built
# here without --pic, or the C compiler stops at Text.h first.
"$M9C" -c DynStr -- -c -O2 -iquote "$RT" -iquote .
"$M9C" -c Text -- -c -O2 -iquote "$RT" -iquote .
if "$M9C" --so libbad.so Json 2>so-bad.txt; then
  echo "FAIL: --so over a really-compiled non-PIC object should fail"; exit 1
fi
grep -q -- '--pic' so-bad.txt ||
  { echo "FAIL: the --so refusal did not name --pic"; exit 1; }
[ -f libbad.so ] && { echo "FAIL: a broken shared object was left behind"; exit 1; }
# --pic is the fix it named.
"$M9C" -c DynStr -- -c -O2 -fPIC -iquote "$RT" -iquote .
"$M9C" -c Text -- -c -O2 -fPIC -iquote "$RT" -iquote .
"$M9C" --so libgood.so Json
[ -f libgood.so ] || { echo "FAIL: --pic did not fix the shared link"; exit 1; }
fi

echo "m9c: --ar and --so build the closure as a library, and a compiler"
echo "     linked from the archive alone emits the oracle's bytes"

# --no-unsafe is the language wall for running untrusted code.  A cell
# may import the shipped library (whose own FOR "C" units are the
# audited foreign boundary, found through $M9LIBRARY).  It may NOT
# declare foreign or UNSAFE units of its own, wherever they hide in
# the closure.  The flag is probed both ways, like every flag.  The
# refusal must fire WITH the unit named, and the same programs must
# build without the flag.  A refusal that fires always is a broken
# compiler, not a security feature.
NOUNS=/tmp/m9c-nounsafe
rm -rf "$NOUNS"; mkdir -p "$NOUNS"; cd "$NOUNS"
cat > Cell.m9 <<'M9'
MODULE Cell ;
IMPORT Io ;
IMPORT Sneak ;
BEGIN
  Io.WriteLine ('up')
END Cell.
M9
cat > Sneak.m9 <<'M9'
DEFINITION MODULE Sneak ;
PROCEDURE Ping () ;
END Sneak.

IMPLEMENTATION MODULE Sneak ;
PROCEDURE Ping () = BEGIN END Ping ;
END Sneak.

UNSAFE DEFINITION MODULE FOR "C" clibc ;
PROCEDURE Pid = "getpid" () : C.Int [REENTRANT] ;
END clibc.
M9
M9LIBRARY="$SRC" "$M9C" --make -c -k ./Cell.m9 >/dev/null 2>&1 ||
  { echo "FAIL: the foreign-unit cell should build WITHOUT --no-unsafe"; exit 1; }
if M9LIBRARY="$SRC" "$M9C" --no-unsafe --make -c ./Cell.m9 2>nu.txt; then
  echo "FAIL: --no-unsafe accepted a foreign unit outside the library"; exit 1
fi
grep -q 'Sneak.m9:[0-9][0-9]*:[0-9][0-9]*: no-unsafe: foreign unit clibc' nu.txt ||
  { echo "FAIL: the --no-unsafe refusal did not name the unit"; exit 1; }

cat > Cell2.m9 <<'M9'
MODULE Cell2 ;
IMPORT Io ;
IMPORT Peek ;
BEGIN
  IF Peek.NonZero () THEN Io.WriteLine ('somewhere') END
END Cell2.
M9
cat > Peek.m9 <<'M9'
DEFINITION MODULE Peek ;
PROCEDURE NonZero () : BOOL ;
END Peek.

UNSAFE IMPLEMENTATION MODULE Peek ;
PROCEDURE NonZero () : BOOL =
VAR
  buf : ARRAY 4 OF BYTE ;
  p : C.MutPtr ;
BEGIN
  buf[0] := 1 ;
  p := ADR (buf) ;
  RETURN buf[0] # 0
END NonZero ;
END Peek.
M9
rm -f Sneak.o Cell.o
M9LIBRARY="$SRC" "$M9C" --make -c -k ./Cell2.m9 >/dev/null 2>&1 ||
  { echo "FAIL: the UNSAFE-unit cell should build WITHOUT --no-unsafe"; exit 1; }
if M9LIBRARY="$SRC" "$M9C" --no-unsafe --make -c ./Cell2.m9 2>nu2.txt; then
  echo "FAIL: --no-unsafe accepted an UNSAFE unit outside the library"; exit 1
fi
grep -q 'Peek.m9:[0-9][0-9]*:[0-9][0-9]*: no-unsafe: UNSAFE unit Peek' nu2.txt ||
  { echo "FAIL: the --no-unsafe refusal did not name the UNSAFE unit"; exit 1; }

# In the trusted half, the shipped library's own foreign units (Io
# binds cio) pass through $M9LIBRARY under the same flag.
cat > Clean.m9 <<'M9'
MODULE Clean ;
IMPORT Io ;
BEGIN
  Io.WriteLine ('clean')
M9
echo 'END Clean.' >> Clean.m9
M9LIBRARY="$SRC" "$M9C" --no-unsafe --make -c ./Clean.m9 >/dev/null 2>&1 ||
  { echo "FAIL: --no-unsafe refused a clean cell over the trusted library"; exit 1; }

echo "m9c: --no-unsafe refuses foreign and UNSAFE units outside the"
echo "     library, names them, and passes the trusted closure"

# QUALIFIED exception identity: Io.IOError and PondA.Splash are
# different descriptors even when a second module declares the same
# bare name.  The generators used to drop the qualifier and match
# whichever module registered the name first.  A handler for
# ZarrStore.IOError compiled to a test against &Io_IOError and
# matched nothing (found by the tutorial service's no-network zarr
# cell).  This runs a program whose handler can only succeed if the
# qualifier is honoured.
QEXC=/tmp/m9c-qexc
rm -rf "$QEXC"; mkdir -p "$QEXC"; cd "$QEXC"
cat > PondA.m9 <<'M9'
DEFINITION MODULE PondA ;
EXCEPTION Splash (depth: I64) ;
PROCEDURE Drop (d: I64) RAISES Splash ;
END PondA.

IMPLEMENTATION MODULE PondA ;
PROCEDURE Drop (d: I64) RAISES Splash =
BEGIN
  RAISE Splash (d)
END Drop ;
END PondA.
M9
cat > PondB.m9 <<'M9'
DEFINITION MODULE PondB ;
EXCEPTION Splash (depth: I64) ;
PROCEDURE Calm () ;
END PondB.

IMPLEMENTATION MODULE PondB ;
PROCEDURE Calm () = BEGIN END Calm ;
END PondB.
M9
cat > QExc.m9 <<'M9'
MODULE QExc ;
IMPORT Io ;
IMPORT PondB ;
IMPORT PondA ;
BEGIN
  PondB.Calm () ;
  PondA.Drop (3) ;
  Io.WriteLine ('no splash?!')
EXCEPT
| PondA.Splash (depth) :
    Io.Write ('PondA.Splash caught, depth ') ;
    Io.WriteI64 (depth) ;
    Io.WriteLine ('')
| PondB.Splash (depth) :
    Io.WriteLine ('WRONG POND')
END QExc.
M9
M9LIBRARY="$SRC" "$M9C" --make -o qexc ./QExc.m9 >/dev/null 2>&1 ||
  { echo "FAIL: the qualified-exception program should build"; exit 1; }
[ "$(./qexc)" = "PondA.Splash caught, depth 3" ] ||
  { echo "FAIL: a qualified handler matched the wrong module's exception"; exit 1; }

echo "m9c: a qualified handler catches exactly the module it names"

# Generator errors carry LINES AND MESSAGES now.  The count alone cost
# a bisect every time a module was written outside the corpus, and
# then cost one inside the tutorial (a reversed NEW).
#
# THE PROBE USED TO BE THAT REVERSED NEW and cannot be any more.  The
# CHECKER refuses it since 2026-08-30 ("NEW takes the pool first"), so
# the generator never sees it.  The gate broke because its own defect
# was fixed one layer earlier, which is the right way round.  The
# trigger was EXIT inside a CASE arm until 2026-10-09, when the
# generator learned it.  Then it was an expression as a CASE label
# until stage 2 of the typed tree the same evening.  Then it was a
# variable FOR step until stage 3 (the checker refuses it now, par
# 10).  Then a SLICE of an array a call answers, until the checker
# refused it too (2026-10-10).  Then a VIEW of a grid a call answers,
# until the generator learned it (2026-10-25).  Now it is two VAR
# string arguments whose storage lives in two pools (decision 60),
# which the checker passes and the generator refuses by name.  The
# reversed NEW is checked below, where it belongs now.
GMSG=/tmp/m9c-genmsg
rm -rf "$GMSG"; mkdir -p "$GMSG"; cd "$GMSG"
cat > Exc.m9 <<'M9'
MODULE Exc ;
IMPORT Io ;
TYPE Box = RECORD s : STR END ;
VAR mp : POOL ; b : PTR Box IN mp ; g : STR ;
PROCEDURE Set2 (VAR x: STR ; VAR y: STR) = BEGIN x := 'one' ; y := 'two' END Set2 ;
PROCEDURE Use () = BEGIN Set2 (b.s, g) END Use ;
BEGIN
  b := NEW (mp, Box) ; Use () ; Io.WriteLine (b.s + g)
END Exc.
M9
if M9LIBRARY="$SRC" "$M9C" --make -c ./Exc.m9 2>gm.txt; then
  echo "FAIL: two VAR arguments in two pools should be refused"; exit 1
fi
grep -q 'Exc.m9:6: gen: VAR arguments whose storage lives in two pools' gm.txt ||
  { echo "FAIL: the generator error lost its line or message:"; \
    head -3 gm.txt; exit 1; }

# The CHECKER now catches the reversed NEW, with its own line and
# column, before a single byte of C is generated.
cat > Rev.m9 <<'M9'
MODULE Rev ;
IMPORT Io ;
TYPE
  P = RECORD
    x : F64 ;
  END ;
VAR
  pool : POOL ;
  p : PTR P IN pool ;
BEGIN
  p := NEW (P, pool) ;
  p.x := 1.0 ;
  Io.WriteLine ('no')
END Rev.
M9
if M9LIBRARY="$SRC" "$M9C" --make -c ./Rev.m9 2>rv.txt; then
  echo "FAIL: a reversed NEW should be refused"; exit 1
fi
grep -q 'Rev.m9:11:8: Rev body: NEW takes the pool first, then the type' rv.txt ||
  { echo "FAIL: the checker did not name the reversed NEW:"; \
    head -3 rv.txt; exit 1; }

echo "m9c: generator errors name their line and their reason"

# --json gives the declarations as data and leaves the page unchanged.
# DynStr is the probe because its AppendChar has every field the
# schema carries (VAR params, a PTR type, no result, no RAISES), and
# New has a result and an IN-pool type.  The .md written beside the
# .json must be byte-identical to the golden docdiff holds, or --json
# would be changing --doc.
JD=/tmp/m9c-json
rm -rf "$JD"; mkdir -p "$JD"; cd "$JD"
M9LIBRARY="$SRC" "$M9C" --json "$SRC/DynStr.m9" ||
  { echo "FAIL: --json refused DynStr.m9"; exit 1; }
[ -f DynStr.json ] || { echo "FAIL: --json wrote no DynStr.json"; exit 1; }
[ -f DynStr.md ] || { echo "FAIL: --json did not also write the page"; exit 1; }
cmp DynStr.md "$SRC/../docs/modules/DynStr.md" ||
  { echo "FAIL: --json changed what --doc writes"; exit 1; }

for want in '"module":"DynStr"' '"kind":"procedure","name":"AppendChar"' \
            '{"names":["pool"],"mode":"VAR","type":"POOL"}' \
            '"mode":"RO"' '"result":"PTR DString IN pool"' \
            '"kind":"type","name":"DString"' '"raises":['; do
  grep -qF "$want" DynStr.json ||
    { echo "FAIL: DynStr.json lacks $want"; head -c 600 DynStr.json; exit 1; }
done
python3 -c 'import json,sys; d=json.load(open("DynStr.json")); \
  p=[x for x in d["declarations"] if x["name"]=="AppendChar"][0]; \
  assert p["params"][0]["mode"]=="VAR" and p["result"] is None, p; \
  print("m9c: --json parses, %d declarations" % len(d["declarations"]))' ||
  { echo "FAIL: DynStr.json is not the JSON a reader expects"; exit 1; }
if M9LIBRARY="$SRC" "$M9C" --json -c "$SRC/DynStr.m9" 2>jc.txt; then
  echo "FAIL: --json with -c should be refused like --doc with -c"; exit 1
fi
grep -q 'cannot be combined' jc.txt ||
  { echo "FAIL: the --json/-c refusal lost its message"; cat jc.txt; exit 1; }

echo "m9c: --json is the page as data, and the page is unchanged"
# --check gives the diagnostics with EMPTY HANDS.  An editor invokes
# this per save, so a .h/.c/.md appearing beside the file would arm
# the generated-header-shadows trap on every keystroke.  The gate
# probes it both ways: a clean module writes NOTHING and exits 0; a
# broken one exits 1 with the diagnostic on stderr; a combination with
# -c is refused.
CK=/tmp/m9c-check
rm -rf "$CK"; mkdir -p "$CK"; cd "$CK"
M9LIBRARY="$SRC" "$M9C" --check "$SRC/DynStr.m9" ||
  { echo "FAIL: --check refused a clean DynStr.m9"; exit 1; }
[ -z "$(ls -A "$CK")" ] ||
  { echo "FAIL: --check wrote files:"; ls -A "$CK"; exit 1; }
cat > Broke.m9 <<'BRK'
MODULE Broke ;
VAR i : I64 ;
BEGIN
  i := 'text'
END Broke.
BRK
if M9LIBRARY="$SRC" "$M9C" --check Broke.m9 2>ck.err; then
  echo "FAIL: --check accepted an ill-typed program"; exit 1
fi
grep -q "cannot assign" ck.err ||
  { echo "FAIL: --check exit 1 without the diagnostic:"; cat ck.err; exit 1; }
if "$M9C" --check -c "$SRC/DynStr.m9" 2>/dev/null; then
  echo "FAIL: --check -c should be refused"; exit 1
fi
# The GENERATOR's refusals reach --check too (2026-09-27).  This
# program passes the checker and the generator refuses it.  So until
# that day an editor called it clean and the build said no.  Still
# nothing lands on disk.
# The form changes as the generator learns them.  It was EXCEPT and
# FINALLY on one block until 2026-10-09, when the generator learned
# it.  It was an expression as a CASE label until stage 2 of the typed
# tree the same evening.  It was a variable FOR step until stage 3,
# when the checker learned to refuse it.  It was a SLICE of a call's
# array until the checker refused that too.  It was a VIEW of a call's
# grid until the generator learned it.  It is two VAR arguments in two
# pools now.
cat > Late.m9 <<'LATE'
MODULE Late ;
IMPORT Io ;
TYPE Box = RECORD s : STR END ;
VAR mp : POOL ; b : PTR Box IN mp ; g : STR ;
PROCEDURE Set2 (VAR x: STR ; VAR y: STR) = BEGIN x := 'one' ; y := 'two' END Set2 ;
PROCEDURE Use () = BEGIN Set2 (b.s, g) END Use ;
BEGIN
  b := NEW (mp, Box) ; Use () ; Io.WriteLine (b.s + g)
END Late.
LATE
if M9LIBRARY="$SRC" "$M9C" --check Late.m9 2>late.err; then
  echo "FAIL: --check accepted a program the generator refuses"; cat late.err; exit 1
fi
grep -q "gen: VAR arguments whose storage lives in two pools" late.err ||
  { echo "FAIL: --check exit 1 without the generator's line:"; cat late.err; exit 1; }
[ -z "$(ls -A "$CK" | grep -v -E '^(Broke|Late)\.m9$|\.err$')" ] ||
  { echo "FAIL: --check on a generator refusal wrote files:"; ls -A "$CK"; exit 1; }
echo "m9c: --check answers diagnostics, the generator's included, and writes nothing"

# A SOURCE THAT IS NOT UTF-8 is said once, as that, and nothing is
# searched for.  m9c said `not text' twice and then `cannot find' of a
# file that was there (2026-10-10): the path search read it again.
printf 'MODULE NotUtf ;\nIMPORT Io ;\nBEGIN\n  Io.WriteLine (%sa\377b%s)\nEND NotUtf.\n' "'" "'" > NotUtf.m9
if M9LIBRARY="$SRC" "$M9C" --check NotUtf.m9 2>notutf.err; then
  echo "FAIL: a source that is not UTF-8 was accepted"; exit 1
fi
[ "$(grep -c 'not text' notutf.err)" = 1 ] && ! grep -q 'cannot find' notutf.err || {
  echo "FAIL: a non-UTF-8 source should be said once, as not text, and not as missing:"; cat notutf.err; exit 1; }
rm -f NotUtf.m9 notutf.err
echo "m9c: a source that is not UTF-8 is refused once, by what it is"

# A PATH THAT IS NOT THERE is not a module name.  `m9c --check
# no/such/dir/Text.m9' checked the library's Text and exited 0 (the
# review's F6).  A bare name is still searched for.  AN UNKNOWN OPTION
# is said as one, once.  It was taken for a source: `cannot find:
# --frobnicate'.
if M9LIBRARY="$SRC" "$M9C" --check no/such/dir/Text.m9 2>miss.err; then
  echo "FAIL: a missing path was answered by the library's module"; exit 1
fi
grep -q 'cannot read: no/such/dir/Text.m9' miss.err ||
  { echo "FAIL: a missing path should be said as such:"; cat miss.err; exit 1; }
M9LIBRARY="$SRC" "$M9C" --check Text 2>miss.err ||
  { echo "FAIL: a bare module name was not searched for:"; cat miss.err; exit 1; }
if M9LIBRARY="$SRC" "$M9C" --frobnicate Text 2>miss.err; then
  echo "FAIL: an unknown option was accepted"; exit 1
fi
[ "$(wc -l < miss.err | tr -d ' ')" = 1 ] && grep -q 'unknown option --frobnicate' miss.err ||
  { echo "FAIL: an unknown option should be said once, as one:"; cat miss.err; exit 1; }
rm -f miss.err
echo "m9c: a missing path and an unknown option are said as what they are"

# A HEADER GUARD IS ONE IDENTIFIER, ONE PER FILE.  `a-b.m9' gave
# `#ifndef M9G_a-b_H', which is M9G_a and junk, the guard of `a-c.m9'
# too.  So a file including both dropped the second (the review's F6).
GD=$(mktemp -d)
printf 'MODULE ab ;\nCONST X = 1 ;\nBEGIN\nEND ab.\n' > "$GD/a-b.m9"
printf 'MODULE ac ;\nCONST Y = 2 ;\nBEGIN\nEND ac.\n' > "$GD/a-c.m9"
( cd "$GD" && M9LIBRARY="$SRC" "$M9C" --out-dir . a-b.m9 && M9LIBRARY="$SRC" "$M9C" --out-dir . a-c.m9 ) ||
  { echo "FAIL: the two guard fixtures did not generate"; exit 1; }
[ "$(sed -n 's/^#ifndef //p' "$GD/a-b.h")" = M9G_a_45b_H ] &&
  [ "$(sed -n 's/^#ifndef //p' "$GD/a-c.h")" = M9G_a_45c_H ] ||
  { echo "FAIL: header guards are not one identifier each:"; grep -h '^#ifndef' "$GD"/*.h; exit 1; }
printf '#include "a-b.h"\n#include "a-c.h"\n#ifndef M9G_a_45c_H\n#error the second header was dropped\n#endif\nint main (void) { return 0; }\n' > "$GD/t.c"
${CC:-cc} -fsyntax-only -iquote "$SRC/../runtime" -iquote "$GD" "$GD/t.c" ||
  { echo "FAIL: two headers with distinct guards did not both take effect"; exit 1; }
rm -r "$GD"
echo "m9c: a header guard is one identifier per file, whatever the file is called"

# THE VERSION CANNOT DRIFT FROM THE CHANGELOG.  Two releases in a row
# shipped a first build whose receipt said the previous version,
# because M9c.m9's Version constant is bumped by hand.  The receipt
# caught it both times; this catches it before a VM ever boots.
CLV=$(sh "$SRC/../runtime/test/lib/version.sh")
BV=$("$M9C" --version | sed 's/^m9c //')
[ "$BV" = "$CLV" ] || {
  echo "FAIL: m9c --version says $BV but debian/changelog says $CLV";
  echo "  bump Version in corpus/M9c.m9"; exit 1; }
echo "m9c: --version agrees with the changelog ($BV)"

# --make BUILDS IN DEPENDENCY ORDER, and a DIAMOND is what proves it.
# loaded[] is filled pre-order (a name is marked before its imports
# are walked, so a cycle terminates).  Reversed pre-order is a
# topological sort for a TREE and not for a DAG.  Top importing Mid and
# Base, with Mid importing Base, gave Mid before the Base.h it
# includes, and the build converged by REPETITION: exit 1 with nine
# `Kind.h: No such file` on the first run in the port, exit 0 on the
# second (2026-08-25).  order[] is post-order now, and MakeAll walks it
# forward.  The check is shown able to fail: the pre-fix compiler dies
# here with `Mid.h:5: #include "Base.h": No such file`.
cat > Base.m9 <<'M9'
DEFINITION MODULE Base ;
TYPE Real = F64 ;
PROCEDURE Two () : Real ;
END Base.

IMPLEMENTATION MODULE Base ;
PROCEDURE Two () : Real =
BEGIN
  RETURN 2.0
END Two ;
END Base.
M9
cat > Mid.m9 <<'M9'
DEFINITION MODULE Mid ;
IMPORT Base ;
PROCEDURE Twice (x: Base.Real) : Base.Real ;
END Mid.

IMPLEMENTATION MODULE Mid ;
IMPORT Base ;
PROCEDURE Twice (x: Base.Real) : Base.Real =
BEGIN
  RETURN x * Base.Two ()
END Twice ;
END Mid.
M9
cat > Diamond.m9 <<'M9'
MODULE Diamond ;
IMPORT Base ;
IMPORT Mid ;
IMPORT Io ;
VAR x : Base.Real ;
BEGIN
  x := Mid.Twice (Base.Two ()) ;
  IF x = 4.0 THEN Io.WriteLine ('diamond ok') ELSE Io.WriteLine ('diamond WRONG') END
END Diamond.
M9
# AND THE SHARED MODULE IS IMPORTED SECOND, which is the case the
# first version of this gate could not see: Top importing Base then
# Mid passed even while the ordering was wrong, because Base happened
# to be marked loaded first.  With Mid FIRST, Base is a direct import
# that is also Mid's dependency (LoadDirect marks it before any
# subtree is walked), and the arrival-order fix put Mid ahead of it.
# The order is computed from the import GRAPH now, so both spellings
# build.  Found by an I/O probe importing Http, Io, Time, Fmt where
# Time imports Fmt (2026-08-30).
cat > Diamond2.m9 <<'M9'
MODULE Diamond2 ;
IMPORT Mid ;
IMPORT Base ;
IMPORT Io ;
VAR x : Base.Real ;
BEGIN
  x := Mid.Twice (Base.Two ()) ;
  IF x = 4.0 THEN Io.WriteLine ('diamond ok') ELSE Io.WriteLine ('diamond WRONG') END
END Diamond2.
M9
rm -f Base.o Base.h Mid.o Mid.h diamond diamond2
M9LIBRARY="$SRC" "$M9C" --make -o diamond2 Diamond2.m9 >dm2.txt 2>&1 ||
  { echo "FAIL: --make could not build a diamond whose shared module is imported second:";     head -5 dm2.txt; exit 1; }
[ "$(./diamond2)" = "diamond ok" ] ||
  { echo "FAIL: the second diamond built but answered wrong"; ./diamond2; exit 1; }

rm -f Base.o Base.h Mid.o Mid.h diamond
# AND THE MAIN FILE IS NAMED BARE, with no -I and no ./.  The search
# path's last entry is "the directory FILE.m9 came from", which for a
# bare name is this one.  DirOf answered empty and DirAdd dropped it.
# So a program compiled in the very directory its imports sit in
# could not find them (found 2026-08-30 writing the diamond above).
M9LIBRARY="$SRC" "$M9C" --make -o diamond Diamond.m9 >dm.txt 2>&1 ||
  { echo "FAIL: --make could not build a diamond on the first run:"; \
    head -5 dm.txt; exit 1; }
[ "$(./diamond)" = "diamond ok" ] ||
  { echo "FAIL: the diamond built but answered wrong"; ./diamond; exit 1; }

# A DEPENDENCY COMPILED OUTSIDE --make STILL REBUILDS ITS IMPORTERS.
# --make carried a rebuild forward only when it had done the rebuild
# itself.  The LPJ-GUESS port's gate compiled Soil on its own after a
# field was added, then --make kept Soilwater.o with the old layout,
# and four checks read wrong numbers (2026-10-31).  Here Lay gains a
# field ahead of the one Get reads, Lay is compiled with -c, and the
# program must still answer 42.  0.26.0 answers 0.  A third --make
# with nothing changed must keep Get.o: the rule must not rebuild
# forever.
printf 'DEFINITION MODULE Lay ;\nTYPE R = RECORD a, b : I64 END ;\nEND Lay.\nIMPLEMENTATION MODULE Lay ;\nEND Lay.\n' > Lay.m9
cat > Get.m9 <<'M9'
DEFINITION MODULE Get ;
IMPORT Lay ;
PROCEDURE B (RO r: Lay.R) : I64 ;
END Get.

IMPLEMENTATION MODULE Get ;
IMPORT Lay ;
PROCEDURE B (RO r: Lay.R) : I64 =
BEGIN
  RETURN r.b
END B ;
END Get.
M9
cat > LayMain.m9 <<'M9'
MODULE LayMain ;
IMPORT Io ;
IMPORT Fmt ;
IMPORT Lay ;
IMPORT Get ;
VAR r : Lay.R ;
BEGIN
  r.b := 42 ;
  Io.WriteLine ('b=' + Fmt.I64Str (Get.B (r)))
END LayMain.
M9
rm -f Lay.o Lay.h Get.o Get.h laymain
M9LIBRARY="$SRC" "$M9C" --make -o laymain LayMain.m9 >lay.txt 2>&1 ||
  { echo "FAIL: --make could not build LayMain:"; head -5 lay.txt; exit 1; }
sleep 1
printf 'DEFINITION MODULE Lay ;\nTYPE R = RECORD z, a, b : I64 END ;\nEND Lay.\nIMPLEMENTATION MODULE Lay ;\nEND Lay.\n' > Lay.m9
M9LIBRARY="$SRC" "$M9C" -c Lay.m9 >lay.txt 2>&1 ||
  { echo "FAIL: m9c -c Lay.m9:"; head -5 lay.txt; exit 1; }
M9LIBRARY="$SRC" "$M9C" --make -o laymain LayMain.m9 >lay.txt 2>&1 ||
  { echo "FAIL: --make after an outside compile of Lay:"; head -5 lay.txt; exit 1; }
[ "$(./laymain)" = "b=42" ] ||
  { echo "FAIL: --make kept Get.o compiled against Lay's old layout: $(./laymain)"; exit 1; }
t1=$(ls -l --time-style=+%s Get.o 2>/dev/null | awk '{print $6}')
[ -n "$t1" ] || t1=$(stat -f %m Get.o)
sleep 1
M9LIBRARY="$SRC" "$M9C" --make -o laymain LayMain.m9 >lay.txt 2>&1 ||
  { echo "FAIL: a third --make:"; head -5 lay.txt; exit 1; }
t2=$(ls -l --time-style=+%s Get.o 2>/dev/null | awk '{print $6}')
[ -n "$t2" ] || t2=$(stat -f %m Get.o)
[ "$t1" = "$t2" ] ||
  { echo "FAIL: a --make with nothing changed rebuilt Get.o"; exit 1; }
echo "m9c: --make rebuilds an importer after an outside compile of its dependency, and keeps it when nothing moved"

# --make REBUILDS THE IMPORTERS OF A CHANGED MODULE, AND ONLY THEM
# (2026-12-18).  Until then every module after the first rebuilt one
# in the order was rebuilt.  Chain imports Up, Side and Io; Up imports
# Mid2; Mid2 imports Bot.  Side and Io come after Bot in the order
# and import nothing of the chain.  An edit of Bot must rebuild Mid2
# and Up, through the chain, and the answer must move.  Side and Io
# must stay.
printf 'DEFINITION MODULE Bot ;\nPROCEDURE K () : I64 ;\nEND Bot.\nIMPLEMENTATION MODULE Bot ;\nPROCEDURE K () : I64 =\nBEGIN\n  RETURN 2\nEND K ;\nEND Bot.\n' > Bot.m9
printf 'DEFINITION MODULE Mid2 ;\nPROCEDURE Twice () : I64 ;\nEND Mid2.\nIMPLEMENTATION MODULE Mid2 ;\nIMPORT Bot ;\nPROCEDURE Twice () : I64 =\nBEGIN\n  RETURN 2 * Bot.K ()\nEND Twice ;\nEND Mid2.\n' > Mid2.m9
printf 'DEFINITION MODULE Up ;\nPROCEDURE F () : I64 ;\nEND Up.\nIMPLEMENTATION MODULE Up ;\nIMPORT Mid2 ;\nPROCEDURE F () : I64 =\nBEGIN\n  RETURN Mid2.Twice () + 1\nEND F ;\nEND Up.\n' > Up.m9
printf 'DEFINITION MODULE Side ;\nPROCEDURE S () : I64 ;\nEND Side.\nIMPLEMENTATION MODULE Side ;\nPROCEDURE S () : I64 =\nBEGIN\n  RETURN 100\nEND S ;\nEND Side.\n' > Side.m9
printf 'MODULE Chain ;\nIMPORT Up ;\nIMPORT Side ;\nIMPORT Io ;\nIMPORT Fmt ;\nBEGIN\n  Io.WriteLine (Fmt.I64Str (Up.F () + Side.S ()))\nEND Chain.\n' > Chain.m9
rm -f Bot.o Bot.h Mid2.o Mid2.h Up.o Up.h Side.o Side.h chain
M9LIBRARY="$SRC" "$M9C" --make -v -o chain Chain.m9 >ch1.txt 2>&1 ||
  { echo "FAIL: --make could not build Chain:"; head -5 ch1.txt; exit 1; }
[ "$(./chain)" = "105" ] || { echo "FAIL: Chain answered $(./chain), not 105"; exit 1; }
grep -q 'make Side$' ch1.txt ||
  { echo "FAIL: the first Chain build did not make Side:";grep 'm9c: make' ch1.txt; exit 1; }
sleep 1
sed 's/RETURN 2$/RETURN 5/' Bot.m9 > Bot.new && mv Bot.new Bot.m9
M9LIBRARY="$SRC" "$M9C" --make -v -o chain Chain.m9 >ch2.txt 2>&1 ||
  { echo "FAIL: --make after an edit of Bot:"; head -5 ch2.txt; exit 1; }
[ "$(./chain)" = "111" ] ||
  { echo "FAIL: an edit of Bot did not reach Chain through Mid2 and Up: $(./chain)"; exit 1; }
for m in Bot Mid2 Up; do
  grep -q "make $m\$" ch2.txt || { echo "FAIL: an edit of Bot did not make $m:"; grep 'm9c: make' ch2.txt; exit 1; }
done
for m in Side Io; do
  grep -q "make $m\$" ch2.txt && { echo "FAIL: an edit of Bot made $m, which does not import it"; exit 1; }
done
echo "m9c: --make rebuilds the importers of a changed module through a chain, and no other"

# A LINK WHOSE INPUTS DID NOT MOVE IS NOT RUN AGAIN (2026-12-23).  With
# -flto the link compiles every object again: about 5 s for m9c itself.
# The key is kept under the cache, so this section has a cache of its
# own.  Nothing changed: no link.  An edit of Bot: a link, and the new
# answer.  Bot.o touched alone, its header not: a link.  The program
# removed, or replaced by another file: a link.
# --dev and back: a link each way.
LC="$PWD/linkcache"
lk () { M9CACHE="$LC" M9LIBRARY="$SRC" "$M9C" --make -v "$@" -o chain Chain.m9 > lk.txt 2>&1 ||
          { echo "FAIL: --make $*:"; head -5 lk.txt; exit 1; } ; }
linked () { grep -q -- '-o chain' lk.txt && ! grep -q 'chain is current' lk.txt ; }
lk ; linked || { echo "FAIL: the first build with a new cache did not link"; exit 1; }
lk ; linked && { echo "FAIL: a build with nothing changed linked again:"; grep -- '-o chain' lk.txt | cut -c1-80; exit 1; }
grep -q 'chain is current' lk.txt || { echo "FAIL: -v did not say the program is current"; exit 1; }
sleep 1
sed 's/RETURN 5$/RETURN 7/' Bot.m9 > Bot.new && mv Bot.new Bot.m9
lk ; linked || { echo "FAIL: an edit of Bot did not link again"; exit 1; }
[ "$(./chain)" = "115" ] || { echo "FAIL: after the edit Chain answered $(./chain), not 115"; exit 1; }
sleep 1 ; touch Bot.o
lk ; linked || { echo "FAIL: an object that changed alone (its header did not) did not link again"; exit 1; }
mv chain chain.old
lk ; linked || { echo "FAIL: a removed program was not linked again"; exit 1; }
cat chain.old > chain ; touch -t 202601010000 chain
lk ; linked || { echo "FAIL: a program replaced by another file was not linked again"; exit 1; }
lk --dev ; linked || { echo "FAIL: --dev did not link again"; exit 1; }
lk --dev ; linked && { echo "FAIL: a second --dev build linked again"; exit 1; }
lk ; linked || { echo "FAIL: a build without --dev kept the --dev program"; exit 1; }
[ "$(./chain)" = "115" ] || { echo "FAIL: Chain answered $(./chain) at the end"; exit 1; }
echo "m9c: a link whose inputs did not move is not run again, and every change of an input links"

# An object older than the runtime header it was compiled against is
# stale too.  A change to m9_pool's layout (2026-11-22, the grow slots)
# left objects in an old folder that --make reused, and the program
# crashed.  The runtime here is a copy whose m9rt.h is made newer than
# Get.o, named by $M9RUNTIME.
RTC="$OUT/rtcopy"      # inside the gate's own folder, cleared each run
mkdir -p "$RTC"
for f in "$GEN"/../*.h "$GEN"/../*.c; do cp "$f" "$RTC/"; done   # GEN is runtime/gen
sleep 1
touch "$RTC/m9rt.h"
M9RUNTIME="$RTC" M9LIBRARY="$SRC" "$M9C" --make -o laymain LayMain.m9 >lay.txt 2>&1 ||
  { echo "FAIL: --make with a newer m9rt.h:"; head -5 lay.txt; exit 1; }
t3=$(ls -l --time-style=+%s Get.o 2>/dev/null | awk '{print $6}')
[ -n "$t3" ] || t3=$(stat -f %m Get.o)
[ "$t3" != "$t2" ] ||
  { echo "FAIL: --make kept Get.o older than the m9rt.h it was compiled against"; exit 1; }
[ "$(./laymain)" = "b=42" ] ||
  { echo "FAIL: the program rebuilt for a newer m9rt.h answers $(./laymain)"; exit 1; }
sleep 1
M9RUNTIME="$RTC" M9LIBRARY="$SRC" "$M9C" --make -o laymain LayMain.m9 >lay.txt 2>&1 ||
  { echo "FAIL: a --make after the m9rt.h rebuild:"; head -5 lay.txt; exit 1; }
t4=$(ls -l --time-style=+%s Get.o 2>/dev/null | awk '{print $6}')
[ -n "$t4" ] || t4=$(stat -f %m Get.o)
[ "$t3" = "$t4" ] ||
  { echo "FAIL: --make rebuilt Get.o again with m9rt.h unchanged"; exit 1; }
echo "m9c: --make rebuilds an object older than m9rt.h, and only once"

# SizeOf gives the type size (compile-time C sizeof), and ByteSize a
# slice's data bytes (LEN * element size).  The check is runnable
# because the values are the contract: 8, 4, 800, 250.  A slice's own
# SizeOf is its 16-byte descriptor; the data is ByteSize.
cat > Sz.m9 <<'SZ'
MODULE Sz ;
IMPORT Io ;
TYPE Shape = CASE RECORD | Circle : r: F64 | Square : s: F64 END ;
VAR xs : SLICE OF F64 ; bs : SLICE OF BYTE ; sh : Shape ; pool : POOL ;
BEGIN
  xs := NEW (pool, F64, 100) ;
  bs := NEW (pool, BYTE, 250) ;
  Io.WriteI64 (SizeOf (F64)) ; Io.WriteLine ('') ;
  Io.WriteI64 (SizeOf (I32)) ; Io.WriteLine ('') ;
  Io.WriteI64 (ByteSize (xs)) ; Io.WriteLine ('') ;
  Io.WriteI64 (ByteSize (bs)) ; Io.WriteLine ('') ;
  Io.WriteI64 (SizeOf (xs)) ; Io.WriteLine ('')
END Sz.
SZ
M9LIBRARY="$SRC" "$M9C" --make -o sz Sz.m9 >sz.txt 2>&1 ||
  { echo "FAIL: SizeOf/ByteSize program did not build:"; head -5 sz.txt; exit 1; }
[ "$(./sz | tr '\n' ' ')" = "8 4 800 250 16 " ] ||
  { echo "FAIL: SizeOf/ByteSize gave the wrong bytes:"; ./sz | tr '\n' ' '; echo; exit 1; }
echo "m9c: SizeOf and ByteSize answer the right bytes"

# NO SHELL BETWEEN m9c AND cc.  Through 0.7.0 the command was one
# string handed to Io.Run (system(3)), so every name in it needed
# quoting for /bin/sh.  Only the FILE names were quoted.  A quote in an
# -I directory went in bare, and sh died with "Unterminated quoted
# string" before cc ever ran.  Now the words go to System.Exec as a
# list.  So a directory with a quote and a space in its name builds
# like any other, its own -I included (the main file's directory is
# always on the search path).  The check is shown able to fail: the
# compiler built from the previous runtime/gen answers "sh: 1: Syntax
# error: Unterminated quoted string" and "could not build dependency
# DynStr" on this very line.
rm -rf "o'brien dir" && mkdir "o'brien dir" && cp "$SRC/Hello.m9" "o'brien dir/"
( cd "o'brien dir" &&
  M9LIBRARY="$SRC" "$M9C" --make -o hello "$PWD/Hello.m9" >q.txt 2>&1 ||
    { echo "FAIL: a quote in the directory name broke the build:"; head -5 q.txt; exit 1; }
  [ "$(./hello | head -1)" = "hello, world" ] ||
    { echo "FAIL: built under a quoted name but answered wrong"; ./hello; exit 1; } ) || exit 1
# What cc says comes back on stderr as cc wrote it, then m9c's own
# verdict.  A bad flag after -- is the cheapest way to make cc talk.
# A compiler that cannot be started is named, not shelled at.
rm -f DynStr.o DynStr.h
"$M9C" -c "$SRC/DynStr.m9" -- -fno-such-flag >cc1.txt 2>cc2.txt && {
  echo "FAIL: cc's failure was not m9c's"; exit 1; }
grep -q 'fno-such-flag' cc2.txt ||
  { echo "FAIL: cc's own diagnostic did not reach stderr:"; cat cc1.txt cc2.txt; exit 1; }
grep -q 'the C compiler reported errors' cc2.txt ||
  { echo "FAIL: m9c did not report cc's failure"; cat cc2.txt; exit 1; }
[ ! -s cc1.txt ] || { echo "FAIL: cc's stderr leaked to stdout:"; cat cc1.txt; exit 1; }
CC=no-such-cc-anywhere "$M9C" -c "$SRC/DynStr.m9" 2>cc3.txt && {
  echo "FAIL: a missing C compiler was not a failure"; exit 1; }
grep -q 'cannot run no-such-cc-anywhere' cc3.txt ||
  { echo "FAIL: the missing compiler was not named:"; cat cc3.txt; exit 1; }
echo "m9c: cc is started with a word list, no shell -- a quote in a"
echo "     directory name builds, and cc's own words come back"

# THE DEFAULTS ARE RELATIVE TO THE EXECUTABLE.  Through 0.7.0 the
# flagless command looked for its library in /usr/lib/m9 and its
# headers in /usr/include/m9, the install locations, spelled as
# constants.  So a compiler living anywhere else (a build.sh DESTDIR
# tree, the Windows zip, out/m9c in this very tree) found the
# PACKAGE'S runtime under its own freshly generated C unless
# $M9RUNTIME and $M9LIBRARY said otherwise.  Now m9c asks
# System.Executable where it is and looks beside itself first:
# <prefix>/lib/m9, <prefix>/runtime or <prefix>/include/m9, and
# <prefix>/lib/libm9rt.a, where prefix is two directories up from the
# binary.  The check runs two layouts, both from an EMPTY directory
# with no variable set.  Both must say what they linked in -v, and
# run.  The check is shown able to fail: the compiler built from the
# previous runtime/gen answers "-iquote /usr/include/m9 ... -lm9rt"
# for both.  (Measured with the 0.7.0 package installed.  With
# /usr/lib/m9 hidden under a tmpfs it is "cannot find module Io on the
# search path": the relocated tree's own lib/m9 was never looked at.)
#
# (a) a relocated install, the shape build.sh DESTDIR makes: bin/,
#     lib/m9/, include/m9/m9rt.h and lib/libm9rt.a under one prefix
rm -rf inst w2 && mkdir -p inst/usr/bin inst/usr/lib/m9 inst/usr/include/m9 w2
cp "$M9C" inst/usr/bin/m9c
cp "$SRC/DynStr.m9" "$SRC/Io.m9" inst/usr/lib/m9/
cp "$RT/m9rt.h" inst/usr/include/m9/
for f in m9rt tcpshim fmtshim; do
  gcc -std=c11 -O2 -iquote "$RT" -c "$RT/$f.c" -o "inst/$f.o"
done
ar rcs inst/usr/lib/libm9rt.a inst/m9rt.o inst/tcpshim.o inst/fmtshim.o
cp "$SRC/Hello.m9" w2/
( cd w2 &&
  env -u M9LIBRARY -u M9RUNTIME ../inst/usr/bin/m9c --make -v -o hello Hello.m9 >r.txt 2>&1 ||
    { echo "FAIL: the relocated install could not build Hello:"; head -8 r.txt; exit 1; }
  P=$(cd ../inst/usr && pwd -P)      # physical: m9c prints /private/tmp on macOS
  grep -q -- "-I$P/lib/m9" r.txt ||
    { echo "FAIL: the relocated install did not search its own lib/m9:"; grep -- '-I' r.txt; exit 1; }
  grep -q -- "-iquote $P/include/m9 " r.txt ||
    { echo "FAIL: the relocated install did not include its own m9rt.h:"; grep -- '-iquote' r.txt; exit 1; }
  grep -q -- "-L$P/lib -lm9rt " r.txt ||
    { echo "FAIL: the relocated install did not link its own libm9rt.a:"; grep -- '-lm' r.txt; exit 1; }
  [ "$(./hello | head -1)" = "hello, world" ] ||
    { echo "FAIL: built from the relocated install but answered wrong"; ./hello; exit 1; } ) || exit 1
# (b) the zip layout: bin/, lib/m9/ and the runtime as SOURCES in
#     runtime/.  Sources beside the header win over any archive.
rm -rf zip w3 && mkdir -p zip/bin zip/lib/m9 zip/runtime w3
cp "$M9C" zip/bin/m9c
cp "$SRC/DynStr.m9" "$SRC/Io.m9" zip/lib/m9/
cp "$RT/m9rt.h" "$RT/m9wasm.h" "$RT/m9rt.c" "$RT/m9powfive.h" "$RT/m9powten.h" "$RT/tcpshim.c" "$RT/fmtshim.c" zip/runtime/
cp "$SRC/Hello.m9" w3/
( cd w3 &&
  env -u M9LIBRARY -u M9RUNTIME ../zip/bin/m9c --make -v -o hello Hello.m9 >r.txt 2>&1 ||
    { echo "FAIL: the zip layout could not build Hello:"; head -8 r.txt; exit 1; }
  P=$(cd ../zip && pwd -P)
  grep -q -- "-I$P/lib/m9" r.txt ||
    { echo "FAIL: the zip layout did not search its own lib/m9:"; grep -- '-I' r.txt; exit 1; }
  grep -q -- "-iquote $P/runtime .* $P/runtime/m9rt.c " r.txt ||
    { echo "FAIL: the zip layout did not compile the runtime beside its header:"; grep -- '-iquote' r.txt; exit 1; }
  grep -q -- '-lm9rt' r.txt &&
    { echo "FAIL: the zip layout linked an installed archive under its own header:"; grep -- '-lm9rt' r.txt; exit 1; }
  [ "$(./hello | head -1)" = "hello, world" ] ||
    { echo "FAIL: built from the zip layout but answered wrong"; ./hello; exit 1; } ) || exit 1
# --help names the places it will use, not the package's.
( cd w3 && env -u M9LIBRARY -u M9RUNTIME ../zip/bin/m9c --help >h.txt 2>&1 || exit 1
  P=$(cd ../zip && pwd -P)
  grep -q "^ *$P/lib/m9\$" h.txt || { echo "FAIL: --help does not name the zip's library:"; cat h.txt; exit 1; }
  grep -q "^ *$P/runtime\$" h.txt || { echo "FAIL: --help does not name the zip's runtime:"; cat h.txt; exit 1; } ) || exit 1
# (c) the notebook session from an installed tree.  --cell compiles
#     the runtime position-independent and builds the session host,
#     so it needs the runtime as SOURCES; build.sh installs them as
#     share/m9/runtime, apart from include/m9, where sources would win
#     over the archive for every link.  Without them it says so.  With
#     them it builds, and an ordinary link still takes the archive.
#     (Until 2026-10-05 an installed m9c refused every --cell.)
rm -rf w4 && mkdir -p w4 && cp "$SRC/Hello.m9" w4/
( cd w4 && env -u M9LIBRARY -u M9RUNTIME M9CACHE="$PWD/cache" \
    ../inst/usr/bin/m9c --cell Hello.m9 >c0.txt 2>&1 ) &&
  { echo "FAIL: --cell built from an install with no runtime sources"; exit 1; }
grep -q "needs the runtime sources" w4/c0.txt ||
  { echo "FAIL: --cell without runtime sources did not say why:"; cat w4/c0.txt; exit 1; }
mkdir -p inst/usr/share/m9/runtime
cp "$RT/m9rt.h" "$RT/m9wasm.h" "$RT/m9rt.c" "$RT/m9powfive.h" "$RT/m9powten.h" "$RT/tcpshim.c" "$RT/fmtshim.c" "$RT/tlsshim.c" \
   "$RT/m9session.c" inst/usr/share/m9/runtime/
( cd w4 &&
  env -u M9LIBRARY -u M9RUNTIME M9CACHE="$PWD/cache" \
    ../inst/usr/bin/m9c --cell Hello.m9 >c1.txt 2>&1 ||
    { echo "FAIL: --cell from the install with share/m9/runtime:"; head -8 c1.txt; exit 1; }
  grep -q "^HOST	.*/m9session$" c1.txt ||
    { echo "FAIL: --cell named no session host:"; cat c1.txt; exit 1; }
  grep -q "^LIB	.*/rtpic-[^/]*/libm9rt.so$" c1.txt ||
    { echo "FAIL: --cell built no runtime shared object:"; cat c1.txt; exit 1; }
  grep -q "^PROGRAM	" c1.txt ||
    { echo "FAIL: --cell named no program:"; cat c1.txt; exit 1; }
  env -u M9LIBRARY -u M9RUNTIME ../inst/usr/bin/m9c --make -v -o hello Hello.m9 >r.txt 2>&1 ||
    { echo "FAIL: the install with share/m9/runtime could not build Hello:"; head -8 r.txt; exit 1; }
  grep -q -- "-lm9rt " r.txt ||
    { echo "FAIL: share/m9/runtime turned an ordinary link away from the archive:"; grep -- '-iquote' r.txt; exit 1; } ) || exit 1
echo "m9c: a relocated install and the zip layout find their own"
echo "     library, headers and runtime with no variable set; an install"
echo "     with share/m9/runtime runs --cell, and links with its archive"

echo "m9c: --make builds a diamond in dependency order, first run"

# THE LINE UNDER A REFUSAL AND --explain (0.28.1).  An agent asked for
# the diagnostics table inside the compiler.  diagdiff holds every
# probe's own message to its own entry; this holds the line m9c prints
# under real refusals, with the suffixes the probes' messages leave out.
# The cases are the ones that shaped it: an agent's first library (a
# program MODULE imported), and I32 to I64, which had been offered four
# probes about handler binders before the builtin types stayed literal.
rm -rf w5 && mkdir w5
printf 'MODULE PlainLib ;\n\nPROCEDURE Twice (n: I64) : I64 =\nBEGIN\n  RETURN n * 2\nEND Twice ;\n\nEND PlainLib.\n' > w5/PlainLib.m9
printf 'MODULE PlainLibUse ;\nIMPORT Io, PlainLib ;\n\nBEGIN\n  Io.WriteI64 (PlainLib.Twice (21)) ;\n  Io.WriteLine ("")\nEND PlainLibUse.\n' > w5/PlainLibUse.m9
printf 'MODULE Widen ;\nVAR x : I32 ; y : I64 ;\nBEGIN\n  y := x\nEND Widen.\n' > w5/Widen.m9
( cd w5 &&
  M9LIBRARY="$SRC" "$M9C" --check PlainLibUse.m9 > p.txt 2>&1 &&
    { echo "FAIL: a program MODULE was imported and passed"; cat p.txt; exit 1; }
  grep -q "PlainLib is a program MODULE, which exports nothing" p.txt ||
    { echo "FAIL: the import of a program MODULE was not refused at the IMPORT:"; cat p.txt; exit 1; }
  grep -q "^  fix: split the module in two.*\[m9c --explain import-program-module\]$" p.txt ||
    { echo "FAIL: no fix line under the program-MODULE refusal:"; cat p.txt; exit 1; }
  M9LIBRARY="$SRC" "$M9C" --check Widen.m9 > w.txt 2>&1 &&
    { echo "FAIL: I32 to I64 passed"; exit 1; }
  grep -q "^  explain: m9c --explain implicit-widening " w.txt ||
    { echo "FAIL: I32 to I64 did not name implicit-widening first:"; cat w.txt; exit 1; }
  "$M9C" --explain implicit-widening > e1.txt ||
    { echo "FAIL: --explain implicit-widening exited nonzero"; exit 1; }
  grep -q "^  fix:     I64 (x) explicitly" e1.txt ||
    { echo "FAIL: --explain NAME printed no fix:"; cat e1.txt; exit 1; }
  "$M9C" --explain 'module Frob is named and not imported' > e2.txt ||
    { echo "FAIL: --explain TEXT exited nonzero"; exit 1; }
  grep -q "^module-named-not-imported$" e2.txt ||
    { echo "FAIL: --explain TEXT did not find module-named-not-imported:"; cat e2.txt; exit 1; }
  "$M9C" --explain no-such-probe > e3.txt 2>&1 &&
    { echo "FAIL: --explain of nothing exited 0"; exit 1; }
  true ) || exit 1
echo "m9c: a refusal carries its fix, I32 to I64 names implicit-widening,"
echo "     and --explain finds an entry by name and by text"
