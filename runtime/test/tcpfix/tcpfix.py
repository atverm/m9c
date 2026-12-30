"""tcpfix.py holds M9's Tcp module to Python's socket module.

It starts TcpFix (the M9 side) once per case and is its peer.  Every
verdict is made here, from what Python's sockets saw and what TcpFix
printed.  Each check prints its own name on failure, so a sabotage run
can tell which check turned red.

    python3 -I tcpfix.py PATH-TO-TCPFIX

TCPFIX_PORT moves the ports (default 18700).  TCPFIX_CLIENTS sets how
many connections the task case holds open at once (default 1000).
"""
import hashlib
import os
import random
import select
import socket
import subprocess
import sys
import threading
import time

FIX = sys.argv[1]
BASE = int(os.environ.get("TCPFIX_PORT", "18700"))
CLIENTS = int(os.environ.get("TCPFIX_CLIENTS", "1000"))
failures = []
passed = 0


def check(name, ok, detail=""):
    global passed
    if ok:
        passed += 1
    else:
        failures.append(name)
        print("FAIL: %s %s" % (name, detail), flush=True)


class Fix:
    """Fix is one run of TcpFix, read line by line."""

    def __init__(self, *args, env=None):
        e = None
        if env:
            e = dict(os.environ)
            e.update(env)
        self.p = subprocess.Popen([FIX] + list(args), stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, env=e)
        self.lines = []
        self.cv = threading.Condition()
        threading.Thread(target=self._pump, daemon=True).start()

    def _pump(self):
        for raw in self.p.stdout:
            with self.cv:
                self.lines.append(raw.decode("utf-8", "replace").rstrip("\n"))
                self.cv.notify_all()
        with self.cv:
            self.lines.append(None)
            self.cv.notify_all()

    def line(self, prefix, timeout=30.0):
        """line waits for the first line that starts with prefix."""
        end = time.monotonic() + timeout
        with self.cv:
            while True:
                for i, l in enumerate(self.lines):
                    if l is None:
                        return None
                    if l.startswith(prefix):
                        del self.lines[: i + 1]
                        return l
                left = end - time.monotonic()
                if left <= 0:
                    return None
                self.cv.wait(left)

    def finish(self, timeout=30.0):
        try:
            return self.p.wait(timeout)
        except subprocess.TimeoutExpired:
            self.p.kill()          # this run's own PID, never a pattern
            self.p.wait()
            return None


def listening(f, name):
    l = f.line("listening")
    check(name + ": TcpFix listens", l is not None, "(no 'listening' line)")
    return l is not None


def conn(port):
    return socket.create_connection(("127.0.0.1", port), 5)


def recv_all(s):
    d = []
    while True:
        b = s.recv(65536)
        if not b:
            return b"".join(d)
        d.append(b)


def payload(seed, n):
    r = random.Random(seed)
    return bytes(r.getrandbits(8) for _ in range(n))


# ---- echo: many connections open at once ----------------------------

def echo_case(name, port, n, tasks, size):
    args = ["--mode=echo", "--port=%d" % port, "--max=%d" % n]
    if tasks:
        args.append("--tasks")
    f = Fix(*args)
    if not listening(f, name):
        f.finish(5)
        return
    socks, sent = [], []
    try:
        for k in range(n):
            socks.append(conn(port))
        for k, s in enumerate(socks):
            data = payload(k, size)
            s.sendall(data)
            sent.append(data)
        # Every echo comes back while every connection is still open.
        # So each connection's task has read, written and gone back to
        # waiting before any peer closes.  A task that held its carrier
        # while it waited would leave the connections past the carriers
        # unserved, and this read would time out.
        same = 0
        for s, data in zip(socks, sent):
            got = b""
            while len(got) < len(data):
                b = s.recv(65536)
                if not b:
                    break
                got += b
            if got == data:
                same += 1
        check(name + ": every connection's octets come back unchanged, all open at once",
              same == n, "(%d of %d)" % (same, n))
        for s in socks:
            s.shutdown(socket.SHUT_WR)
        ended = sum(1 for s in socks if recv_all(s) == b"")
        check(name + ": each connection ends at the peer's close", ended == n,
              "(%d of %d)" % (ended, n))
    except OSError as e:
        check(name + ": the connections stay up", False, "(%s)" % e)
    finally:
        for s in socks:
            s.close()
    l = f.line("echo served")
    want = "echo served %d failed 0" % n
    check(name + ": TcpFix counts every connection served", l == want, "(%r)" % l)
    check(name + ": TcpFix ends", f.finish() == 0)


def stalled_case(port, k):
    """stalled_case holds k echo tasks in a write.  Each of k
    connections sends until a send waits, and never reads.  Its task's
    write then waits for a reader that does not come.  macOS keeps
    326 KB of receive buffer on the loopback whatever is asked, so the
    sends go on until the buffers are full, not to a fixed size.  The
    runner makes k one more than the carriers TcpFix gets
    (M9_CARRIERS).  Then one more connection must
    still be served: a task that waits in a write parks, and holds no
    carrier.  On macOS a task's send blocked its carrier until the shim
    stopped trusting MSG_DONTWAIT there (2026-12-01)."""
    f = Fix("--mode=echo", "--port=%d" % port, "--max=%d" % (k + 1), "--tasks",
            env={"M9_CARRIERS": str(k - 1)})
    if not listening(f, "stalled"):
        f.finish(5)
        return
    socks = []
    chunk = b"s" * 65536
    try:
        for _ in range(k):
            s = conn(port)
            s.settimeout(0.3)
            sent = 0
            try:
                while sent < 256 * 1024 * 1024:
                    sent += s.send(chunk)
            except (socket.timeout, BlockingIOError):
                pass                     # the echo has stalled
            check("stalled: a connection's echo stalls before 256 MB",
                  sent < 256 * 1024 * 1024, "(%d octets sent)" % sent)
            socks.append(s)
        p = conn(port)
        p.settimeout(3.0)
        p.sendall(b"ping")
        try:
            got = p.recv(16)
        except socket.timeout:
            got = b"(no answer in 3 s)"
        p.close()
        check("stalled: %d tasks stalled in a write leave another connection served" % k,
              got == b"ping", "(%r)" % got)
    finally:
        for s in socks:
            s.close()
    l = f.line("echo served")
    check("stalled: TcpFix ends when the stalled peers go", l is not None, "(%r)" % l)
    f.finish()


def big_case(name, port, size):
    f = Fix("--mode=echo", "--port=%d" % port, "--max=1", "--tasks")
    if not listening(f, name):
        f.finish(5)
        return
    data = payload(99, size)
    s = conn(port)

    def send():
        s.sendall(data)
        s.shutdown(socket.SHUT_WR)
    t = threading.Thread(target=send)
    t.start()
    got = recv_all(s)
    t.join()
    s.close()
    check(name + ": %d octets come back, the same SHA-256" % size,
          hashlib.sha256(got).digest() == hashlib.sha256(data).digest(),
          "(%d octets back)" % len(got))
    f.line("echo served")
    f.finish()


# ---- ReadFull ---------------------------------------------------------

def full_case(port):
    n = 100000
    f = Fix("--mode=full", "--port=%d" % port, "--n=%d" % n)
    if not listening(f, "full"):
        f.finish(5)
        return
    data = payload(7, n)
    s = conn(port)
    for k in range(10):                  # the first ten octets one at a time
        s.sendall(data[k:k + 1])
        time.sleep(0.02)
    s.sendall(data[10:])
    got = b""
    while len(got) < n:
        b = s.recv(65536)
        if not b:
            break
        got += b
    s.close()
    check("full: ReadFull gathers octets sent in pieces", got == data, "(%d back)" % len(got))
    check("full: TcpFix says ok", f.line("full") == "full ok %d" % n)
    f.finish()


def short_case(port):
    f = Fix("--mode=full", "--port=%d" % port, "--n=1000")
    if not listening(f, "short"):
        f.finish(5)
        return
    s = conn(port)
    s.sendall(b"x" * 500)
    s.close()
    check("short: ReadFull answers FALSE when the peer closes first",
          f.line("full") == "full short")
    f.finish()


# ---- the limits -------------------------------------------------------

def readlimit_case(port):
    f = Fix("--mode=readlimit", "--port=%d" % port, "--ms=300")
    if not listening(f, "readlimit"):
        f.finish(5)
        return
    s = conn(port)
    t0 = time.monotonic()
    l = f.line("readlimit")
    dt = time.monotonic() - t0
    s.close()
    check("readlimit: a silent peer raises Timeout", l == "readlimit timeout", "(%r)" % l)
    check("readlimit: after the limit, not before nor long after", 0.25 <= dt <= 2.0,
          "(%.3f s)" % dt)
    f.finish()

    f = Fix("--mode=readlimit", "--port=%d" % (port + 1), "--ms=2000")
    if not listening(f, "readlimit data"):
        f.finish(5)
        return
    s = conn(port + 1)
    s.sendall(b"abc")
    l = f.line("readlimit")
    s.close()
    check("readlimit: octets within the limit are read", l == "readlimit data 3", "(%r)" % l)
    f.finish()


def acceptnone_case(port):
    f = Fix("--mode=acceptnone", "--port=%d" % port, "--ms=300")
    t0 = time.monotonic()
    ok = listening(f, "acceptnone")
    l = f.line("acceptnone")
    dt = time.monotonic() - t0
    check("acceptnone: Accept answers FALSE when nobody comes",
          ok and l == "acceptnone none", "(%r)" % l)
    check("acceptnone: after its wait, not before nor long after", 0.25 <= dt <= 2.0,
          "(%.3f s)" % dt)
    f.finish()


# ---- the peer, a peer that left, connect, client, listen ----------------

def peer_case(port):
    f = Fix("--mode=peer", "--port=%d" % port)
    if not listening(f, "peer"):
        f.finish(5)
        return
    s = conn(port)
    l = f.line("peer")
    s.close()
    check("peer: the peer's address is 127.0.0.1", l == "peer 127.0.0.1", "(%r)" % l)
    f.finish()


def writegone_case(port):
    f = Fix("--mode=writegone", "--port=%d" % port)
    if not listening(f, "writegone"):
        f.finish(5)
        return
    s = conn(port)
    s.close()
    check("writegone: a write to a peer that left raises Error",
          f.line("writegone") == "writegone error")
    f.finish()


def py_listener(port, rcvbuf=0):
    ls = socket.socket()
    ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    if rcvbuf:
        # set before listen, so that accepted sockets take it
        ls.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, rcvbuf)
    ls.bind(("127.0.0.1", port))
    ls.listen(8)
    return ls


def connect_case(port):
    ls = py_listener(port)
    for host in ("127.0.0.1", "localhost"):
        f = Fix("--mode=connect", "--host=" + host, "--port=%d" % port, "--ms=2000")
        check("connect: to a listener by %s" % host, f.line("connect") == "connect ok")
        f.finish()
    ls.close()
    f = Fix("--mode=connect", "--port=%d" % port, "--ms=2000")
    l = f.line("connect")
    check("connect: a port nobody listens on raises Error",
          l is not None and l.startswith("connect error: tcp: cannot connect"), "(%r)" % l)
    f.finish()


def dualstack_case(port):
    if not socket.has_ipv6:
        print("SKIP: dualstack -- this Python has no IPv6")
        return
    f = Fix("--mode=echo", "--bind=::", "--port=%d" % port, "--max=1", "--tasks")
    if not listening(f, "dualstack"):
        f.finish(5)
        return
    try:
        s = conn(port)               # an IPv4 client
        s.sendall(b"v4 on ::")
        s.shutdown(socket.SHUT_WR)
        got = recv_all(s)
        s.close()
    except OSError as e:
        got = repr(e).encode()
    check("dualstack: a listener at '::' takes an IPv4 client", got == b"v4 on ::", "(%r)" % got)
    f.line("echo served")
    f.finish()


def full_listener():
    """full_listener answers a listening socket that answers no more
    connects, and the sockets that fill it, or None.  It listens with a
    backlog of 0 and is connected to without accepting, until a connect
    is not answered within 0.3 s: the kernel then drops a new SYN
    (Linux with tcp_abort_on_overflow 0, macOS alike), and the client
    sends it again only after a second."""
    ls = socket.socket()
    ls.bind(("127.0.0.1", 0))
    ls.listen(0)
    port = ls.getsockname()[1]
    held = []
    try:
        # Linux stops answering after 2; macOS takes kern.ipc.somaxconn, 128
        for _ in range(512):
            c = socket.socket()
            c.setblocking(False)
            c.connect_ex(("127.0.0.1", port))
            held.append(c)
            _, w, _ = select.select([], [c], [], 0.3)
            if not w:
                return ls, held
    except OSError:
        pass                 # out of file descriptors before it filled
    for c in held:
        c.close()
    ls.close()
    return None


def connect_limit_case():
    """connect_limit_case needs a connect nobody answers.  192.0.2.1,
    reserved for documentation (RFC 5737), did it until 2026-12-29, when
    CI's runner answered M9's connect to it with a refusal in 4 and then
    21 ms while it let Python's wait: what is between two machines is
    not ours.  A listener on this machine whose queue is full answers
    nothing, whatever the network does."""
    full = full_listener()
    if full is None:
        print("SKIP: connect limit -- no listener here stops answering when its queue is full")
        return
    ls, held = full
    port = ls.getsockname()[1]
    f = Fix("--mode=connect", "--host=127.0.0.1", "--port=%d" % port, "--ms=500")
    t0 = time.monotonic()
    l = f.line("connect", 10)
    dt = time.monotonic() - t0
    f.finish()
    for c in held:
        c.close()
    ls.close()
    check("connect limit: a connect nobody answers raises Error",
          l is not None and "did not answer within 500 ms" in l, "(%r)" % l)
    check("connect limit: after its limit, not long after", 0.45 <= dt <= 2.5, "(%.3f s)" % dt)


def client_case(port, tasks, n):
    """client_case runs the client in a THREAD and then in a TASK.  A
    thread's write sends all its octets in one call.  A task's write
    goes out in pieces when the socket's buffers are full, so a Write
    that stopped after one piece would show here.  macOS's loopback
    took 8 MB in one piece while Python read as fast as it came (the
    first sabotage runs, 2026-12-01).  So for the task, Python's side
    keeps a 32 KB receive buffer and waits half a second before it
    reads: the first write can then take only what the buffers hold."""
    name = "client (task)" if tasks else "client (thread)"
    ls = py_listener(port, 32768 if tasks else 0)

    def serve():
        c, _ = ls.accept()
        if tasks:
            time.sleep(0.5)
        got = b""
        while len(got) < n:
            b = c.recv(65536)
            if not b:
                break
            got += b
        c.sendall(got)
        c.close()
    t = threading.Thread(target=serve)
    t.start()
    args = ["--mode=client", "--port=%d" % port, "--n=%d" % n]
    if tasks:
        args.append("--tasks")
    f = Fix(*args)
    l = f.line("client")
    t.join(30)
    ls.close()
    want = hashlib.sha256(bytes(k % 251 for k in range(n))).hexdigest()
    check(name + ": Connect, Write and ReadFull carry the octets both ways",
          l == "client sha256 " + want, "(%r)" % l)
    f.finish()


def listen_case(port):
    f = Fix("--mode=listen", "--bind=localhost", "--port=%d" % port)
    l = f.line("listen")
    check("listen: a name is refused", l is not None and l.startswith("listen error"), "(%r)" % l)
    f.finish()
    ls = py_listener(port)
    f = Fix("--mode=listen", "--bind=127.0.0.1", "--port=%d" % port)
    l = f.line("listen")
    check("listen: a port in use is refused", l is not None and l.startswith("listen error"),
          "(%r)" % l)
    f.finish()
    ls.close()
    f = Fix("--mode=listen", "--bind=127.0.0.1", "--port=70000")
    l = f.line("listen")
    check("listen: a port past 65535 is refused",
          l is not None and "not 0 to 65535" in l, "(%r)" % l)
    f.finish()
    if socket.has_ipv6:
        f = Fix("--mode=listen", "--bind=::", "--port=%d" % (port + 1))
        check("listen: '::' is a numeric address", f.line("listen") == "listen ok")
        f.finish()


# ---- TLS (the server's side; Tcp.ServeTls and Tcp.StartTls) ------------

TLSDIR = None


def tls_files():
    """A certificate for localhost and 127.0.0.1 and its key, made with
    the openssl command once per run; None when there is no openssl."""
    global TLSDIR
    if TLSDIR is None:
        import tempfile
        d = tempfile.mkdtemp(prefix="tcpfix-tls.")
        r = subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
                            "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1",
                            "-keyout", d + "/key.pem", "-out", d + "/cert.pem"],
                           capture_output=True)
        TLSDIR = d if r.returncode == 0 else ""
    if not TLSDIR:
        return None
    return TLSDIR + "/cert.pem", TLSDIR + "/key.pem"


def tls_conn(port, cert):
    import ssl
    ctx = ssl.create_default_context(cafile=cert)
    raw = socket.create_connection(("127.0.0.1", port), 10)
    return ctx.wrap_socket(raw, server_hostname="localhost")


def tls_echo_case(name, port, n, tasks, size):
    files = tls_files()
    if files is None:
        print("tcp: SKIP %s -- no openssl command for a test certificate" % name)
        return
    cert, key = files
    args = ["--mode=echo", "--port=%d" % port, "--max=%d" % n, "--cert=" + cert, "--key=" + key]
    if tasks:
        args.append("--tasks")
    f = Fix(*args)
    if not listening(f, name):
        f.finish(5)
        return
    socks, sent = [], []
    try:
        for k in range(n):
            socks.append(tls_conn(port, cert))
        check(name + ": every TLS handshake verifies the server, all open at once", len(socks) == n)
        for k, s in enumerate(socks):
            data = payload(1000 + k, size)
            s.sendall(data)
            sent.append(data)
        same = 0
        for s, data in zip(socks, sent):
            got = b""
            while len(got) < len(data):
                b = s.recv(65536)
                if not b:
                    break
                got += b
            if got == data:
                same += 1
        check(name + ": every connection's octets come back through TLS unchanged", same == n,
              "(%d of %d)" % (same, n))
    except OSError as e:
        check(name + ": the TLS connections stay up", False, "(%s)" % e)
    finally:
        for s in socks:
            s.close()
    l = f.line("echo served")
    check(name + ": TcpFix counts every TLS connection served", l == "echo served %d failed 0" % n, "(%r)" % l)
    check(name + ": TcpFix ends", f.finish() == 0)


def tls_big_case(name, port, size):
    files = tls_files()
    if files is None:
        return
    cert, key = files
    f = Fix("--mode=echo", "--port=%d" % port, "--max=1", "--tasks", "--cert=" + cert, "--key=" + key)
    if not listening(f, name):
        f.finish(5)
        return
    data = payload(98, size)
    s = tls_conn(port, cert)
    # one thread, in lockstep: a piece out, the same piece back.  An ssl
    # socket must not be read and written from two threads at once
    # (Python's ssl shares one SSL object; on Linux it hung, 2026-12-06)
    got = []
    step = 256 * 1024
    for at in range(0, size, step):
        piece = data[at:at + step]
        s.sendall(piece)
        n = 0
        while n < len(piece):
            b = s.recv(65536)
            if not b:
                break
            got.append(b)
            n += len(b)
    s.close()
    back = b"".join(got)
    check(name + ": %d octets come back through TLS, the same SHA-256" % size,
          hashlib.sha256(back).digest() == hashlib.sha256(data).digest(), "(%d octets back)" % len(back))
    f.line("echo served")
    f.finish()


def tls_plain_case(name, port):
    """A client that speaks no TLS to a TLS server: that connection
    fails, and the next, a TLS one, is served."""
    files = tls_files()
    if files is None:
        return
    cert, key = files
    f = Fix("--mode=echo", "--port=%d" % port, "--max=2", "--tasks", "--cert=" + cert, "--key=" + key)
    if not listening(f, name):
        f.finish(5)
        return
    p = conn(port)
    p.sendall(b"GET / HTTP/1.0\r\n\r\n")
    try:
        back0 = recv_all(p)
    except OSError:
        back0 = b""
    p.close()
    closed = b"GET" not in back0
    s = tls_conn(port, cert)
    s.sendall(b"after")
    back = s.recv(64)
    s.close()
    check(name + ": a client without TLS is closed, nothing echoed", closed, "(%r)" % back0[:40])
    check(name + ": the next client's TLS is served", back == b"after", "(%r)" % back)
    l = f.line("echo served")
    check(name + ": TcpFix counts one served, one failed", l == "echo served 1 failed 1", "(%r)" % l)
    f.finish()


def tls_identity_case(name):
    files = tls_files()
    if files is None:
        return
    cert, key = files
    f = Fix("--mode=tlsidentity", "--cert=" + cert, "--key=" + key)
    a, b = f.line("tls first"), f.line("tls second")
    f.finish()
    check(name + ": the identity is taken", a == "tls first ok", "(%r)" % a)
    check(name + ": a second identity is refused", b is not None and b.startswith("tls second error:"), "(%r)" % b)
    f = Fix("--mode=tlsidentity", "--cert=" + cert, "--key=" + cert)
    a = f.line("tls first")
    f.finish()
    check(name + ": a key that is not the certificate's is refused",
          a is not None and a.startswith("tls first error:"), "(%r)" % a)


# ---- TLS (the client's side; Tcp.ConnectTls, 2026-12-23) ----------------

def tls_server(port, cert, key, n):
    """tls_server serves one TLS connection with Python's ssl module: it
    reads n octets and sends them back.  It answers the listener and
    the thread."""
    import ssl
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    ls = py_listener(port)

    def serve():
        try:
            raw, _ = ls.accept()
            raw.settimeout(20)
            c = ctx.wrap_socket(raw, server_side=True)
            got = b""
            while len(got) < n:
                b = c.recv(65536)
                if not b:
                    break
                got += b
            c.sendall(got)
            c.close()
        except (OSError, ssl.SSLError):
            pass
    t = threading.Thread(target=serve, daemon=True)
    t.start()
    return ls, t


def tls_client_case(name, port, tasks, n):
    """The client mode through ConnectTls, against Python's ssl server,
    in a THREAD and in a TASK.  The certificate is trusted through
    $SSL_CERT_FILE and names localhost."""
    files = tls_files()
    if files is None:
        print("tcp: SKIP %s -- no openssl command for a test certificate" % name)
        return
    cert, key = files
    ls, t = tls_server(port, cert, key, n)
    args = ["--mode=client", "--tls", "--port=%d" % port, "--n=%d" % n]
    if tasks:
        args.append("--tasks")
    f = Fix(*args, env={"SSL_CERT_FILE": cert})
    l = f.line("client")
    t.join(30)
    ls.close()
    want = hashlib.sha256(bytes(k % 251 for k in range(n))).hexdigest()
    check(name + ": ConnectTls verifies the server, and Write and ReadFull carry the octets through TLS",
          l == "client sha256 " + want, "(%r)" % l)
    f.finish()


def tls_untrusted_case(name, port):
    """A server whose certificate is not trusted: ConnectTls refuses it.
    SSL_CERT_FILE names a file of no certificate, so the test does not
    depend on what the machine trusts."""
    files = tls_files()
    if files is None:
        return
    cert, key = files
    ls, t = tls_server(port, cert, key, 1)
    f = Fix("--mode=tlsconnect", "--port=%d" % port, "--ms=5000",
            env={"SSL_CERT_FILE": os.devnull, "SSL_CERT_DIR": os.devnull})
    l = f.line("tlsconnect")
    f.finish()
    ls.close()
    # The refusal names itself and gives OpenSSL's reason; before
    # 0.34.0 it read like a server that does not speak TLS.
    check(name + ": a server not trusted is refused as a certificate refused, with the reason",
          l is not None and l.startswith("tlsconnect error: tcp: certificate refused: localhost:")
          and len(l.split(": ")[-1]) > 0 and "certificate" in l.split(": ")[-1], "(%r)" % l)


def tls_silent_case(name, port):
    """A peer that takes the connection and then says nothing: the
    handshake ends at its limit with Error, and not later than twice
    the limit."""
    ls = py_listener(port)
    held = []

    def take():
        try:
            c, _ = ls.accept()
            held.append(c)
        except OSError:
            pass
    t = threading.Thread(target=take, daemon=True)
    t.start()
    t0 = time.monotonic()
    f = Fix("--mode=tlsconnect", "--port=%d" % port, "--ms=500")
    l = f.line("tlsconnect", 20)
    took = time.monotonic() - t0
    f.finish()
    for c in held:
        c.close()
    ls.close()
    check(name + ": a silent peer ends the handshake at its limit",
          l is not None and l.startswith("tlsconnect error:") and "did not end within 500 ms" in l, "(%r)" % l)
    check(name + ": and not long after it", took < 5.0, "(%.1f s)" % took)


def main():
    echo_case("tasks", BASE, CLIENTS, True, 2048)
    echo_case("threads", BASE + 1, 50, False, 2048)
    big_case("big", BASE + 2, 8 * 1024 * 1024)
    full_case(BASE + 3)
    short_case(BASE + 4)
    readlimit_case(BASE + 5)             # and BASE + 6
    acceptnone_case(BASE + 7)
    peer_case(BASE + 8)
    writegone_case(BASE + 9)
    connect_case(BASE + 10)
    client_case(BASE + 11, False, 300000)
    client_case(BASE + 15, True, 8 * 1024 * 1024)
    stalled_case(BASE + 16, 4)
    listen_case(BASE + 12)               # and BASE + 13
    dualstack_case(BASE + 14)
    connect_limit_case()
    tls_echo_case("tls tasks", BASE + 17, 200, True, 2048)
    tls_echo_case("tls threads", BASE + 18, 20, False, 2048)
    tls_big_case("tls big", BASE + 19, 8 * 1024 * 1024)
    tls_plain_case("tls plain client", BASE + 20)
    tls_identity_case("tls identity")
    tls_client_case("tls client (thread)", BASE + 21, False, 300000)
    tls_client_case("tls client (task)", BASE + 22, True, 1024 * 1024)
    tls_untrusted_case("tls client untrusted", BASE + 23)
    tls_silent_case("tls client silent peer", BASE + 24)
    if failures:
        print("tcp: %d checks passed, %d FAILED: %s"
              % (passed, len(failures), "; ".join(failures)))
        sys.exit(1)
    print("tcp: %d checks passed, %d connections held at once on tasks"
          % (passed, CLIENTS))


main()
