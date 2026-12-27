#!/bin/sh
# wasm holds the runtime's WebAssembly branch (m9wasm.h, docs/gui-plan.md):
# - the runtime compiles for wasm32-wasi with no warning, and the C of
#   the library modules a program uses compiles there;
# - WasmSame.m9 prints the same bytes as WebAssembly and as a native
#   program;
# - WasmNot.m9 finds what WebAssembly has not (a THREAD, another
#   program) refused by the exception a program already handles.
#
# It needs clang, wasm-ld, wasi-libc, clang's wasm32 builtins and node,
# and SKIPS out loud without them (on Debian and Ubuntu: clang lld
# wasi-libc libclang-rt-dev-wasm32 nodejs).
set -e
cd "$(dirname "$0")"

# Find a clang that links for WASI.  Debian's takes the triple
# wasm32-wasi.  Homebrew's llvm, lld and wasi-libc take wasm32-wasip1,
# the name its config files key on, and Apple's clang has no wasm-ld.
W=$(mktemp -d) ; trap 'rm -rf "$W"' EXIT
printf '#include <stdio.h>\nint main (void) { return puts ("x") < 0; }\n' > "$W/probe.c"
[ -d /opt/homebrew/opt/lld/bin ] && PATH=/opt/homebrew/opt/lld/bin:$PATH
CLANG= ; TGT=
for c in ${WASM_CC:-clang /opt/homebrew/opt/llvm/bin/clang}; do
  for t in wasm32-wasi wasm32-wasip1; do
    if [ -z "$CLANG" ] && "$c" --target=$t "$W/probe.c" -o "$W/probe.wasm" 2>/dev/null; then
      CLANG=$c ; TGT=$t
    fi
  done
done
if ! command -v node >/dev/null || [ -z "$CLANG" ]; then
  echo "wasm: SKIP -- no clang with wasi-libc, or no node"; exit 0
fi
echo "wasm: $CLANG --target=$TGT"

. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C

RT=$(cd .. && pwd)
LIB=$(cd ../../corpus && pwd)
FIX=$(pwd)/wasmfix
export M9RUNTIME="$RT" M9LIBRARY="$LIB"

cat > "$W/run.mjs" <<'EOF'
import { WASI } from 'node:wasi' ;
import fs from 'node:fs' ;
const w = new WASI ({ version: 'preview1', args: ['prog'], env: {} }) ;
const m = await WebAssembly.compile (fs.readFileSync (process.argv[2])) ;
process.exitCode = w.start (await WebAssembly.instantiate (m, w.getImportObject ())) ;
EOF

J=$(nproc 2>/dev/null || echo 2) ; [ "$J" -gt 4 ] && J=4
CF="--target=$TGT -std=gnu11 -O2 -iquote $RT -iquote ."

cd "$W"
"$CLANG" $CF -Wall -Wextra -Werror -Wno-unused-label -Wno-unused-parameter \
    -Wno-unused-function -Wno-unused-const-variable -c "$RT/m9rt.c" -o m9rt.o &
RTPID=$!

# wasmbuild NAME: NAME natively as ./NAME, and as NAME.wasm.  --make
# leaves one NAME.h for each module of the closure, which is the list.
wasmbuild () {
  mkdir "$1.d" ; cd "$1.d"
  "$M9C" --make --dev -o "../$1" "$FIX/$1.m9" || { echo "wasm: FAIL building $1 natively"; exit 1; }
  rm -f ./*.o ./*.c
  "$M9C" --out-dir . "$FIX/$1.m9"
  for h in ./*.h; do
    n=$(basename "$h" .h)
    [ "$n" = "$1" ] || "$M9C" --out-dir . "$LIB/$n.m9"
  done
  ls ./*.c | xargs -P "$J" -I{} "$CLANG" $CF -w -c {} || { echo "wasm: FAIL compiling the C of $1"; exit 1; }
  if [ -n "$RTPID" ]; then
    wait "$RTPID" || { echo "wasm: FAIL compiling m9rt.c"; exit 1; }
    RTPID=
  fi
  "$CLANG" --target=$TGT ./*.o ../m9rt.o -lwasi-emulated-signal \
      -lwasi-emulated-process-clocks -lwasi-emulated-mman -lm -o "../$1.wasm" ||
    { echo "wasm: FAIL linking $1"; exit 1; }
  cd ..
}

wasmbuild WasmSame
./WasmSame > native.txt
node --no-warnings run.mjs WasmSame.wasm > wasm.txt || { echo "wasm: FAIL running WasmSame"; cat wasm.txt; exit 1; }
cmp -s native.txt wasm.txt || { echo "wasm: FAIL: WasmSame differs"; diff native.txt wasm.txt; exit 1; }
[ "$(wc -l < wasm.txt)" -eq 7 ] || { echo "wasm: FAIL: WasmSame printed $(wc -l < wasm.txt) lines, not 7"; exit 1; }

wasmbuild WasmNot
node --no-warnings run.mjs WasmNot.wasm > not.txt 2> not.err || { echo "wasm: FAIL running WasmNot"; cat not.txt not.err; exit 1; }
printf 'THREAD: OutOfMemory\nExec: IOError\n' | cmp -s - not.txt || { echo "wasm: FAIL: WasmNot said:"; cat not.txt not.err; exit 1; }
grep -q 'THREAD and TASK are not available' not.err || { echo "wasm: FAIL: no reason given on stderr"; exit 1; }

echo "wasm: the runtime compiles for WebAssembly; WasmSame prints the same 7 lines as native; a THREAD and an Exec are refused"
