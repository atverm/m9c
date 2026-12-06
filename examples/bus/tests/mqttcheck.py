"""mqttcheck.py holds m9bus's MQTT side to mosquitto (docs/mqtt.md).

    python3 -I tests/mqttcheck.py ORACLE-PORT [BUS-PORT]

Each session is a script of steps for one or more clients, raw sockets
that speak MQTT 3.1.1 bytes.  After each step every client reads what
arrives until it has been quiet for QUIET seconds.  A session's result
is, for each client, the packets it received in order, and <closed>
when the broker closed it.

The control comes first: every session is played against the oracle
twice, and a session whose two runs differ depends on timing and is
reported, not used.  Then, with BUS-PORT, every session is played
against the bus and must give the oracle's result byte for byte.
"""
import socket
import sys
import time

ORACLE = int(sys.argv[1])
BUS = int(sys.argv[2]) if len(sys.argv) > 2 else None
QUIET = 0.25
failures = []
passed = 0


def check(name, ok, detail=""):
    global passed
    if ok:
        passed += 1
    else:
        failures.append(name)
        print("FAIL: %s %s" % (name, detail), flush=True)


# ---- packets ------------------------------------------------------------

def varlen(n):
    out = bytearray()
    while True:
        b = n % 128
        n //= 128
        out.append(b | (0x80 if n else 0))
        if not n:
            return bytes(out)


def s16(b):
    return len(b).to_bytes(2, "big") + b


def packet(first, body):
    return bytes([first]) + varlen(len(body)) + body


def connect(cid, keepalive=60, level=4, clean=True, name=b"MQTT"):
    flags = 0x02 if clean else 0
    return packet(0x10, s16(name) + bytes([level, flags]) + keepalive.to_bytes(2, "big") + s16(cid))


def publish(topic, payload, qos=0, retain=False, pid=1, dup=False):
    first = 0x30 | (qos << 1) | (1 if retain else 0) | (0x08 if dup else 0)
    body = s16(topic) + (pid.to_bytes(2, "big") if qos else b"") + payload
    return packet(first, body)


def subscribe(pid, filters):
    body = pid.to_bytes(2, "big")
    for f, q in filters:
        body += s16(f) + bytes([q])
    return packet(0x82, body)


def unsubscribe(pid, filters):
    body = pid.to_bytes(2, "big")
    for f in filters:
        body += s16(f)
    return packet(0xA2, body)


def puback(pid):
    return packet(0x40, pid.to_bytes(2, "big"))


PINGREQ = packet(0xC0, b"")
DISCONNECT = packet(0xE0, b"")


def split(data):
    """split cuts a byte stream into packets; a cut tail stays as it is."""
    out = []
    i = 0
    while i < len(data):
        j = i + 1
        n, mul = 0, 1
        while j < len(data):
            b = data[j]
            n += (b & 0x7F) * mul
            mul *= 128
            j += 1
            if not b & 0x80:
                break
        else:
            out.append(data[i:])
            return out
        out.append(data[i:j + n])
        i = j + n
    return out


class Client:
    def __init__(self, port):
        self.s = socket.create_connection(("127.0.0.1", port), 5)
        self.s.setblocking(False)
        self.buf = b""
        self.closed = False

    def send(self, b):
        if not self.closed:
            try:
                self.s.sendall(b)
            except OSError:
                self.closed = True

    def drain(self):
        """drain reads what has arrived; False when nothing did."""
        got = False
        while not self.closed:
            try:
                b = self.s.recv(65536)
            except BlockingIOError:
                return got
            except OSError:
                self.closed = True
                return got
            if not b:
                self.closed = True
                return got
            self.buf += b
            got = True
        return got

    def result(self):
        r = split(self.buf)
        if self.closed:
            r.append(b"<closed>")
        return r


def settle(clients, quiet=QUIET, cap=5.0):
    end = time.monotonic() + cap
    last = time.monotonic()
    while time.monotonic() < end:
        if any(c.drain() for c in clients.values()):
            last = time.monotonic()
        elif time.monotonic() - last >= quiet:
            return
        time.sleep(0.01)


def play(port, steps):
    """play runs one session: steps are (client, action, arg)."""
    clients = {}
    for who, act, arg in steps:
        if act == "open":
            clients[who] = Client(port)
        elif act == "send":
            clients[who].send(arg)
        elif act == "sleep":
            time.sleep(arg)
        settle(clients)
    out = {w: c.result() for w, c in sorted(clients.items())}
    for c in clients.values():
        c.s.close()
    return out


# ---- the sessions ---------------------------------------------------------

def sessions(tag):
    """sessions answers (name, steps).  tag keeps each run's topics and
    client ids apart, so retained messages of one run reach no other."""
    t = tag.encode()
    S = []

    def o(who, cid, **kw):
        return [(who, "open", None), (who, "send", connect(t + b"-" + cid, **kw))]

    S.append(("connect", o("a", b"a")))
    S.append(("connect level 3 refused", [("a", "open", None), ("a", "send", connect(t + b"-a", level=3))]))
    S.append(("connect long client id", [("a", "open", None),
                                         ("a", "send", connect(t + b"-" + b"x" * 30))]))
    S.append(("first packet not CONNECT", [("a", "open", None), ("a", "send", PINGREQ)]))
    S.append(("connect empty client id", [("a", "open", None), ("a", "send", connect(b""))]))
    S.append(("ping", o("a", b"a") + [("a", "send", PINGREQ)]))
    S.append(("disconnect", o("a", b"a") + [("a", "send", DISCONNECT)]))
    S.append(("exact topic, QoS 0",
              o("b", b"b") + [("b", "send", subscribe(1, [(t + b"/a", 0)]))] +
              o("a", b"a") + [("a", "send", publish(t + b"/a", b"hello"))]))
    S.append(("wildcards",
              o("b", b"b") + [("b", "send", subscribe(5, [(t + b"/+/t", 0), (t + b"/w/#", 0),
                                                         (b"+/" + t + b"x/#", 0)]))] +
              o("a", b"a") +
              [("a", "send", publish(t + b"/x/t", b"1")),
               ("a", "send", publish(t + b"/x/y/t", b"2")),
               ("a", "send", publish(t + b"/w", b"3")),
               ("a", "send", publish(t + b"/w/a/b", b"4")),
               ("a", "send", publish(b"z/" + t + b"x", b"5")),
               ("a", "send", publish(b"z/" + t + b"x/q", b"6")),
               ("a", "send", publish(t + b"/t", b"7"))]))
    S.append(("overlapping subscriptions",
              o("b", b"b") + [("b", "send", subscribe(2, [(t + b"/o/a", 0), (t + b"/o/#", 1)]))] +
              o("a", b"a") + [("a", "send", publish(t + b"/o/a", b"both", qos=1, pid=9))]))
    for k, (subs, sep) in enumerate([
            ([(b"/o/a", 1), (b"/o/#", 0)], False),
            ([(b"/o/#", 1), (b"/o/a", 0)], False),
            ([(b"/o/#", 1), (b"/o/a", 0)], True),
            ([(b"/o/+", 1), (b"/o/#", 0)], False),
            ([(b"/o/#", 1), (b"/o/+", 0)], False),
            ([(b"/+/a", 1), (b"/o/+", 0)], False),
            ([(b"/o/a/#", 0), (b"/o/a", 1)], False),
            ([(b"/o/+", 0), (b"/+/a", 1)], True)]):
        fs = [(t + b"/%d" % k + f, q) for f, q in subs]
        if sep:
            sub = [("b", "send", subscribe(1, fs[:1])), ("b", "send", subscribe(2, fs[1:]))]
        else:
            sub = [("b", "send", subscribe(1, fs))]
        S.append(("overlap %d" % k, o("b", b"b") + sub + o("a", b"a") +
                  [("a", "send", publish(t + b"/%d/o/a" % k, b"x", qos=1, pid=9))]))
    S.append(("QoS 1 both ways",
              o("b", b"b") + [("b", "send", subscribe(3, [(t + b"/q", 1)]))] +
              o("a", b"a") +
              [("a", "send", publish(t + b"/q", b"one", qos=1, pid=7)),
               ("b", "send", puback(1)),
               ("a", "send", publish(t + b"/q", b"two", qos=1, pid=8)),
               ("b", "send", puback(2))]))
    S.append(("QoS 1 to a QoS 0 subscription",
              o("b", b"b") + [("b", "send", subscribe(3, [(t + b"/d", 0)]))] +
              o("a", b"a") + [("a", "send", publish(t + b"/d", b"down", qos=1, pid=4))]))
    S.append(("QoS 2 asked, 1 granted",
              o("b", b"b") + [("b", "send", subscribe(6, [(t + b"/g", 2), (t + b"/h", 0)]))]))
    S.append(("retained",
              o("a", b"a") +
              [("a", "send", publish(t + b"/r", b"kept", retain=True)),
               ("a", "send", publish(t + b"/r2", b"kept2", qos=1, pid=3, retain=True))] +
              o("b", b"b") +
              [("b", "send", subscribe(1, [(t + b"/+", 1)])),
               ("a", "send", publish(t + b"/r", b"live")),
               ("a", "send", publish(t + b"/r", b"newer", retain=True)),
               ("a", "send", publish(t + b"/r2", b"", retain=True))] +
              o("c", b"c") + [("c", "send", subscribe(1, [(t + b"/#", 0)]))] +
              # what it kept is cleared, or a later # subscriber of any
              # run sees it
              [("a", "send", publish(t + b"/r", b"", retain=True))]))
    S.append(("retained order",
              o("a", b"a") +
              [("a", "send", publish(t + b"/x/1/z", b"1", retain=True)),
               ("a", "send", publish(t + b"/y", b"2", retain=True)),
               ("a", "send", publish(t + b"/x/2", b"3", retain=True)),
               ("a", "send", publish(t + b"/p", b"4", retain=True)),
               ("a", "send", publish(t + b"/p/c", b"5", retain=True))] +
              o("b", b"b") + [("b", "send", subscribe(1, [(t + b"/#", 0)]))] +
              [("a", "send", publish(t + x, b"", retain=True))
               for x in (b"/x/1/z", b"/y", b"/x/2", b"/p", b"/p/c")]))
    S.append(("unsubscribe",
              o("b", b"b") + [("b", "send", subscribe(1, [(t + b"/u", 0)]))] +
              o("a", b"a") +
              [("a", "send", publish(t + b"/u", b"before")),
               ("b", "send", unsubscribe(2, [t + b"/u"])),
               ("a", "send", publish(t + b"/u", b"after"))]))
    S.append(("$ topics",
              o("b", b"b") + [("b", "send", subscribe(1, [(b"#", 0), (b"+/" + t, 0)]))] +
              o("c", b"c") + [("c", "send", subscribe(1, [(b"$" + t + b"/#", 0)]))] +
              o("a", b"a") + [("a", "send", publish(b"$" + t + b"/x", b"dollar"))]))
    S.append(("keep-alive",
              o("a", b"a", keepalive=1) + [("a", "sleep", 8.0)]))
    return S


def many(port, tag, n):
    """many connects n subscribers to one topic, publishes three
    messages to it, and answers each subscriber's stream."""
    t = tag.encode()
    subs = []
    for k in range(n):
        c = Client(port)
        c.send(connect(t + b"-m%d" % k))
        c.send(subscribe(1, [(t + b"/many", 0)]))
        subs.append(c)
    settle({k: c for k, c in enumerate(subs)}, cap=30.0)
    a = Client(port)
    a.send(connect(t + b"-pub"))
    for m in (b"one", b"two", b"three"):
        a.send(publish(t + b"/many", m))
    settle({k: c for k, c in enumerate(subs)}, quiet=1.0, cap=60.0)
    out = [c.result() for c in subs]
    for c in subs + [a]:
        c.s.close()
    return out


def run_all(port, tag):
    return {name: play(port, steps) for name, steps in sessions(tag)}


def main():
    first = run_all(ORACLE, "o1")
    # MQTTCHECK_NOCONTROL=1 skips the second run of the oracle: the
    # sabotage runner's copies, whose control the gate ran already
    if __import__("os").environ.get("MQTTCHECK_NOCONTROL") == "1":
        second = None
    else:
        second = run_all(ORACLE, "o2")
    usable = []
    for name in first:
        if second is None:
            usable.append(name)
            continue
        a = {k: [p.replace(b"o1", b"TAG") for p in v] for k, v in first[name].items()}
        b = {k: [p.replace(b"o2", b"TAG") for p in v] for k, v in second[name].items()}
        if a == b:
            usable.append(name)
        else:
            print("control: %s depends on timing; not used" % name)
    print("control: %d of %d sessions answer alike twice from mosquitto" % (len(usable), len(first)))
    # A session the control cannot use is a check the gate does not
    # make.  It fails the gate rather than shrink it (a knob that
    # dropped 17 sessions unseen, 2026-12-02).
    for name in first:
        if name not in usable:
            check("control: session '%s' answers alike twice from mosquitto" % name, False)
    if BUS is None:
        for name in usable:
            print("  %-28s %s" % (name, {k: [p.hex() for p in v] for k, v in first[name].items()}))
        return
    got = run_all(BUS, "o1")
    # many subscribers: each of the bus's must receive what a
    # subscriber of mosquitto receives
    ref = many(ORACLE, "m1", 5)
    check("control: mosquitto's subscribers agree with each other", all(x == ref[0] for x in ref))
    n = int(__import__("os").environ.get("MQTTCHECK_MANY", "1000"))
    mine = many(BUS, "m1", n)
    same = sum(1 for x in mine if x == ref[0])
    check("%d subscribers on the bus each receive what mosquitto's do" % n, same == n,
          "(%d of %d; one got %s)" % (same, n, [p.hex() for p in mine[0]]))
    for name in usable:
        check("session '%s' answers as mosquitto does" % name, got[name] == first[name],
              "\n    bus       %s\n    mosquitto %s" % (
                  {k: [p.hex() for p in v] for k, v in got[name].items()},
                  {k: [p.hex() for p in v] for k, v in first[name].items()}))
    if failures:
        print("mqttcheck: %d sessions agree, %d FAILED" % (passed, len(failures)))
        sys.exit(1)
    print("mqttcheck: %d sessions answered byte for byte as mosquitto 2.0.20 answers" % passed)


main()
