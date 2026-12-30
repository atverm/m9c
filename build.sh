#!/bin/sh
# Build m9c and the M9 runtime library from a source tree.
#
# This is the whole build.  It is a shell script and not a Makefile
# because there are twenty-odd translation units in a fixed order.
# The incremental case is one rule: an object is compiled again when
# its key moves (below, at $OUT/obj).
#
#   ./build.sh              build into ./out
#   ./build.sh DESTDIR      also install under DESTDIR
#   ./build.sh --install DESTDIR
#                           install what ./build.sh built into ./out,
#                           without building it again (packaging: the
#                           packagings build, then install; until 0.29.1
#                           their install step built everything twice)
#   ./build.sh --fill-cache DESTDIR
#                           fill DESTDIR/usr/lib/m9/cache with the
#                           library compiled, with the m9c installed
#                           there (docs/run-cache-plan.md).  It is a
#                           step of its own because the cache's stamp
#                           names the m9c binary: a packager that
#                           strips m9c runs this after the strip.
#
# The bootstrap question, stated plainly: this builds m9c from the C
# in runtime/gen, which is checked in.  That C was produced by m9c
# itself and reproduces byte for byte (runtime/test/bootstrap.sh), so
# a source tree needs a C compiler and nothing else: no FPC, no
# previous m9c.  The FPC host tooling in host/fpc is the historical
# bootstrap and the differential oracle; it is not needed to build.
set -e
cd "$(dirname "$0")"

CC=${CC:-cc}
# THE PACKAGE'S CACHE.  The installed m9c compiles every module of the
# library, as a script's first run would, into the directory it looks
# in beside the sources.  Both forms: the objects --run links and the
# shared objects --cell loads.  The C compiler is the one a user's m9c
# calls when CC is unset, so the keys match theirs; the runtime's
# headers come from this tree, the same file the package installs.
# fill_source LIBDIR prints the program that imports every module of
# LIBDIR.  A program MODULE (Lsp, M9fmt, M9elide) is left out: it exports
# nothing and an IMPORT of one is refused since 0.28.1.  The rehearsal
# of that release found it, in every family.
fill_source () {
  echo "MODULE FillAll ;"
  echo "(* every module of the library, for m9c --fill-cache *)"
  for f in "$1"/*.m9; do
    if grep -Eq '^([A-Z]+ )*DEFINITION MODULE ' "$f"; then
      m=${f##*/}; echo "IMPORT ${m%.m9} ;"
    fi
  done
  echo "BEGIN"
  echo "END FillAll."
}
# --fill-source LIBDIR prints that program, for the pkgcache gate.
if [ "${1:-}" = --fill-source ]; then
  fill_source "${2:?--fill-source wants a library directory}"
  exit 0
fi
if [ "${1:-}" = --fill-cache ]; then
  D=${2:?--fill-cache wants DESTDIR}
  # every module installed: the library, as LIBRARY below names it
  F=$(mktemp -d)
  fill_source "$D/usr/lib/m9" > "$F/FillAll.m9"
  for form in --run --cell; do
    env -u CC M9LIBRARY="$D/usr/lib/m9" M9RUNTIME="$(pwd)/runtime" \
      "$D/usr/bin/m9c" --fill-cache "$D/usr/lib/m9/cache" $form "$F/FillAll.m9"
  done
  rm -rf "$F"
  find "$D/usr/lib/m9/cache" -type d -exec chmod 755 {} +
  find "$D/usr/lib/m9/cache" -type f -exec chmod 644 {} +
  exit 0
fi
# A packager's flags are HONOURED, all three of them.  dpkg-buildpackage
# and rpmbuild export CFLAGS, CPPFLAGS and LDFLAGS (hardening lives in
# CPPFLAGS' -D_FORTIFY_SOURCE and LDFLAGS' -z now).  lintian flagged m9c
# for missing exactly those two, because only CFLAGS was read.  The C
# standard is ours and stays outside them.
CFLAGS=${CFLAGS:--O2}
# On x86-64 the C compiler is told -mno-mmx, as m9c tells it (FpWords
# in corpus/M9c.m9 says why).  The word is ours, and it is added to a
# packager's CFLAGS too.
case "$($CC -dumpmachine 2>/dev/null)" in
  x86_64*|amd64*) CFLAGS="$CFLAGS -mno-mmx" ;;
esac
CPPFLAGS=${CPPFLAGS:-}
LDFLAGS=${LDFLAGS:-}
OUT=${OUT:-out}
INSTALL_ONLY=
if [ "${1:-}" = --install ]; then
  INSTALL_ONLY=1
  DESTDIR=${2:?--install wants DESTDIR}
else
  DESTDIR=${1:-}
fi

WARN="-std=c11 -Wall -Wextra -Werror -Wno-unused-label -Wno-unused-parameter"
# Apple's cc is clang, which warns by default about two things the
# generated C does on purpose (a parenthesised comparison, a FOR
# variable assigned to itself) and gcc does not.  After -Wall, because
# clang's -Wall turns them back on.
# And macOS ships no OpenSSL headers, so tlsshim.c needs telling where
# Homebrew's are.  The script names the same two places m9c looks
# (OsslDir), and only when the packager's CPPFLAGS have not already
# said.
case $(uname -s) in
  Darwin)
    WARN="$WARN -Wno-parentheses-equality -Wno-self-assign"
    case "$CPPFLAGS" in
      *openssl*) ;;
      *) for d in /opt/homebrew/opt/openssl@3 /usr/local/opt/openssl@3; do
           if [ -f "$d/include/openssl/ssl.h" ]; then
             CPPFLAGS="$CPPFLAGS -I$d/include"; break
           fi
         done ;;
    esac ;;
esac

# COMPILER lists the modules m9c itself is made of, in dependency
# order.
COMPILER="DynStr Io Lex M9f Ast Parse Print Text System Core Sem Gen Doc DynUtf Review ExplainTab Explain M9c"

# LIBRARY lists everything else a program may import: the standard
# library, shipped as source.  M9 has no binary module format: the .m9
# IS the interface, and a second one could disagree with it.  Lsp and
# M9fmt are PROGRAMS, shipped the same way so that
# `m9c --make -o m9lsp Lsp` works against the installed library.
# 0.4.1's changelog said it did, and /usr/lib/m9 of that release held
# no Lsp.m9: the claim had no gate.  debian/tests/compile-a-program
# builds both now.
LIBRARY="DynStr Io Lex M9f Ast Parse Print Text Fmt Core Sem Gen ExplainTab Explain \
         Json JsonUtf Chars DynUtf Tsk Chan Jobs Sup Dict Faults Mat Math Bits Sort Seq Check Arrays Numeric NumpyExact Png Jpg Time Logger Syslog Http HttpServer OpenApi ApiSpec \
         Arrow Doc Review \
         NetCDF Grib Csv Delim Zip Pg Sqlite Sparql Llm Rdf Regex Xml Hash Smtp Tcp Rsa Map Geom GeoJson PlotSpec Proj Tiff Stats System Frame Parquet NbCells NbShow \
         Plot ZarrStore Zarr Diag Lsp M9fmt M9elide"

if [ -n "$INSTALL_ONLY" ]; then
  # An install from nothing would put a missing or an old m9c into the
  # package.  Built first, by `./build.sh', or refused.
  for f in "$OUT/m9c" "$OUT/libm9rt.a"; do
    [ -f "$f" ] || { echo "build.sh: --install: $f is not built; run ./build.sh first" >&2; exit 1; }
  done
  echo "installing what $OUT holds ($(wc -c < "$OUT/m9c") bytes of m9c)"
else
mkdir -p "$OUT"

# EVERY FILE IS COMPILED ON ITS OWN, IN PARALLEL, AND THE OBJECTS ARE
# KEPT in $OUT/obj (2026-12-18).  One cc call over all of them took
# most of a minute after an edit of one module; Sem.c alone takes 11 s
# at -O2 (docs/arm64-backend-plan.md, step 0).  An object is compiled
# again when its key moves.  The key holds the C file, every header
# of the runtime and of runtime/gen, the C compiler's version line and
# the flags.  The headers go in whole: a generated header includes
# others, and a key that missed one would keep a stale object.
# M9JOBS says how many at once; the default is one per core.  A
# packaging build starts from an empty $OUT, so it compiles everything,
# as before.
#
# The TLS half of csock (OpenSSL) is a member of the archive since
# 0.12.  Http binds its four symbols unconditionally.  So a program
# making any request, over plain http too, failed to link against the
# packaged archive on undefined tls_connect/read/write/close
# (2026-09-28).  The archive therefore needs OpenSSL's headers to
# build and its libraries to link against, and the packages say so
# (libssl-dev / openssl-devel / openssl).  m9c's flagless line adds
# -lssl -lcrypto as-needed.
O=$OUT/obj
mkdir -p "$O"
JOBS=${M9JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}
CCV=$($CC --version 2>/dev/null | head -1)
HDRS=$(cat runtime/*.h runtime/gen/*.h | cksum)
export CC CCV CPPFLAGS CFLAGS WARN HDRS O
cat > "$O/cc1.sh" <<'CC1'
#!/bin/sh
# cc1.sh FILE.c compiles one object of build.sh into $O, unless the
# key beside the object says nothing it reads has moved.
f=$1
m=$(basename "$f" .c)
key=$( { printf '%s\n' "$CC" "$CCV" "$CPPFLAGS" "$CFLAGS" "$WARN" "$HDRS"; cat "$f"; } | cksum)
if [ -f "$O/$m.o" ] && [ "$(cat "$O/$m.key" 2>/dev/null)" = "$key" ]; then exit 0; fi
rm -f "$O/$m.key"
# shellcheck disable=SC2086
$CC $CPPFLAGS $CFLAGS $WARN -iquote runtime -iquote runtime/gen -c "$f" -o "$O/$m.o" || exit 1
echo "$key" > "$O/$m.key"
CC1

echo "building m9c and libm9rt.a ($JOBS at once) ..."
SRC=""
OBJ=""
for m in $COMPILER; do SRC="$SRC runtime/gen/$m.c"; OBJ="$OBJ $O/$m.o"; done
# shellcheck disable=SC2086
printf '%s\n' runtime/m9rt.c runtime/tcpshim.c runtime/fmtshim.c runtime/tlsshim.c $SRC |
  xargs -P "$JOBS" -n 1 sh "$O/cc1.sh"
# shellcheck disable=SC2086
$CC $CFLAGS "$O/m9rt.o" $OBJ $LDFLAGS -lm -o "$OUT/m9c"
rm -f "$OUT/libm9rt.a"
ar rcs "$OUT/libm9rt.a" "$O/m9rt.o" "$O/tcpshim.o" "$O/tlsshim.o" "$O/fmtshim.o"

echo "built $OUT/m9c ($(wc -c < "$OUT/m9c") bytes) and $OUT/libm9rt.a"
fi

[ -n "$DESTDIR" ] || exit 0

echo "installing into $DESTDIR ..."
install -d "$DESTDIR/usr/bin" "$DESTDIR/usr/lib/m9" \
           "$DESTDIR/usr/include/m9" "$DESTDIR/usr/share/man/man1" \
           "$DESTDIR/usr/share/doc/m9"

install -m 755 "$OUT/m9c"        "$DESTDIR/usr/bin/m9c"
install -m 644 "$OUT/libm9rt.a"  "$DESTDIR/usr/lib/libm9rt.a"
install -m 644 runtime/m9rt.h    "$DESTDIR/usr/include/m9/m9rt.h"
# Install the runtime as SOURCES too, for `m9c --cell' (the notebook
# session).  That compiles it position-independent and builds the
# session host.  The sources get their own tree, NOT beside the header
# in include/m9.  There they would win over the archive, and every
# flagless link would compile them.
install -d "$DESTDIR/usr/share/m9/runtime"
for f in m9rt.h m9wasm.h m9rt.c m9powfive.h m9powten.h tcpshim.c fmtshim.c tlsshim.c m9session.c pgshim.c sqliteshim.c sha256shim.c; do
  install -m 644 "runtime/$f" "$DESTDIR/usr/share/m9/runtime/$f"
done

# The standard library, as M9 SOURCE.  m9c searches /usr/lib/m9 last,
# so an installed compiler finds these without anyone setting a
# variable.  An installed compiler that cannot find its own library
# is a compiler nobody installs twice.
for m in $LIBRARY; do
  install -m 644 "corpus/$m.m9" "$DESTDIR/usr/lib/m9/$m.m9"
done

# The generated module reference.  debian/control used to Suggest an
# m9-doc package that nothing built; the reference ships in m9
# itself instead, which is one fewer thing to be wrong about.
install -d "$DESTDIR/usr/share/doc/m9/modules"
for f in docs/modules/*.md; do
  install -m 644 "$f" "$DESTDIR/usr/share/doc/m9/modules/"
done

install -m 644 LICENSE           "$DESTDIR/usr/share/doc/m9/LICENSE"
install -m 644 man/m9c.1         "$DESTDIR/usr/share/man/man1/m9c.1"
# The report, pools.md and the VS Code extension are in the private
# development tree and the release tarball, NOT in the public
# atverm/m9c (corpus, host/fpc, runtime, the man page and the module
# reference only; decided 2026-08-30).  An install from that tree says
# what it is not installing instead of failing on the first of them.
for d in docs/M9-report.md docs/pools.md docs/bench.md docs/diagnose.md; do
  if [ -f "$d" ]; then install -m 644 "$d" "$DESTDIR/usr/share/doc/m9/$(basename "$d")"
  else echo "note: no $d in this tree; not installed"; fi
done
# The agent skills, so `m9c --guide` can name a copy of the m9c in
# hand rather than a web page of another version (0.28.1).
if [ -d skills ]; then
  for s in skills/*/; do
    s=${s%/}
    install -d "$DESTDIR/usr/share/m9/$s"
    for f in "$s"/*; do
      [ -f "$f" ] && install -m 644 "$f" "$DESTDIR/usr/share/m9/$f"
    done
  done
  install -m 644 skills/README.md "$DESTDIR/usr/share/m9/skills/README.md"
fi
if [ -d tools/vscode-m9 ]; then
# The VS Code extension gives syntax highlighting plus docstring hovers
# and completion (fed by m9c --doc), and m9c's diagnostics, for .m9 and
# .m9f.  Extensions are per-user, so the package ships the files and
# the user links them in once:
#   ln -s /usr/share/m9/vscode-m9 ~/.vscode/extensions/atverm.m9-lang-0.2.0
# (or ~/.vscode-server/extensions for VS Code Remote).  README.deb
# in the directory says the same thing.
install -d "$DESTDIR/usr/share/m9/vscode-m9/syntaxes" "$DESTDIR/usr/share/m9/vscode-m9/images"
for f in package.json extension.js language-configuration.json language-configuration-m9f.json; do
  install -m 644 "tools/vscode-m9/$f" "$DESTDIR/usr/share/m9/vscode-m9/$f"
done
install -m 644 tools/vscode-m9/syntaxes/*.json \
    "$DESTDIR/usr/share/m9/vscode-m9/syntaxes/"
# Install the M9 mark: the extension's icon and a .m9 file's
# (tools/MkLogo.m9).
install -m 644 tools/vscode-m9/images/* "$DESTDIR/usr/share/m9/vscode-m9/images/"
printf '%s\n' \
  "To use the M9 VS Code extension from this package:" \
  "  ln -s /usr/share/m9/vscode-m9 ~/.vscode/extensions/atverm.m9-lang-0.2.0" \
  "(use ~/.vscode-server/extensions under VS Code Remote), then reload" \
  "VS Code.  Hovers, completion and diagnostics use /usr/bin/m9c; point" \
  "m9.includePaths at your build directory for cross-module docs." \
  > "$DESTDIR/usr/share/m9/vscode-m9/README.deb"
else
  echo "note: no tools/vscode-m9 in this tree; the extension is not installed"
fi
# The Jupyter kernel (since 0.15.0) is a Python wrapper around m9c,
# per-user like the editor extension.  The package ships the files,
# and the user registers the kernel once with
#   /usr/share/m9/jupyter/install.sh        (or install.sh --uv)
# Its highlighting extension installs with pip from highlight/.
if [ -d tools/jupyter ]; then
  ( cd tools/jupyter &&
    find . -type f ! -name '.gitignore' ! -path '*/node_modules/*' \
         ! -path '*/__pycache__/*' ! -path '*/.ipynb_checkpoints/*' \
         ! -path './highlight/src/*' \
         ! -name 'package-lock.json' ! -name 'tsconfig.json' ) |
  while read -r f; do
    install -d "$DESTDIR/usr/share/m9/jupyter/$(dirname "$f")"
    install -m 644 "tools/jupyter/$f" "$DESTDIR/usr/share/m9/jupyter/$f"
  done
  chmod 755 "$DESTDIR/usr/share/m9/jupyter/install.sh"
else
  echo "note: no tools/jupyter in this tree; the Jupyter kernel is not installed"
fi

echo "installed"
