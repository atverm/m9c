#!/bin/sh
# tcp holds the Tcp module (corpus/Tcp.m9) to Python's socket module,
# the peer M9 did not write.  The checks:
#   - octets come back unchanged, both ways, on 1,000 connections open
#     at once, each in a TASK of its own, and on 50 in THREADs;
#   - 8 MB through one connection, by SHA-256;
#   - ReadFull gathers octets sent in pieces, and answers FALSE when
#     the peer closes first;
#   - the read limit raises Timeout after its time and not before, and
#     Accept with nobody coming answers FALSE after its wait;
#   - the peer's address; a write to a peer that left raises Error;
#   - Connect by number and by name, and refused where nobody listens;
#   - the client's Write and ReadFull carry 300,000 octets;
#   - Listen refuses a name, a port in use and a port past 65535, and
#     takes '::'.
# runtime/test/tcpfix/tcpfix.py makes every verdict.  TcpFix.m9 is the
# M9 side, one mode per case.
#
# Sabotage.m9 tcp SHOWS the gate ABLE TO FAIL: tcpfix/sabotage.txt
# lists one break of a copy of corpus/Tcp.m9 or runtime/tcpshim.c per
# property, and each must turn this gate red on its own check.
#
# It uses an m9c built from runtime/gen (lib/freshm9c.sh), or $M9C.
set -e
cd "$(dirname "$0")"

REPO=$(cd ../.. && pwd)
. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
command -v python3 >/dev/null 2>&1 || { echo "tcp: SKIP -- no python3"; exit 0; }

# Sabotage.m9 (kind tcp) hands a folder, a port base and broken copies
# of the library and the runtime.  Alone, the gate uses its own.
W=${TCP_W:-/tmp/m9-tcp}
export TCPFIX_PORT=${TCP_PORT:-18700}
export M9RUNTIME="${M9RUNTIME_OVERRIDE:-$REPO/runtime}"
export M9LIBRARY="${M9LIBRARY_OVERRIDE:-$REPO/corpus}"
rm -rf "$W"; mkdir -p "$W"
( cd "$W" && "$M9C" --make -o tcpfix "$REPO/runtime/test/tcpfix/TcpFix.m9" ) > "$W/build.log" 2>&1 ||
  { cat "$W/build.log"; echo "tcp: FAIL -- TcpFix does not build"; exit 1; }
# TcpTest holds the calls that need no peer.  m9test runs it as well.
# It runs here so that a sabotage of a copy of Tcp.m9 reaches it.
mkdir -p "$W/test"
( cd "$W/test" && "$M9C" --make -o tcptest "$M9LIBRARY/TcpTest.m9" ) > "$W/test/build.log" 2>&1 ||
  { cat "$W/test/build.log"; echo "tcp: FAIL -- TcpTest does not build"; exit 1; }
"$W/test/tcptest" || { echo "tcp: FAIL -- TcpTest"; exit 1; }

# The task case holds 1,000 connections at once, so each side needs
# that many descriptors and some to spare.  A smaller limit that cannot
# be raised gives fewer connections, and the gate says how many.
ulimit -n 4096 2>/dev/null || :
lim=$(ulimit -n)
if [ "$lim" != unlimited ] && [ "$lim" -lt 1300 ]; then
  export TCPFIX_CLIENTS=$((lim - 300))
fi
python3 -I tcpfix/tcpfix.py "$W/tcpfix" || { echo "tcp: FAIL"; exit 1; }
