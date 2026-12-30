# Tcp

Tcp is a plain TCP connection, both ends: a server listens and
accepts, and a client connects.  Both then read and write octets.
HttpServer and Http speak HTTP over the same shim
(runtime/tcpshim.c).  Tcp is for every other protocol, MQTT first
(2026-12-01).

A connection works the same in a THREAD and in a TASK.  In a TASK,
a call that would wait parks the task in the runtime's poller
(docs/task-plan.md, stage 3), and the carrier runs other tasks.  So
a server may give each connection a TASK of its own, and ten
thousand idle connections hold no carrier.

Every wait has a limit.  Accept waits at most the time it is given.
Connect gives up after its limit.  A read waits at most the
connection's read limit (SetReadLimit), and raises Timeout when it
runs out.  A write waits for the peer without a limit: a peer that
stops reading holds the writer.  A server keeps each connection's
writes in that connection's own TASK, so a slow peer holds only
itself.

A server may speak TLS (2026-12-06, for m9bus: a WIS2 node's broker
speaks MQTT over TLS to WMO's global brokers).  ServeTls gives the
process its certificate and key, once.  StartTls runs the server's
handshake on a connection Accept answered, and Read, ReadFull,
Write, SetReadLimit and Close then go through TLS
(runtime/tlsshim.c), the same calls as on a plain connection.  A
client speaks TLS through ConnectTls (2026-12-23, for MQTT bridges
and a gateway's upstream), which verifies the server's certificate
and name as Http does.

TcpTest holds the calls that need no peer.  runtime/test/tcp.sh
holds the rest against Python's socket module, the peer M9 did not
write: octets both ways, half-close, the limits, many connections
at once on tasks, and the refusals; TLS against Python's ssl
module.

### EXCEPTION Error

Error says what failed: a listen, a connect, a dead listener, a
read or write on a connection that has failed.

### EXCEPTION Timeout

Timeout is a read that waited the connection's read limit and
got nothing.

### CONST Backlog

a listener's queue of connections not
yet accepted, by default

### TYPE Listener

A Listener is exported as a record so that a caller may keep it
in its own records.  Nothing outside this module reads fd.

- `fd : I64` -- the listening socket; -1 when closed

### TYPE Conn

_(undocumented)_

- `fd : I64` -- the socket; -1 when closed
- `tls : I64` -- its TLS handle plus 1; 0: plain TCP,
  so a Conn of zeros is a plain one

### Listen (RO addr: STR ; port: I64 ; backlog: I64) : Listener RAISES Error, ValueRange

Listen listens at a numeric address: '127.0.0.1', '0.0.0.0', '::1'
or '::'.  '::' takes IPv4 clients as well.  A name is refused: a
name may resolve to several addresses, or to none.  backlog 0 or
less is Backlog.  Error says why the port could not be had.

### Accept (VAR l: Listener ; ms: I64 ; VAR c: Conn) : BOOL RAISES Error, ValueRange

Accept waits at most ms for a connection.  It answers TRUE with
the connection in c, and FALSE when none came in time.  ms 0 or
less waits without a limit.  A listener that is closed or failed
raises Error.

### CloseListener (VAR l: Listener)

CloseListener closes the listener.  Closing it twice does
nothing.

### Connect (RO host: STR ; port: I64 ; ms: I64) : Conn RAISES Error, ValueRange

Connect resolves host and tries each of its addresses in turn,
for at most ms in all.  ms 0 or less is the system's own limit.
The name lookup itself has no limit: the system offers none.
Error says whether the time ran out or every address refused.

### SetReadLimit (VAR c: Conn ; ms: I64) RAISES Error, ValueRange

SetReadLimit sets how long a read may wait for its first octet.
0 is no limit, which is where a connection starts.

### NoDelay (VAR c: Conn) RAISES Error, ValueRange

NoDelay sends each write at once, without waiting to join it to
the next (Nagle's rule off).  A protocol of small messages and
replies wants it.

### Read (VAR c: Conn ; VAR buf: SLICE OF BYTE ; off: I64 ; max: I64) : I64 RAISES Error, Timeout, ValueRange

Read reads at most max octets into buf from off.  It answers how
many came, at least 1.  It answers 0 when the peer has closed its
side.  Timeout means the read limit ran out first.  off and max
must lie inside buf, and max must be at least 1.

### ReadFull (VAR c: Conn ; VAR buf: SLICE OF BYTE ; off: I64 ; n: I64) : BOOL RAISES Error, Timeout, ValueRange

ReadFull reads exactly n octets into buf from off, through as
many reads as it takes.  It answers TRUE when all n came.  It
answers FALSE when the peer closed first: then the octets that
did come are in buf, and are not counted.  n 0 answers TRUE at
once.  Each read waits the read limit.

### Write (VAR c: Conn ; RO b: SLICE OF BYTE) RAISES Error, ValueRange

Write writes every octet of b.  It waits for the peer as long as
the peer takes.  Error means the connection failed, or the peer
has gone.

### Peer (VAR pool: POOL ; RO c: Conn) : STR RAISES ValueRange

Peer answers the peer's numeric address, in pool.  An IPv4 peer
on an IPv6 listener reads as plain IPv4.  It answers '' when the
system cannot say.

### Close (VAR c: Conn)

Close closes the connection.  Closing it twice does nothing.

### ServeTls (RO certFile, keyFile: STR) RAISES Error, ValueRange

ServeTls gives the process the identity a TLS server shows: a
certificate chain and its private key, PEM files, TLS 1.2 or later;
no client certificate is asked for.  Error says the files could not
be read, do not match, or a second identity was given: a process
has one.

### StartTls (VAR c: Conn ; ms: I64) RAISES Error, ValueRange

StartTls runs the server's TLS handshake on c, a connection Accept
answered, within ms (0 or less: no limit), after ServeTls.  The
connection's reads and writes then go through TLS.  A handshake
that fails or runs out of time closes c and raises Error.

### ConnectTls (RO host: STR ; port: I64 ; ms: I64) : Conn RAISES Error, ValueRange

ConnectTls connects as Connect does and runs the client's TLS
handshake.  The connection and the handshake each end within ms
(0 or less: the system's limit for the connection, none for the
handshake).  The server's certificate
must chain to a trusted root (the system's, or $SSL_CERT_FILE)
and name host.  The connection's reads and writes then go through
TLS.  Error says the connection failed, the time ran out, the
certificate was refused (with OpenSSL's reason), or the server
does not speak TLS.

### IsTls (RO c: Conn) : BOOL

IsTls answers whether c speaks TLS.

### IsOpen (RO c: Conn) : BOOL

IsOpen answers whether c holds a connection not yet closed.

ctcp binds runtime/tcpshim.c, as csrv and csock do for HttpServer
and Http.  The calls are REENTRANT, and this is the audit the tag
claims (2026-12-01).  Each call works on its own descriptor and its
own locals.  The shim's only shared state is Winsock's start, which
InitOnceExecuteOnce guards, and the stop flag, which no call here
reads.  getaddrinfo and getnameinfo are thread-safe per POSIX.  So
no monitor is needed.  A [SERIAL] tag would be wrong as well as
slow here: an Accept that waits would hold the unit's monitor, and
every Connect in the process would wait behind it.

### ListenAt (addr: C.ConstPtr ; port: C.Int ; backlog: C.Int) : C.Int [REENTRANT]

ListenAt answers the listening socket, or -1.

### AcceptWait (fd: C.Int ; ms: C.SSizeT) : C.Int [REENTRANT]

AcceptWait answers a connection, -2 for none within ms, and -1
for a dead listener.  A negative ms waits without a limit.

### ConnectMs (host: C.ConstPtr ; port: C.Int ; ms: C.SSizeT) : C.Int [REENTRANT]

ConnectMs answers the socket, -2 when ms ran out, and -1 when
every address refused.  ms 0 or less is no limit of its own.

### ReadTo (fd: C.Int ; buf: C.MutPtr ; n: C.SizeT) : C.SSizeT [REENTRANT]

ReadTo answers the octets read, 0 at the peer's close, -2 when the
receive timeout ran out, and -1 for a failure.

### CWrite (fd: C.Int ; buf: C.ConstPtr ; n: C.SizeT) : C.SSizeT [REENTRANT]

_(undocumented)_

### CClose (fd: C.Int) : C.Int [REENTRANT]

_(undocumented)_

### RcvTimeo (fd: C.Int ; ms: C.SSizeT) : C.Int [REENTRANT]

_(undocumented)_

### CNoDelay (fd: C.Int) : C.Int [REENTRANT]

_(undocumented)_

### CPeer (fd: C.Int ; buf: C.MutPtr ; cap: C.SSizeT) : C.SSizeT [REENTRANT]

_(undocumented)_

### TlsServerInit (cert: C.ConstPtr ; key: C.ConstPtr) : C.Int [REENTRANT]

TlsServerInit answers 0, or -1 when the files will not do or an
identity was given already.

### TlsAccept (fd: C.Int ; ms: C.SSizeT) : C.Int [REENTRANT]

TlsAccept answers the handle, or -1 with fd still the caller's.

### TlsWrapMs (fd: C.Int ; host: C.ConstPtr ; ms: C.SSizeT) : C.Int [REENTRANT]

TlsWrapMs runs the client's handshake on fd within ms and answers
the handle, -2 when ms ran out, -3 when the server's certificate
was refused, or -1; on all three fd is still the caller's.

### TlsRefusal (buf: C.MutPtr ; cap: C.SizeT) : C.SizeT [REENTRANT]

TlsRefusal copies why the last certificate on this thread was
refused and answers how many octets it copied.

### TlsReadTo (h: C.Int ; buf: C.MutPtr ; n: C.SizeT) : C.SSizeT [REENTRANT]

TlsReadTo answers as ReadTo does: -2 when the timeout ran out.

### TlsWrite (h: C.Int ; buf: C.ConstPtr ; n: C.SizeT) : C.SSizeT [REENTRANT]

_(documented with the group below)_

### TlsClose (h: C.Int) : C.Int [REENTRANT]

TlsClose ends the session and closes its socket.
