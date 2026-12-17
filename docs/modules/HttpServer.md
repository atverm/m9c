# HttpServer

HttpServer is an HTTP/1.1 server for a program to carry: a route
table, a pool of worker threads, and the protocol held to RFC 9112
with every limit named (docs/httpserver-plan.md).

A route is DATA (method, path, status, content type, body,
summary) or a HANDLER, a procedure value that answers a Request
with a Response.  The same table that answers requests describes
the API: OpenApi reads it back through the accessors below, so the
server cannot disagree with its own documentation.

Run's shape is the zarr proxy's, measured there before it was
lifted: ONE thread accepts and N workers take connections from a
ring guarded by a MONITOR whose bound procedures hold the lock for
the ring arithmetic only.  Each request is read and answered in
its own scratch pool, and a connection is closed in FINALLY on
every path.  A full ring is answered 503 with Retry-After by the
accepting thread; it never grows.

A HANDLER MAY RAISE ValueRange, and a handler that raises nothing
fits the type as well (report par 2.2.3).  Anything that escapes
it costs that one request a 500 and is counted; it never costs the
process.  That covers ValueRange, and IndexError, Overflow,
OutOfMemory and Poisoned, which the checker does not account for.
A handler that crashes inside a monitor of the program's poisons
it (report par 6): every later request through it is a 500, until
the program rebuilds it with a [RESET] procedure, as SrvFix's
/count does.  A procedure
value cannot capture.  So a handler's context is module state the
program sets before Run (read-only from then on), state behind the
program's own MONITOR, or state indexed by Request.worker.
Request.worker is the number of the worker serving it
(0 .. workers - 1).  One database connection per worker is an
array of them.

THE ROUTER IS FROZEN before Run (Freeze) and only read after, so
the workers share it without a lock.  Nothing in the language
checks that a value lent to a thread is safe to share yet (the
owed SHARABLE rule).  Freeze is the run-time half of that promise:
AddRoute and AddHandler raise Frozen after it, and Run refuses a
router that is not frozen.

Config bounds what a request may be, and each limit is answered by
its status: a request line over lineMax 414, a header block over
headerMax 431, a body over bodyMax 413, a header block not
finished within headerMs of its first byte 408.  A request is
refused 400 when it is not HTTP: a malformed request line, a
header line without a name or with a blank before its colon, a
folded header, an HTTP/1.1 request without exactly one Host,
Content-Length beside Transfer-Encoding, two Content-Lengths, a
length that is not digits.  A version other than 1.0 or 1.1 is
505; a transfer coding other than chunked is 501, as is a method
the server does not know.  Every refusal closes the connection
after a lingering read, so the client sees the status and not a
reset.

Pipelined requests are answered in order.  Request bodies are read
whole, by length or by chunks.  `Expect: 100-continue` is answered
100 before the body is read.  HEAD is answered from the GET route
with the body left off.  A response's header lines are checked
when it is written: a line holding a carriage return, or one that
is not `name: value`, turns the response into a 500, so a handler
cannot inject a header.

A RESPONSE IS A BODY, A FILE OR A STREAM (stage 2):
- a body in memory (Reply, ReplyBytes) is GZIPPED under four
  conditions.  The client's Accept-Encoding takes gzip (q above 0,
  by name or by the star).  The body is at least gzipMin octets.
  Its type is text, JSON, XML, JavaScript or SVG.  And the handler
  set no Content-Encoding of its own.  Such a response says Vary:
  Accept-Encoding either way.  The same body gives the same octets
  every time (Zip.Gzip writes no time);
- a FILE (ReplyFile, or every path under an AddFiles prefix) is
  sent in pieces as it is read, never whole in memory, with
  Accept-Ranges: bytes.  A GET with one byte range (bytes=A-B,
  A- or -N) is answered 206 with Content-Range.  A range the file
  cannot satisfy is answered 416 with Content-Range: bytes */size.
  Several ranges, a malformed one, another unit, or an If-Range
  (there are no validators to compare it with) are answered with
  the whole file, which RFC 9110 permits.  Files are not gzipped;
- a STREAM (ReplyStream) is a Producer called for part 0, 1, 2 ...
  until it answers the empty string.  Each part is sent as it
  comes: chunked to HTTP/1.1, and to HTTP/1.0 without a length,
  with the connection closed to end it.  A producer that raises
  after the head was sent cannot be answered 500.  The connection
  is closed without the last chunk, so the client sees the body
  cut short, and the fault is counted.
HEAD is answered with the head GET would get (the gzipped length,
the range's length, the stream's Transfer-Encoding) and no body.

OPERATIONS (stage 3).  Run listens at Config.bind, a numeric
address (loopback by default: TLS and the outside world belong to a
reverse proxy in front).  SIGTERM and SIGINT, or Stop, end it
gracefully.  The accepting thread stops within a quarter of a
second.  Connections already accepted are served, a request in
flight is answered with Connection: close, an idle kept connection
is closed, and Run returns Stopped with its counts.  Request.client
is the peer, unless the peer is one of Config.trusted, a reverse
proxy.  Then it is the right-most address in X-Forwarded-For that
is not a trusted proxy itself.  With Config.accessLog every request
answered, refusals included, is one line through Logger.Msg at
Info: `http method=GET path=/x status=200 bytes=512 ms=3
client=10.0.0.7 worker=2`.  The line stays whole even when every
worker logs at once.

CONNECTIONS AS TASKS (Config.tasks, 2026-11-02; stage 3 of
docs/task-plan.md).  Each accepted connection gets a TASK of its
own, up to Config.maxOpen at once; over it the answer is 503, as
for a full ring.  A connection waiting for its next request parks
in the poller and holds no thread, so 10,000 kept connections cost
memory, not threads.  workers keeps its meaning for a handler: at
most that many run at once, and each holds a worker's number
(Request.worker) from the handler to the last octet sent.  So one
database connection per worker is still right.  A refusal before
any handler ran logs worker=-1.  On Windows a TASK is a THREAD,
so there tasks is for tests, not for 10,000 connections.

SILENT CONNECTIONS HOLD THE WORKER THREADS.  Without tasks a
connection has a worker thread from its accept to its close.  A
client that connects and sends nothing holds that worker for
headerMs, 10 s by default.  So `workers' silent connections make
the server answer nobody for that long, /health included.  A
server open to clients it does not know sets Config.tasks, where a
silent connection parks and holds no worker, or stands behind a
reverse proxy that reads the request first.  Four agents in two
blind trials each found this by their own checks (2026-11-19 and
20).

A BODY TAKES THE MEMORY OF WHAT HAS ARRIVED.  The buffer of a
request body starts at 64 KB or the body's length, whichever is
less, and doubles as the octets come, up to bodyMax.  A
Content-Length or a chunk size is a claim, and a claim allocates
nothing.  Until 2026-11-20 a chunked body took bodyMax at once and
a Content-Length its whole length: with a 64 MB limit two requests
that sent no body took a service from 21 MB to 143 MB.

### EXCEPTION BindError

_(documented with the group below)_

### EXCEPTION Frozen

Frozen reports a route added after Freeze; path is the
route's.

### CONST Drained

maxConn connections were accepted
and answered, or the listener
ended.

### CONST ListenFail

the port could not be bound

### CONST BadConfig

a Config value outside its range

### CONST NotFrozen

Run was handed a router not frozen

### CONST Stopped

Run was told to stop (SIGTERM,
SIGINT or Stop), and every request
in flight was answered.

### CONST MaxWorkers

_(undocumented)_

### CONST MaxQueue

_(undocumented)_

### TYPE Router

opaque; lives in a POOL

### TYPE Request

_(undocumented)_

- `method : STR` -- as sent: GET, POST, ...
- `target : STR` -- the request target as sent
- `path : STR` -- the target up to '?'
- `query : STR` -- after '?', or ''
- `version : STR` -- HTTP/1.1 or HTTP/1.0
- `headers : STR` -- the header lines as `name: value`,
  one per line, line feeds between.
  This is Http's convention; read
  them with Header.
- `body : SLICE OF BYTE` -- the whole body, de-chunked
- `peer : STR` -- the socket peer's numeric address
- `client : STR` -- the client's address: the peer's, or
  the address X-Forwarded-For names
  when the peer is a trusted proxy
  (Config.trusted)
- `worker : I64` -- 0 .. workers - 1

### TYPE Producer

A Producer answers a stream's parts: part 0, 1, 2 ... of the
answer to req, and the empty string after the last.  It has no
capture: a producer finds what it needs in req (its query, its
worker) and in module state.

### TYPE Response

_(undocumented)_

- `status : I64`
- `ctype : STR` -- Content-Type; '' sends none
- `text : STR` -- the body as text, sent as UTF-8 ...
- `data : SLICE OF BYTE` -- ... or as these octets, if binary
- `binary : BOOL`
- `headers : STR` -- more header lines, `name: value`,
  line feeds between; WithHeader
- `close : BOOL` -- close the connection after it
- `file : STR` -- a file to send instead, '' for none:
  ReplyFile
- `stream : OPT Producer` -- parts to send instead: ReplyStream

### TYPE Handler

_(undocumented)_

### TYPE Config

_(undocumented)_

- `port : I64` -- The server listens on 127.0.0.1: the
  runtime's contract.  A reverse proxy
  faces out.
- `workers : I64` -- 1 .. MaxWorkers.  With tasks, set it to
  the requests expected at once: a
  connection that waits for a worker's
  number waits in a monitor, and each
  request's end wakes every one waiting.
  64 connections on 8 took 164 us of CPU
  a request on host1, on 64 took 64 us
  (2026-11-03).
- `queue : I64` -- accepted connections waiting for a
  worker, 1 .. MaxQueue.  Over it, the
  answer is 503.
- `backlog : I64` -- the kernel's listen backlog
- `maxConn : I64` -- stop after this many connections;
  0 = never (a gate bounds a run)
- `lineMax : I64` -- request line, octets
- `headerMax : I64` -- request line and header block
- `bodyMax : I64` -- request body, octets
- `idleMs : I64` -- a kept connection's silence
- `headerMs : I64` -- first byte to end of header block
- `perConn : I64` -- requests on one connection
- `gzipMin : I64` -- a body this long or longer is gzipped
  for a client that takes gzip; 0 never
- `bind : STR` -- the numeric address to listen at:
  127.0.0.1 (the default), 0.0.0.0,
  ::1 or :: (v6 and v4 both)
- `trusted : STR` -- proxies' numeric addresses, commas
  between: X-Forwarded-For is believed
  only from these; '' believes none
- `accessLog : BOOL` -- one Logger Info line a request
- `signals : BOOL` -- SIGTERM and SIGINT stop Run gracefully
  (the default); FALSE leaves them be
- `keepBytes : I64` -- the large freed blocks each worker
  keeps for its next request; 0 (the
  default) keeps none.  A worker gives
  them back when the ring is empty.
  System.KeepAtMost says more.
- `tasks : BOOL` -- serve each connection in a TASK of its
  own instead of on a worker thread;
  FALSE (the default) keeps the
  threads.  workers is then how many
  handlers run at once.
- `maxOpen : I64` -- with tasks, the connections open at
  once; over it, the answer is 503.
  10,000 by default.  Such a server
  wants a backlog of thousands too:
  with 128, Linux drops a burst's SYNs,
  and each costs its client a second.
- `only4xx : BOOL` -- answer 400 where the server would
  answer 505 (an HTTP version it does
  not speak) or 501 (a transfer coding
  or a method it does not know).  The
  RFC's codes are the default.  A
  service whose contract allows no 5xx
  for what a client sent sets this:
  two agents copied this module to
  change those lines (2026-11-19).

### TYPE Stats

_(undocumented)_

- `connections : I64` -- accepted
- `busy : I64` -- answered 503 by the accepting thread
- `requests : I64` -- answered by a worker
- `faults : I64` -- handlers that raised: 500
- `s2xx, s3xx, s4xx, s5xx : I64`
- `bytesOut : I64` -- response bodies, octets

### NewRouter (VAR pool: POOL) : PTR Router IN pool

NewRouter answers an empty route table.  Routes are added in
order and matched in order, so the first route whose method and
path agree wins.  There is no most-specific rule to reason about,
and a shadowed route is visible by reading down the calls that
built it.

### AddRoute (VAR r: PTR Router ; RO KEPT method: STR ; RO KEPT path: STR ; status: I64 ; RO KEPT ctype: STR ; RO KEPT body: STR ; RO KEPT summary: STR) RAISES Frozen

AddRoute adds a DATA route: the same answer every time.  The
router keeps the slices, not copies: the caller's strings must
outlive the router.  Json.Parse already has that contract with
its source.

### AddHandler (VAR r: PTR Router ; RO KEPT method: STR ; RO KEPT path: STR ; h: Handler ; RO KEPT ctype: STR ; RO KEPT summary: STR) RAISES Frozen

AddHandler adds a HANDLER route: h answers every request whose
method is method and whose path is path exactly.  ctype and
summary describe the route to OpenApi (status 200).  The Response
h answers says what is sent.

### AddPrefix (VAR r: PTR Router ; RO KEPT method: STR ; RO KEPT prefix: STR ; h: Handler ; RO KEPT ctype: STR ; RO KEPT summary: STR) RAISES Frozen

AddPrefix works as AddHandler, for every path that BEGINS with
prefix.

### AddFiles (VAR r: PTR Router ; RO KEPT prefix: STR ; RO KEPT dir: STR ; RO KEPT summary: STR) RAISES Frozen

AddFiles answers GET and HEAD of every path under prefix with the
file of that name under dir, its type by TypeOf.  The rest of the
path is percent-decoded (strictly: bad UTF-8 is 404) and given to
the file system as UTF-8.  dir, like every Io path, is octets, a
character a byte.  The name must be NAMES: no empty segment, none
beginning with a dot, and no control character, backslash or
colon.  The dot rule refuses .. and every hidden file at once.  A
path ending in / names its index.html.  A directory is 404: there
are no listings.

### Freeze (VAR r: PTR Router)

Freeze closes the table to more routes.  Run requires it.

### RouteCount (r: PTR Router) : I64

RouteCount answers how many routes were added.  This and the
five accessors below are the READ-BACK half of the module's
claim: the table that answers requests is the same table
OpenApi.Document walks to describe them, so the server cannot
disagree with its own documentation.  OpenApi imports this
module and nothing else of ours.  It is an ordinary client with
no privileged access, and that makes the claim checkable rather
than a promise.

### RouteMethod (r: PTR Router ; i: I64) : STR RAISES IndexError

_(undocumented)_

### RoutePath (r: PTR Router ; i: I64) : STR RAISES IndexError

_(undocumented)_

### RouteStatus (r: PTR Router ; i: I64) : I64 RAISES IndexError

_(undocumented)_

### RouteType (r: PTR Router ; i: I64) : STR RAISES IndexError

_(undocumented)_

### RouteSummary (r: PTR Router ; i: I64) : STR RAISES IndexError

RouteMethod, RoutePath, RouteStatus, RouteType and RouteSummary
answer the five fields of route i, one accessor each because M9
will not hand out a pointer into an opaque type.

  i -- 0 .. RouteCount - 1.  Anything else RAISES IndexError
       carrying the index AND the count, so the message says
       what was asked for and what was there.  A walk is
       therefore a FOR over RouteCount and cannot go wrong by
       an off-by-one that answers a neighbouring route.

The STR results are RO VIEWS of what AddRoute was given, so
they live exactly as long as the caller's own strings do: see
the retention note on AddRoute above.  RouteSummary is the one
that is also documentation: it is OpenAPI's response
description, so there is no second place for the wording to
drift to.  A handler route's status is 200.

### Stop ()

Stop ends Run gracefully, as SIGTERM does: no more connections
are accepted, every request already read or queued is answered,
an idle kept connection is closed within a quarter of a second,
and Run returns Stopped.  A handler may call it.  The flag is the
process's, as a signal is, and Run clears it when it starts.

### Defaults () : Config

Defaults answers port 8000, 8 workers, a queue of 256, backlog
128, no connection limit, a request line of 8 KB, a header block
of 16 KB, a body of 1 MB, 5 s idle, 10 s for a header block, 1000
requests on one connection.

### Run (RO cfg: Config ; KEPT r: PTR Router ; VAR st: Stats) : I64 RAISES ValueRange

Run listens, serves, and returns why: Drained, ListenFail,
BadConfig or NotFrozen.  A failure a supervisor can act on is a
status, not a RAISE (par 5).  ValueRange is only the octet
boundary of the listener's own calls.  Everything Run starts has
ended before it returns, by any path, and st holds the counts of
the whole run.

### Reply (status: I64 ; RO ctype: STR ; RO text: STR) : Response

Reply answers a response carrying text, sent as UTF-8.  It keeps
a copy of text and of ctype, not the caller's own, so a handler
may build the body in a pool that dies with its frame (2026-12-06,
after a handler's page sent freed memory), and may take the type
from a request's header (2026-12-15, a proxy's answer).

### ReplyBytes (status: I64 ; RO ctype: STR ; RO data: SLICE OF BYTE) : Response

ReplyBytes answers a response carrying octets as they are.  It
keeps a copy of data and of ctype, as Reply keeps its copies.

### ReplyFile (RO path: STR ; RO ctype: STR) : Response

ReplyFile answers 200 and the file at path, read as it is sent.
A file that cannot be read when it is sent is answered 404.  It
keeps a copy of path, as Reply keeps a copy of its text.

### ReplyStream (status: I64 ; RO ctype: STR ; p: Producer) : Response

ReplyStream answers status and the parts p answers, sent as they
come.

### TypeOf (RO path: STR) : STR

TypeOf answers the Content-Type AddFiles gives a file, by its
extension: html, js, mjs, css, svg, png, jpg, jpeg, gif, webp,
ico, mp4, json, txt, csv, xml, pdf, wasm, zip, gz, nc; else
application/octet-stream.

### WithHeader (RO resp: Response ; RO name: STR ; RO value: STR) : Response

WithHeader answers resp with one more header line.  It does not
check the line: a line that is not `name: value`, or holds a
carriage return or a line feed, makes the response a 500 when it
is written.

### Header (RO req: Request ; RO name: STR) : STR RAISES ValueRange

Header answers the value of the request's header named name,
compared without regard to case; '' when there is none.  It is
Http.Header over req.headers.

### Query (RO req: Request ; RO name: STR ; VAR value: STR) : BOOL

Query answers whether the request's query has the parameter name,
and gives its value.  The query is read as a browser's
URLSearchParams reads it, with one difference: a `+' stays a `+',
as in Http.UrlDecode.  The parts lie between `&'.  A part's name
ends at its first `=', and a part with no `=' is a name with the
value ''.  Of several parts with the name, the first counts.  The
name and the value are decoded with Http.UrlDecode.  One that
cannot be decoded is taken as it was sent, so a caller that
checks the value refuses it there.  value is left as it was when
the answer is FALSE.

### Segments (RO req: Request) : SLICE OF STR

Segments answers the parts of the request's path between its
slashes, decoded as Query decodes: `/stations/Mace%20Head/hourly'
is ['stations', 'Mace Head', 'hourly'].  The path is split first
and decoded after, so a %2F stays inside its segment.  The empty
part before the first slash is left out and no other: `/a//b'
has three segments and `/a/' two.  The path `/' has none.

### ReplyError (status: I64 ; RO message: STR) : Response

ReplyError answers status and the JSON object {"error":message},
as application/json.  The message is written as a JSON string,
with its escapes (Json.Quote).

### Serve (r: PTR Router ; port: I64 ; maxRequests: I64) RAISES BindError, ValueRange

Serve is the SERIAL HTTP/1.0 baseline: it accepts and answers
maxRequests connections, one at a time, data routes only, then
returns.  Run is the server; this is what a load measurement
compares it against.  ValueRange is the octet boundary speaking,
as in Http.Get.

These bind runtime/tcpshim.c.  Listen and Accept are SERIAL: there
is one accepting thread anyway, and the audit has not been written.
The per-connection calls are REENTRANT: each carries its own
descriptor, nothing shared.

### Listen (port: C.Int ; backlog: C.Int) : C.Int [SERIAL]

Listen does socket+bind+listen in the shim, the server-side twin
of tcp_connect.  It stays SERIAL until its thread safety is
audited, not asserted: REENTRANT is a claim, not a default.

### Accept (fd: C.Int) : C.Int [SERIAL]

_(undocumented)_

### Peer (fd: C.Int ; buf: C.MutPtr ; cap: C.SSizeT) : C.SSizeT [REENTRANT]

_(undocumented)_

### RcvTimeo (fd: C.Int ; ms: C.SSizeT) : C.Int [REENTRANT]

_(undocumented)_

### NoDelay (fd: C.Int) : C.Int [REENTRANT]

_(documented with the group below)_

### ListenAt (addr: C.ConstPtr ; port: C.Int ; backlog: C.Int) : C.Int [SERIAL]

ListenAt listens at a numeric address.  It answers -1 for a name
or a port taken.

### AcceptWait (fd: C.Int ; ms: C.SSizeT) : C.Int [SERIAL]

AcceptWait answers a connection, -2 for none within ms, -1 for a
dead listener.

### Readable (fd: C.Int ; ms: C.SSizeT) : C.Int [REENTRANT]

Readable answers 1 when there is something to read (or the peer
closed), 0 when nothing came within ms.

### Stopping () : C.Int [REENTRANT]

_(documented with the group below)_

### StopFlag () [REENTRANT]

_(documented with the group below)_

### Unstop () [REENTRANT]

_(documented with the group below)_

### Signals (on: C.Int) [SERIAL]

The stop flag is process-wide, as a signal is.  Signals (1)
points SIGTERM and SIGINT (Ctrl-C and the console's close on
Windows) at it.  Signals (0) puts back what was there.

### KeepAtMost (bytes: C.SSizeT) [REENTRANT]

_(documented with the group below)_

### ReleaseKept () [REENTRANT]

These two are System's, bound here so that HttpServer needs no
System.  Each acts on the calling worker's own kept blocks.
