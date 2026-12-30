#!/bin/sh
# This gate holds Http's URL fetcher against a fixture server:
# redirects, chunked bodies, the licence cookie, and a body framed only
# by the close.
#
# LOCAL BY CONSTRUCTION.  Every shape here was measured on the ICOS
# Carbon Portal first (see corpus/Http.m9's note).  httpfix.py then
# reproduces it, so the gate needs no network and cannot go
# red because a repository is slow.  $M9HTTP_LIVE=1 adds the live
# checks against data.icos-cp.eu for the day someone wants them.
set -e
cd "$(dirname "$0")"

REPO=$(cd ../.. && pwd)
. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
command -v python3 >/dev/null 2>&1 || { echo "SKIP: httpget (no python3)"; exit 0; }

# Sabotage.m9 (kind httpget) hands a folder, a port base and broken
# copies of the library and the runtime; alone the gate uses its own.
OUT=${HTTPGET_W:-/tmp/m9httpget}
B=${HTTPGET_PORT:-18991}
RT=${M9RUNTIME_OVERRIDE:-$REPO/runtime}
rm -rf "$OUT"; mkdir -p "$OUT"
cp httpget.m9 httpfix.py "$OUT/"
export M9RUNTIME="$RT"
export M9LIBRARY="${M9LIBRARY_OVERRIDE:-$REPO/corpus}"
# Compile with -c and then link with gcc by hand.  m9c links m9rt,
# tcpshim and fmtshim on its own but not tlsshim, which needs OpenSSL
# named.  CCFLAGS passed after -- would make m9c stand aside from its
# own -O2 and -flto, which this repository has already paid for once.
( cd "$OUT" && "$M9C" --make -c httpget.m9 -I. >/dev/null )
gcc -O2 -iquote "$RT" "$OUT"/*.o \
    "$RT/m9rt.c" "$RT/tcpshim.c" \
    "$RT/tlsshim.c" -lssl -lcrypto -lm -o "$OUT/httpget" \
  || { echo "FAIL: httpget does not link"; exit 1; }
# httptask makes the limit checks from inside a TASK.  It builds in a
# folder of its own: the link above takes every object in $OUT.
mkdir -p "$OUT/task"
cp httptask.m9 "$OUT/task/"
( cd "$OUT/task" && "$M9C" --make -c httptask.m9 -I. >/dev/null )
gcc -O2 -iquote "$RT" "$OUT"/task/*.o \
    "$RT/m9rt.c" "$RT/tcpshim.c" \
    "$RT/tlsshim.c" -lssl -lcrypto -lm -lpthread -o "$OUT/httptask" \
  || { echo "FAIL: httptask does not link"; exit 1; }

PORT=$B
python3 "$OUT/httpfix.py" $PORT & FIXPID=$!
trap 'kill $FIXPID 2>/dev/null' EXIT INT TERM
i=0
while [ $i -lt 100 ]; do
  python3 - "$PORT" <<'PY' && break
import socket, sys
s = socket.socket()
s.settimeout(0.2)
try:
    s.connect(("127.0.0.1", int(sys.argv[1])))
except OSError:
    sys.exit(1)
PY
  i=$((i + 1))
done
[ $i -lt 100 ] || { echo "FAIL: the fixture server never listened"; exit 1; }

U=http://127.0.0.1:$PORT
checks=0; fails=0
ck () {                      # ck <what> <expected> <got>
  checks=$((checks + 1))
  if [ "$2" = "$3" ]; then
    echo "  ok   $1"
  else
    echo "  FAIL $1"
    echo "        expected: $2"
    echo "        got     : $3"
    fails=$((fails + 1))
  fi
}

ck "a plain body, Content-Length honoured" \
   "status 200 chars 1500" "$("$OUT/httpget" text "$U/plain" | head -1)"

ck "a chunked body, five chunks, one over the read block" \
   "status 200 chars 165547" "$("$OUT/httpget" text "$U/chunked" | head -1)"

ck "a body framed only by the close" \
   "status 200 chars 1500" "$("$OUT/httpget" text "$U/toclose" | head -1)"

# A body that stops short of its framing is a lost connection, not a
# short document (Python: IncompleteRead).  Until 2026-10-02 the first
# of these answered `status 200 chars 10`.
ck "a body shorter than its Content-Length is refused by name" \
   "transport: the body ended before its Content-Length" \
   "$("$OUT/httpget" text "$U/short" || true)"

ck "a chunked body that ends without its last chunk is refused" \
   "transport: the body ended before its last chunk" \
   "$("$OUT/httpget" text "$U/shortchunk" || true)"

ck "and so is one that ends in the middle of a chunk" \
   "transport: the body ended before its last chunk" \
   "$("$OUT/httpget" text "$U/shortmid" || true)"

ck "to a file as well: the status is not answered for half a download" \
   "transport: the body ended before its Content-Length" \
   "$("$OUT/httpget" file "$U/short" '' '' "$OUT/short.bin" || true)"

ck "a RELATIVE redirect carrying the licence cookie" \
   "status 200 chars 1500" "$("$OUT/httpget" text "$U/licence" | head -1)"

ck "and the target REFUSES without it -- so the cookie is the reason" \
   "status 403 chars 0" "$("$OUT/httpget" text "$U/guarded" | head -1)"

ck "an absolute redirect, with the 302 itself chunked" \
   "status 200 chars 1500" "$("$OUT/httpget" text "$U/away" | head -1)"

ck "a redirect loop is refused BY NAME, not followed" \
   "transport: too many redirects" "$("$OUT/httpget" text "$U/loop" || true)"

ck "Accept is sent, and identity is asked for by name" \
   "application/ld+json|identity" \
   "$("$OUT/httpget" text "$U/echo" 'application/ld+json' | tail -1)"

ck "a 404 is REPORTED, not raised" \
   "status 404 chars 0" "$("$OUT/httpget" text "$U/404" | head -1)"
rm -f "$OUT/nf.bin"
ck "a 404 under GetToFile writes nothing (bytes 0)" \
   "status 404 bytes 0" "$("$OUT/httpget" file "$U/404" '' '' "$OUT/nf.bin" | head -1)"
ck "and leaves no file behind" "absent" "$([ -f "$OUT/nf.bin" ] && echo present || echo absent)"

ck "the body is decoded from UTF-8, not from octets" \
   "café — été" "$("$OUT/httpget" text "$U/utf8" | tail -1)"

ck "5 MB to a file, byte for byte" \
   "status 200 bytes 5242880" \
   "$("$OUT/httpget" file "$U/big" '' '' "$OUT/big.bin" | head -1)"
python3 - "$OUT/big.bin" <<'PY' > "$OUT/bigcmp"
import sys
want = bytes((i * 7 + 11) % 251 for i in range(5 * 1024 * 1024))
print("same" if open(sys.argv[1], "rb").read() == want else "DIFFERENT")
PY
ck "and the 5 MB file is what the server sent" "same" "$(cat "$OUT/bigcmp")"

# The peak is one read block, not one download.  5 MB through a
# process that stays small is the whole claim of the streaming form.
RSS=$(/usr/bin/time -f '%M' "$OUT/httpget" file "$U/big" '' '' "$OUT/big2.bin" 2>&1 >/dev/null | tail -1)
if [ "$RSS" -lt 32768 ] 2>/dev/null; then
  echo "  ok   5 MB downloaded in ${RSS} KB of RSS -- the block, not the file"
  checks=$((checks + 1))
else
  echo "  FAIL 5 MB download took ${RSS} KB of RSS"
  checks=$((checks + 1)); fails=$((fails + 1))
fi

# ---- Http.Request: the method, the caller's headers and the body all
# reach the server, and the response's headers come back by name ----
R="$OUT/httpget req"

ck "POST: method, Content-Length, two caller headers and the body arrive" \
   "POST|7|t0k3n|text/plain|hello=1" \
   "$($R POST "$U/reflect" 'hello=1' 'Content-Type: text/plain' 'X-Token: t0k3n' | tail -1)"

ck "and the response headers are read back by name, any case" \
   "hdr yes|31|" "$($R POST "$U/reflect" 'hello=1' 'Content-Type: text/plain' 'X-Token: t0k3n' | sed -n 2p)"

ck "PUT with no body still says Content-Length: 0" \
   "PUT|0|||" "$($R PUT "$U/reflect" | tail -1)"

ck "DELETE reaches the server as DELETE" \
   "DELETE|0|||" "$($R DELETE "$U/reflect" | tail -1)"

# A Host line among the caller's headers replaces the URL's, in any
# case (zarrm9's mcpd asks a loopback server as a public name,
# 2026-10-30).  The URL's host goes out with its port, because the
# port is not http's 80 (RFC 9112 par 3.2).  Until 2026-10-31 the port
# was left off, and each of the first four checks read "1|127.0.0.1".
# The four paths that build a request each get one: Request, GetText
# (and its redirects), and the Client.
HP=${U#http://} ; HP=${HP%%[:/]*}
ck "without a Host line, the URL's host goes out with its port, once" \
   "1|$HP:$PORT" "$($R GET "$U/host" | tail -1)"
ck "GetText sends the port too" \
   "1|$HP:$PORT" "$("$OUT/httpget" text "$U/host" | tail -1)"
ck "an absolute redirect sends the target's host and port" \
   "1|localhost:$PORT" "$("$OUT/httpget" text "$U/tohost" | tail -1)"
ck "and so does a Client" \
   "status 200 1|$HP:$PORT|kept 0" \
   "$("$OUT/httpget" session "$U/host" | tr '\n' '|' | sed 's/|$//')"
ck "a caller's Host line replaces it: exactly one, the caller's" \
   "1|example.org" "$($R GET "$U/host" '' 'Host: example.org' | tail -1)"
ck "and the name in any case" \
   "1|zarr.icos-cp.eu" "$($R GET "$U/host" '' 'X-A: 1' 'host: zarr.icos-cp.eu' | tail -1)"

# An IPv6 literal: the URL's brackets are not part of the address the
# resolver is handed, and they go back on in the Host line (RFC 3986
# par 3.2.2).  Before 2026-10-31 the last colon inside the brackets
# was taken for the port, and the connect failed.  The fixture runs a
# second time on ::1.  A machine without an IPv6 loopback skips this
# by name.
PORT6=$((B+1))
python3 "$OUT/httpfix.py" $PORT6 ::1 & FIX6=$!
# The trap must not fail: under set -e, dash exits 1 when an EXIT
# trap's kill finds a process already gone.
trap 'kill $FIXPID $FIX6 2>/dev/null || :' EXIT INT TERM
i=0
while [ $i -lt 50 ] && kill -0 $FIX6 2>/dev/null; do
  python3 - "$PORT6" <<'PY' && break
import socket, sys
s = socket.socket(socket.AF_INET6)
s.settimeout(0.2)
try:
    s.connect(("::1", int(sys.argv[1])))
except OSError:
    sys.exit(1)
PY
  i=$((i + 1))
done
if kill -0 $FIX6 2>/dev/null && [ $i -lt 50 ]; then
  ck "an IPv6 host goes out in brackets, with its port" \
     "1|[::1]:$PORT6" "$("$OUT/httpget" text "http://[::1]:$PORT6/host" | tail -1)"
  ck "and through Request too" \
     "1|[::1]:$PORT6" "$($R GET "http://[::1]:$PORT6/host" | tail -1)"
else
  echo "  skip IPv6 Host lines: no listener on ::1 here"
fi
kill $FIX6 2>/dev/null || :
trap 'kill $FIXPID 2>/dev/null' EXIT INT TERM
ck "an IPv6 host without its ] is refused by name" \
   "transport: an IPv6 host without its ]" "$("$OUT/httpget" text "http://[::1/host" || true)"

ck "GET through Request is the same GET" \
   "status 200 chars 1500" "$($R GET "$U/plain" | head -1)"

ck "a HEAD answers its headers and does not wait for a body" \
   "status 200 chars 0|hdr |1500|" \
   "$($R HEAD "$U/plain" | head -2 | tr '\n' '|' | sed 's/|$//')"

ck "a 303 after a POST is REPORTED with its Location, not followed" \
   "status 303 chars 0|hdr |0|/plain" \
   "$($R POST "$U/see-other" 'x=1' | head -2 | tr '\n' '|' | sed 's/|$//')"

ck "a POST body goes out as UTF-8 and the body comes back decoded" \
   "POST|15|||café — été" \
   "$($R POST "$U/reflect" 'café — été' | tail -1)"

ck "a chunked response to a POST takes the same decoder" \
   "0123456789abcdefghijklmnopqrstuvwxyz" \
   "$($R POST "$U/chunked-reflect" '0123456789abcdefghijklmnopqrstuvwxyz' | tail -1)"

# One check covers a port's two wishes (2026-09-27).  meta.icos-cp.eu
# answers a SPARQL POST chunked, and the answer is UTF-8 that a parser
# reads, not a printable rendering that turned Křešín into dots.
ck "a chunked POST answer arrives decoded from UTF-8, chunk boundaries inside a character" \
   "Křešín u Pacova" \
   "$($R POST "$U/chunked-reflect" 'Křešín u Pacova' | tail -1)"

# Send a 3 MB body, from a file because an argument stops at 128 KB.
# It is larger than any socket buffer, so it arrives whole only if
# every write went out.  A blocking write(2) on a stream socket
# finishes the buffer on its own.  So SendAll's loop is insurance
# against the short write the API permits, rather than something this
# fixture can provoke.
python3 -c 'print("x" * 3000000, end="")' > "$OUT/big.txt"
ck "a 3 MB POST body arrives whole" \
   "POST|3000000|||" \
   "$($R POST "$U/reflect" "@$OUT/big.txt" | tail -1 | cut -c1-15)"

ck "a 404 to a POST is reported, not raised" \
   "status 404 chars 0" "$($R POST "$U/nowhere" | head -1)"

# Python's MIME parser reads Http.FormBody (cp-kernel's issue 17).  The
# body holds fields as text past ASCII and empty, and a file holding
# the first boundary the builder would try (so it must choose another).
# It also holds a file name with a quote in it, percent-encoded as
# browsers do.
FORM=$("$OUT/httpget" form "$U/form")
ck "a form POSTed whole" "status 200" "$(echo "$FORM" | sed -n 1p)"
ck "a form's type is multipart/form-data" "ct|multipart/form-data" "$(echo "$FORM" | sed -n 2p)"
ck "a text field past ASCII arrives as UTF-8" "field|title|CO₂ at Hyltemossa" "$(echo "$FORM" | sed -n 3p)"
ck "an empty field is a field" "field|empty|" "$(echo "$FORM" | sed -n 4p)"
ck "a file holding the first boundary arrives whole: another boundary was chosen" \
   "file|data|obs.bin|application/octet-stream|35|$(printf 'before\r\n--m9-form-boundary-0\r\nafter' | sha256sum | cut -c1-16)" \
   "$(echo "$FORM" | sed -n 5p)"
ck "a file name with a quote, its type as given" \
   "file|meta|a%22b.json|application/json|8|$(printf '{"k": 1}' | sha256sum | cut -c1-16)" \
   "$(echo "$FORM" | sed -n 6p)"

ck "an empty method is refused by name" \
   "transport: no method" "$($R '' "$U/plain" || true)"

# ---- Http.Client: keep-alive, measured as the server's own count of
# requests on one connection, and the cookie jar's matching rules ----
S="$OUT/httpget session"
K=$U/keep

ck "three GETs on one Client ride one connection" \
   "status 200 req 1|status 200 req 2|status 200 req 3|kept 2" \
   "$($S $K/count $K/count $K/count | tr '\n' '|' | sed 's/|$//')"

ck "a Connection: close from the server ends the kept connection" \
   "status 200 req 1|status 200 req 2 closing|status 200 req 1|kept 1" \
   "$($S $K/count $K/close $K/count | tr '\n' '|' | sed 's/|$//')"

ck "a chunked body's trailer is consumed, so the next response is whole" \
   "status 200 req 1|status 200 req 2 chunked|status 200 req 3|kept 2" \
   "$($S $K/count $K/chunked $K/count | tr '\n' '|' | sed 's/|$//')"

ck "a 204 has no body and the connection stays usable" \
   "status 200 req 1|status 204 |status 200 req 3|kept 2" \
   "$($S $K/count $K/nobody $K/count | tr '\n' '|' | sed 's/|$//')"

ck "a connection the server dropped while idle is retried on a new one" \
   "status 200 req 1|status 200 req 2 dropped after|status 200 req 1|kept 1" \
   "$($S $K/count $K/dropnext $K/count | tr '\n' '|' | sed 's/|$//')"

ck "the one-shot forms still say close: two Requests, two connections" \
   "req 1|req 1" \
   "$( { $R GET $K/count | tail -1; $R GET $K/count | tail -1; } | tr '\n' '|' | sed 's/|$//')"

J=$U/jar
ck "the jar: path, default path, domain, Secure, Max-Age=0, Expires past, foreign domain, no name" \
   "status 200 a=1; b=2; c=3; h=8; r=9" \
   "$($S $J/set $J/show | sed -n 2p)"

ck "a deeper path under /jar still matches; /jarx does not" \
   "status 200 a=1; b=2; c=3; h=8; r=9|status 200 r=9" \
   "$($S $J/set $J/deeper/show $U/jarx/show | sed -n '2,3p' | tr '\n' '|' | sed 's/|$//')"

ck "only the Path=/ cookie reaches the root; /other gets its own" \
   "status 200 r=9|status 200 g=7; r=9" \
   "$($S $J/set $U/show $U/other/show | sed -n '2,3p' | tr '\n' '|' | sed 's/|$//')"

ck "a second Set-Cookie replaces a in place and Max-Age=0 deletes b" \
   "status 200 a=10; c=3; h=8; r=9" \
   "$($S $J/set $J/set2 $J/show | sed -n 3p)"

ck "a fresh Client has an empty jar" \
   "status 200 " "$($S $J/show | sed -n 1p)"

# ---- Http.RequestRetry: a server that is busy for a while.  The
# server counts the requests it saw per key (`ok at request K`), the
# client says how many tries it made, and the two must agree.  Each
# check has a key of its own.  So a rerun of one line means what it
# meant the first time only against a fresh server, and every run of
# this gate starts one. ----
T="$OUT/httpget retry"
ms () { echo $(( ($(date +%s%N) - $1) / 1000000 )); }
between () {                 # between <what> <lo> <hi> <got>
  checks=$((checks + 1))
  if [ "$4" -ge "$2" ] && [ "$4" -le "$3" ]; then
    echo "  ok   $1 ($4 ms)"
  else
    echo "  FAIL $1: $4 ms, expected $2 to $3"
    fails=$((fails + 1))
  fi
}

ck "two 503s and then a 200: three tries, and the server saw three" \
   "status 200 tries 3 ok at request 3" "$($T GET "$U/flaky/a/2" 3 0)"

ck "a 503 that outlives the retries comes back as itself" \
   "status 503 tries 3 busy" "$($T GET "$U/flaky/b/5" 2 0)"

ck "and the server saw exactly the tries: the next request is the fourth" \
   "status 503 tries 1 busy" "$($T GET "$U/flaky/b/5" 0 0)"

ck "a POST is never sent twice on a status" \
   "status 503 tries 1 busy" "$($T POST "$U/flaky/c/1" 3 0)"

ck "a PUT is idempotent and goes again" \
   "status 200 tries 2 ok at request 2" "$($T PUT "$U/flaky/d/1" 3 0)"

# A method goes on the wire as it was written, and `get` is not GET to
# a server.  The 501 is an answer, and not one to ask again for.
ck "a 501 is not tried again" \
   "status 501 tries 1" "$($T get "$U/flaky/dd/1" 3 0 | head -1 | cut -c1-18)"

ck "a 404 is an answer, not a failure: one try" \
   "status 404 tries 1 " "$($T GET "$U/nowhere" 3 0)"

ck "no retries asked: one try" \
   "status 503 tries 1 busy" "$($T GET "$U/flaky/e/1" 0 0)"

t0=$(date +%s%N)
ck "a 429 with Retry-After: 1 is tried again" \
   "status 200 tries 2 ok at request 2" "$($T GET "$U/after/f" 2 0)"
between "and after the second it asked for, not at once" 1000 2500 "$(ms $t0)"

t0=$(date +%s%N)
ck "a Retry-After of an hour is not waited for and not defied" \
   "status 503 tries 1 request 1" "$($T GET "$U/longafter/g" 3 0)"
between "and the answer came back at once" 0 900 "$(ms $t0)"

ck "a 413 that says when to come back is tried again" \
   "status 200 tries 2 ok at request 2" "$($T GET "$U/large/h" 3 0)"

ck "a 413 that does not is the answer" \
   "status 413 tries 1 never" "$($T GET "$U/largeplain/i" 3 0)"

ck "a connection closed without an answer: a GET goes again" \
   "status 200 tries 3 ok at request 3" "$($T GET "$U/drop/j/2" 3 0)"

ck "but a POST does not -- the server may have acted on it" \
   "transport: short response tries 1" "$($T POST "$U/drop/k/1" 3 0 || true)"

ck "a connection never made is tried again, and raised when the tries are out" \
   "transport: connect failed tries 3" "$($T GET "http://127.0.0.1:1/x" 2 0 || true)"

ck "whatever the method: nothing was sent" \
   "transport: connect failed tries 3" "$($T POST "http://127.0.0.1:1/x" 2 0 || true)"

# Send 5 MB against this program's cap of 4 MB.  It would fail the
# same way every time, and it fails AFTER part of an answer arrived.
# RequestRetry draws its line there.
ck "a failure after part of an answer arrived is not tried again" \
   "transport: the document is larger than the cap tries 1" \
   "$($T GET "$U/big" 3 0 || true)"

# Check the backoff: nothing before the first retry, then 0.4 s and
# 0.8 s for a factor of 0.2.  That is 1.2 s in all, and not 2.8 s (a
# wait before the first retry too) nor 0.6 s (the factor not doubled).
t0=$(date +%s%N)
ck "three 503s with a factor of 0.2 s: four tries" \
   "status 200 tries 4 ok at request 4" "$($T GET "$U/flaky/l/3" 3 200)"
between "and 0 + 0.4 + 0.8 seconds of waiting" 1200 2000 "$(ms $t0)"

# Check Http's Stream against the event stream httpfix.py sends.  The
# fixture itself prints the lines NextLine must answer.  The chunks
# split a CRLF and a character's UTF-8, and one line is longer than a
# read.
{ echo "status 200"; python3 "$OUT/httpfix.py" sselines; } > "$OUT/sse.want"
for f in chunked length close; do
  "$OUT/httpget" stream "$U/sse/$f" > "$OUT/sse.$f" 2>&1 || true
  if cmp -s "$OUT/sse.want" "$OUT/sse.$f"; then got=same; else
    got="differs: $(diff "$OUT/sse.want" "$OUT/sse.$f" | cut -c1-80 | head -3)"; fi
  ck "a stream framed by $f, line by line" same "$got"
done
for f in cut cutmid; do
  ck "a stream cut off by the close ($f) is refused by name" \
     "transport: the body ended before its last chunk" \
     "$("$OUT/httpget" stream "$U/sse/$f" 2>&1 | tail -1 || true)"
done
# The fixture waits a second after each line.  The first line must
# arrive before that second is out: a reader that waited for the whole
# body would answer both lines at about 2000 ms.
"$OUT/httpget" stream "$U/sse/slow" at > "$OUT/sse.slow" 2>&1 || true
ck "a slow stream: the status, two lines, the end" \
   "status 200 at at end" "$(sed 's/^at [0-9]*$/at/' "$OUT/sse.slow" | tr '\n' ' ' | sed 's/ $//')"
between "the first line came before the pause" 0 700 "$(sed -n 2p "$OUT/sse.slow" | cut -d' ' -f2)"
between "the second after it" 900 1800 "$(sed -n 3p "$OUT/sse.slow" | cut -d' ' -f2)"

# ---- a Client's time limits (Http.SetTimeout, 2026-11-27) ----
# A fixture of its own serves these: one thread per connection, and on
# LP+1 a listener whose backlog is full, so a connect there waits.
LP=$((B+2))
python3 "$OUT/httpfix.py" limits $LP & LIMPID=$!
trap 'kill $FIXPID $LIMPID 2>/dev/null || :' EXIT INT TERM
i=0
until python3 -c "import socket; socket.create_connection(('127.0.0.1', $LP), 0.2).close()" 2>/dev/null; do
  i=$((i + 1)); [ $i -lt 100 ] || { echo "FAIL: the limits fixture never listened"; exit 1; }
done
L=http://127.0.0.1:$LP
H=http://127.0.0.1:$((LP + 1))
# msof answers the ms at the end of a limit-mode line, outof the rest.
msof () { echo "$1" | sed -n 's/.* ms \([0-9]*\)$/\1/p'; }
outof () { echo "$1" | sed 's/ ms [0-9]*$//'; }

# Each check runs twice: from a thread (httpget's limit mode) and from
# a TASK (httptask).  A task waits in the poller, a thread in the
# socket, so the two are different paths through the shims.
for D in "httpget limit" httptask; do
  case $D in httptask) W="in a TASK" ;; *) W="in a thread" ;; esac
  # $D unquoted: "httpget limit" is the program and its mode
  drv () { "$OUT/"$D "$@"; }

  r=$(drv 300 0 "$H/ok")
  ck "$W: a connect that gets no answer ends at the limit, by name" \
     "transport: connect timed out" "$(outof "$r")"
  between "$W: and it took the limit of 300 ms" 250 1500 "$(msof "$r")"

  # Without a limit the same connect still waits: 0 is no limit, and a
  # new Client has none (`- -' calls no SetTimeout).  The program is
  # started directly, so $! is its PID and the kill ends it.
  for lim in "0 0" "- -"; do
    case $lim in 0*) what="a limit of 0" ;; *) what="a new Client's limits" ;; esac
    "$OUT/"$D $lim "$H/ok" > "$OUT/nolimit" 2>&1 & NLPID=$!
    sleep 1.5
    if kill -0 $NLPID 2>/dev/null; then got=waiting; else got="ended: $(cat "$OUT/nolimit")"; fi
    # The kill finds nothing when the program ended: no `set -e' exit.
    kill $NLPID 2>/dev/null || :; wait $NLPID 2>/dev/null || :
    ck "$W: with $what the connect is still waiting after 1.5 s" waiting "$got"
  done

  r=$(drv 300 0 "https://127.0.0.1:$LP/x")
  ck "$W: a TLS handshake that gets no answer ends at the connect limit" \
     "transport: connect timed out" "$(outof "$r")"
  between "$W: and it took the limit of 300 ms" 250 1500 "$(msof "$r")"

  r=$(drv 0 300 "$L/stall")
  ck "$W: a server that answers nothing ends at the read limit, by name" \
     "transport: read timed out" "$(outof "$r")"
  between "$W: and it took the limit of 300 ms" 250 1500 "$(msof "$r")"

  # This is the danger a read limit brings.  A timeout taken for the
  # close would answer this body, framed by the close, as complete.
  r=$(drv 0 300 "$L/half")
  ck "$W: a body framed by the close that stops is not answered as complete" \
     "transport: read timed out" "$(outof "$r")"

  r=$(drv 0 1000 "$L/drip")
  ck "$W: a limit of 1 s holds each wait, not the whole: four ticks 400 ms apart" \
     "status 200 tick|tick|tick|tick|" "$(outof "$r" | tr '\n' '|' | sed 's/|$//')"
  between "$W: and the whole took more than the limit" 1400 3000 "$(msof "$(echo "$r" | tail -1)")"

  # A request that timed out on a kept connection is not sent again:
  # the server may still be working on it.  The fixture counts the
  # /stallk requests it got, and /count sets the count back to 0.  The
  # next Send makes a fresh connection.
  drv 0 300 "$L/ok" "$L/stallk" "$L/ok" "$L/count" > "$OUT/kept" 2>&1 || :
  ck "$W: a kept connection: ok, read timed out, ok on a fresh one, 1 stall seen" \
     "status 200 ok|transport: read timed out|status 200 ok|status 200 1" \
     "$(while read -r ln; do outof "$ln"; done < "$OUT/kept" | tr '\n' '|' | sed 's/|$//')"
  between "$W: and the stall took one limit, not two" 250 550 "$(msof "$(sed -n 2p "$OUT/kept")")"
done

# ---- a refused certificate says so (0.34.0) ----
# A TLS server whose certificate nobody trusts: SSL_CERT_FILE names a
# file of no certificate.  Until 0.34.0 the refusal read "connect
# failed", like a server that is down.
if command -v openssl >/dev/null 2>&1; then
  CP=$((B+4))
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=localhost \
    -keyout "$OUT/tlskey.pem" -out "$OUT/tlscert.pem" >/dev/null 2>&1
  python3 - "$CP" "$OUT/tlscert.pem" "$OUT/tlskey.pem" <<'PY' & TLSPID=$!
import socket, ssl, sys
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(sys.argv[2], sys.argv[3])
ls = socket.create_server(("127.0.0.1", int(sys.argv[1])))
for _ in range(2):
    c, _a = ls.accept()
    try:
        ctx.wrap_socket(c, server_side=True).close()
    except (ssl.SSLError, OSError):
        c.close()
PY
  trap 'kill $FIXPID $LIMPID $TLSPID 2>/dev/null || :' EXIT INT TERM
  i=0
  until python3 -c "import socket; socket.create_connection(('127.0.0.1', $CP), 0.2).close()" 2>/dev/null; do
    i=$((i + 1)); [ $i -lt 100 ] || { echo "FAIL: the TLS fixture never listened"; exit 1; }
  done
  r=$(SSL_CERT_FILE=/dev/null SSL_CERT_DIR=/dev/null "$OUT/httpget" limit 0 0 "https://localhost:$CP/x" 2>&1 || :)
  case "$(outof "$r")" in
    "transport: certificate refused: localhost: "*certificate*) got=refused ;;
    *) got="$(outof "$r")" ;;
  esac
  ck "a certificate not trusted is refused by name, with OpenSSL's reason" refused "$got"
  kill $TLSPID 2>/dev/null || :; wait $TLSPID 2>/dev/null || :
else
  echo "  SKIP the refused certificate (no openssl command)"
fi

if [ "${M9HTTP_LIVE:-0}" = "1" ]; then
  D=$("$OUT/httpget" text 'https://doi.org/10.18160/JZ2X-GZGU' 'application/ld+json' | head -1)
  ck "LIVE: a DOI over TLS, cross-host redirect, chunked" "status 200 chars 63908" "$D"
else
  echo "  SKIP live Carbon Portal checks (set M9HTTP_LIVE=1)"
fi

echo "httpget: $checks checks, $fails failed"
[ "$fails" -eq 0 ]
