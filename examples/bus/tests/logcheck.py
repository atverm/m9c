"""logcheck.py holds the bus to the log's rules (docs/log.md).

    python3 -I tests/logcheck.py PATH-TO-BUS

It starts the bus on a fresh data folder and sends seeded random
requests to it and to logmodel.Model.  Every answer's status must
agree, and every successful answer's body must agree as parsed JSON.
Now and then it kills the bus with SIGKILL and starts it again on the
same folder: the answers after must still agree, because a restart
changes nothing (docs/log.md, "Restart").  Then it checks the long poll
by the clock.

LOGCHECK_SEED (default 1), LOGCHECK_OPS (default 3000) and
LOGCHECK_PORT (default 18780) change the run.  Each check prints its
own name on failure, so a sabotage run can tell which turned red.
"""
import json
import os
import random
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logmodel  # noqa: E402

BUS = sys.argv[1]
SEED = int(os.environ.get("LOGCHECK_SEED", "1"))
OPS = int(os.environ.get("LOGCHECK_OPS", "3000"))
PORT = int(os.environ.get("LOGCHECK_PORT", "18780"))
BASE = "http://127.0.0.1:%d" % PORT

failures = []
counts = {}


def check(name, ok, detail=""):
    if not ok:
        failures.append(name)
        if failures.count(name) <= 3:
            print("FAIL: %s %s" % (name, detail), flush=True)


class Bus:
    def __init__(self, data):
        self.data = data
        self.p = None

    def start(self):
        try:
            self.p = subprocess.Popen([BUS, "serve", "--data=" + self.data, "--port=%d" % PORT]
                                      + os.environ.get("BUS_ARGS", "").split(),
                                      stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
        except OSError:
            return False
        end = time.monotonic() + 20
        while time.monotonic() < end:
            try:
                if call("GET", "/healthz")[0] == 200:
                    return True
            except OSError:
                pass
            if self.p.poll() is not None:
                return False
            time.sleep(0.05)
        return False

    def kill(self):
        if self.p is not None and self.p.poll() is None:
            self.p.send_signal(signal.SIGKILL)   # this run's own PID
            self.p.wait()


def call(method, path, body=None, timeout=40):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, data=data, method=method)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read()
            status = r.status
    except urllib.error.HTTPError as e:
        raw = e.read()
        status = e.code
    try:
        parsed = json.loads(raw) if raw else None
    except ValueError:
        parsed = raw.decode("utf-8", "replace")
    return status, parsed


def tpath(name):
    return urllib.parse.quote(name, safe="/")


# ---- the requests ---------------------------------------------------

TOPICS = ["air/0a1b2c3d4e5f", "lab/t1/temp", "lab/t1/rh", "seqs/a", "x", "deep/a/b/c/d"]
BAD_TOPICS = ["_hidden", "a//b", "a/../b", "sp ace", "a/" + "z" * 65, "", "/lead", "trail/",
              "a/records"]
FIELDSETS = [["time", "co2"], ["time", "co2", "pm02"], ["time", "temp", "rh", "ok"],
             ["time", "note"]]
STRINGS = ["", "a", "CO\u2082", "\u00e9t\u00e9", 'quote " and \\ back', "line\nfeed", "tab\t"]


def value(r):
    k = r.random()
    if k < 0.35:
        return r.randint(-10**6, 10**6)
    if k < 0.55:
        return r.choice([0.5, -1.25, 3.0e-7, 1234.5678, 1e21, 0.1])
    if k < 0.7:
        return r.choice(STRINGS)
    if k < 0.8:
        return r.choice([True, False])
    if k < 0.9:
        return None
    return r.randint(-2**53, 2**53)


class Gen:
    """Gen makes requests.  It keeps a clock per topic so that most
    batches are new, and keeps the batches sent so that some are sent
    again."""

    def __init__(self, r):
        self.r = r
        self.clock = {t: 1795969093000 for t in TOPICS}
        self.sent = []
        self.seq = {}

    def batch(self, topic, rule):
        r = self.r
        fields = r.choice(FIELDSETS)
        n = r.choice([0, 1, 1, 2, 3, 5, 8])
        rows = []
        t = self.clock[topic] - r.choice([0, 0, 0, 4000])     # sometimes overlaps
        for _ in range(n):
            t += r.choice([1, 2000, 2000, 60000])
            rows.append([t] + [value(r) for _ in fields[1:]])
        if rows:
            self.clock[topic] = max(self.clock[topic], rows[-1][0])
        if rule == "seq":
            rows = rows[:]
            r.shuffle(rows)                                   # any order under seq
        body = {"fields": fields, "rows": rows}
        if rule == "seq":
            p = r.choice(["p1", "p2", "dev.3"])
            s = self.seq.get(p, 0) + r.choice([0, 0, 1, 5]) - r.choice([0, 0, 2])
            body["producer"] = p
            body["seq"] = max(s, 0)
            self.seq[p] = max(self.seq.get(p, 0), body["seq"] + len(rows))
        return body

    def bad_batch(self):
        r = self.r
        good = {"fields": ["time", "co2"], "rows": [[1795969093000, 1]]}
        k = r.randrange(11)
        b = json.loads(json.dumps(good))
        if k == 0:
            b["fields"] = ["co2", "time"]
        elif k == 1:
            b["fields"] = ["time", "time"]
        elif k == 2:
            b["rows"] = [[1795969093000]]
        elif k == 3:
            b["rows"] = [[1795969093000, [1]]]
        elif k == 4:
            b["rows"] = [[1795969093000, {"a": 1}]]
        elif k == 5:
            b["rows"] = [[1795969093000.5, 1]]
        elif k == 6:
            b["rows"] = [[946684799999, 1]]
        elif k == 7:
            b["rows"] = [[4102444800000, 1]]
        elif k == 8:
            b["rows"] = [[1795969093000, 1], [1795969093000, 2]]
        elif k == 9:
            b["fields"] = ["time", "bad name"]
        else:
            b = [1, 2]
        return b


def compare(kind, req, got, want):
    counts[kind] = counts.get(kind, 0) + 1
    gs, gb = got
    ws, wb = want
    if gs != ws:
        check(kind + ": the status agrees with the model", False,
              "(%s: bus %s %r, model %s %r)" % (req, gs, str(gb)[:200], ws, str(wb)[:200]))
        return
    if 200 <= ws < 300:
        check(kind + ": the answer agrees with the model", gb == wb,
              "(%s:\n  bus   %s\n  model %s)" % (req, json.dumps(gb)[:600], json.dumps(wb)[:600]))


def run_ops(bus, model):
    r = random.Random(SEED)
    g = Gen(r)
    restarts = 0
    # the seq topic is made first, so that its rule is seq
    compare("put topic", "PUT seqs/a", call("PUT", "/api/v1/topics/seqs/a", {"rule": "seq"}),
            model.put_topic("seqs/a", {"rule": "seq"}))
    for i in range(OPS):
        k = r.random()
        topic = r.choice(TOPICS)
        rule = model.topics[topic].rule if topic in model.topics else "time"
        if k < 0.38:
            body = g.batch(topic, rule)
            g.sent.append((topic, body))
            compare("produce", "POST " + topic,
                    call("POST", "/api/v1/topics/%s/records" % tpath(topic), body),
                    model.produce(topic, body))
        elif k < 0.46 and g.sent:
            topic, body = r.choice(g.sent)
            compare("produce again", "POST again " + topic,
                    call("POST", "/api/v1/topics/%s/records" % tpath(topic), body),
                    model.produce(topic, body))
        elif k < 0.50:
            body = g.bad_batch()
            compare("produce refused", "POST bad " + topic,
                    call("POST", "/api/v1/topics/%s/records" % tpath(topic), body),
                    model.produce(topic, body))
        elif k < 0.53:
            bad = r.choice(BAD_TOPICS)
            compare("bad topic", "POST to %r" % bad,
                    call("POST", "/api/v1/topics/%s/records" % tpath(bad),
                         {"fields": ["time"], "rows": []}),
                    model.produce(bad, {"fields": ["time"], "rows": []}))
        elif k < 0.58:
            body = {}
            if r.random() < 0.5:
                body["segmentRecords"] = r.choice([1, 2, 3, 5, 8, 100000, 0])
            if r.random() < 0.4:
                body["retainMs"] = r.choice([0, 60000, 600000, -1])
            if r.random() < 0.4:
                body["retainRecords"] = r.choice([0, 3, 10, 40])
            if r.random() < 0.1:
                body["rule"] = r.choice(["time", "seq", "fast"])
            compare("put topic", "PUT %s %s" % (topic, json.dumps(body)),
                    call("PUT", "/api/v1/topics/" + tpath(topic), body),
                    model.put_topic(topic, body))
        elif k < 0.75:
            q = {}
            frm = mx = None
            if r.random() < 0.85:
                hi = model.topics[topic].next if topic in model.topics else 3
                frm = r.randint(0, hi + 1)
                q["from"] = frm
            if r.random() < 0.6:
                mx = r.choice([1, 2, 5, 1000, 10000, 0, 10001])
                q["max"] = mx
            compare("read", "GET %s ?%s" % (topic, urllib.parse.urlencode(q)),
                    call("GET", "/api/v1/topics/%s/records?%s" % (tpath(topic), urllib.parse.urlencode(q))),
                    model.read(topic, frm=frm, mx=mx))
        elif k < 0.80:
            since = r.choice([1795969093000, g.clock[topic] - 10000, g.clock[topic] + 1, 0])
            compare("read since", "GET %s since %d" % (topic, since),
                    call("GET", "/api/v1/topics/%s/records?since=%d" % (tpath(topic), since)),
                    model.read(topic, since=since))
        elif k < 0.86:
            compare("topic state", "GET " + topic,
                    call("GET", "/api/v1/topics/" + tpath(topic)), model.get_topic(topic))
        elif k < 0.88:
            compare("list", "GET topics", call("GET", "/api/v1/topics"), model.list_topics())
        elif k < 0.95:
            group = r.choice(["g1", "readers.a", "bad group"])
            if r.random() < 0.5:
                hi = model.topics[topic].next if topic in model.topics else 2
                # the edges every time, then anything between
                body = {"offset": r.choice([-1, 0, hi, hi + 1, r.randint(0, hi)])}
                compare("group put", "PUT %s %s %s" % (group, topic, body),
                        call("PUT", "/api/v1/groups/%s/topics/%s" % (tpath(group), tpath(topic)), body),
                        model.put_group(group, topic, body))
            else:
                compare("group get", "GET %s %s" % (group, topic),
                        call("GET", "/api/v1/groups/%s/topics/%s" % (tpath(group), tpath(topic))),
                        model.get_group(group, topic))
        elif k < 0.965:
            bus.kill()
            restarts += 1
            check("restart: the bus starts again on its data", bus.start())
        else:
            # every topic's state, as a sweep, often after a restart
            for t in TOPICS:
                compare("topic state", "GET " + t,
                        call("GET", "/api/v1/topics/" + tpath(t)), model.get_topic(t))
    return restarts


def long_poll(model):
    t = "poll/a"
    model.produce(t, {"fields": ["time", "v"], "rows": [[1795969093000, 1]]})
    call("POST", "/api/v1/topics/poll/a/records",
         {"fields": ["time", "v"], "rows": [[1795969093000, 1]]})
    t0 = time.monotonic()
    got = call("GET", "/api/v1/topics/poll/a/records?from=1&wait=300")
    dt = time.monotonic() - t0
    compare("long poll", "wait 300 with nothing new", got, model.read(t, frm=1))
    check("long poll: an empty read waits its time, not more", 0.28 <= dt <= 1.5, "(%.3f s)" % dt)

    body = {"fields": ["time", "v"], "rows": [[1795969095000, 2]]}

    def later():
        time.sleep(0.3)
        call("POST", "/api/v1/topics/poll/a/records", body)
    th = threading.Thread(target=later)
    th.start()
    t0 = time.monotonic()
    got = call("GET", "/api/v1/topics/poll/a/records?from=1&wait=5000")
    dt = time.monotonic() - t0
    th.join()
    model.produce(t, body)
    compare("long poll", "wait 5000, a record after 0.3 s", got, model.read(t, frm=1))
    check("long poll: a record ends the wait at once", 0.25 <= dt <= 1.5, "(%.3f s)" % dt)


def crash_case(bus, model):
    """crash_case makes, by hand, the files a crash in the middle of a
    batch leaves (docs/log.md, "Restart").  It stops the bus after a
    batch, puts back the state.json from before that batch, and
    appends half a line to the batch's segment.  After a restart every
    answer must be the model's: the records past the old state.json are
    read back, and the cut line is dropped."""
    t = "crash/a"
    put = {"rule": "seq", "segmentRecords": 4}
    compare("crash", "PUT crash/a", call("PUT", "/api/v1/topics/crash/a", put),
            model.put_topic(t, put))
    b1 = {"fields": ["time", "v"], "rows": [[1795969093000, 1], [1795969094000, 2]],
          "producer": "p", "seq": 0}
    compare("crash", "first batch", call("POST", "/api/v1/topics/crash/a/records", b1),
            model.produce(t, b1))
    folder = os.path.join(bus.data, "topics", "crash", "a")
    with open(os.path.join(folder, "state.json"), "rb") as f:
        before = f.read()
    b2 = {"fields": ["time", "v"], "rows": [[1795969099000, 3], [1795969098000, 4],
                                            [1795969097000, 5]],
          "producer": "p", "seq": 2}
    compare("crash", "second batch", call("POST", "/api/v1/topics/crash/a/records", b2),
            model.produce(t, b2))
    bus.kill()
    with open(os.path.join(folder, "state.json"), "wb") as f:
        f.write(before)
    segs = sorted(n for n in os.listdir(folder) if n.endswith(".seg"))
    with open(os.path.join(folder, segs[-1]), "ab") as f:
        f.write(b'[99,"p",9,1795969100000,')
    check("crash: the bus starts again on the files a crash left", bus.start())
    compare("crash", "state after", call("GET", "/api/v1/topics/crash/a"), model.get_topic(t))
    compare("crash", "records after", call("GET", "/api/v1/topics/crash/a/records"),
            model.read(t))
    compare("crash", "the second batch again",
            call("POST", "/api/v1/topics/crash/a/records", b2), model.produce(t, b2))

    # A crash after state.json and before retention's removals leaves a
    # segment wholly before the topic's first: a restart removes it.
    t = "crash/b"
    put = {"segmentRecords": 2, "retainRecords": 2}
    compare("crash", "PUT crash/b", call("PUT", "/api/v1/topics/crash/b", put),
            model.put_topic(t, put))
    folder = os.path.join(bus.data, "topics", "crash", "b")
    saved = {}
    for i in range(6):
        b = {"fields": ["time", "v"], "rows": [[1795969093000 + i * 1000, i]]}
        for n in os.listdir(folder):
            if n.endswith(".seg"):
                # Retention may remove a segment between the listing and
                # the open; one so removed has nothing left to save (CI
                # on 659ac548, 2026-12-17).
                try:
                    with open(os.path.join(folder, n), "rb") as f:
                        saved[n] = f.read()
                except FileNotFoundError:
                    pass
        compare("crash", "batch %d" % i, call("POST", "/api/v1/topics/crash/b/records", b),
                model.produce(t, b))
    bus.kill()
    gone = [n for n in saved if not os.path.exists(os.path.join(folder, n))]
    check("crash: retention removed a segment to put back", len(gone) > 0)
    for n in gone:
        with open(os.path.join(folder, n), "wb") as f:
            f.write(saved[n])
    check("crash: the bus starts again with a removed segment put back", bus.start())
    compare("crash", "state with a segment put back",
            call("GET", "/api/v1/topics/crash/b"), model.get_topic(t))
    compare("crash", "records with a segment put back",
            call("GET", "/api/v1/topics/crash/b/records"), model.read(t))


def main():
    data = tempfile.mkdtemp(prefix="logcheck.")
    bus = Bus(data)
    if not bus.start():
        print("FAIL: the bus does not start (%s serve --data=%s --port=%d)" % (BUS, data, PORT))
        sys.exit(1)
    model = logmodel.Model()
    try:
        restarts = run_ops(bus, model)
        long_poll(model)
        crash_case(bus, model)
    finally:
        bus.kill()
    total = sum(counts.values())
    kinds = ", ".join("%s %d" % (k, counts[k]) for k in sorted(counts))
    if failures:
        print("logcheck: %d requests compared, %d FAILED (seed %d)" % (total, len(failures), SEED))
        sys.exit(1)
    print("logcheck: %d requests agree with the model (seed %d, %d restarts): %s"
          % (total, SEED, restarts, kinds))
    # what the run reached, so that a green run shows it exercised
    # retention, several segments and both rules
    for name in sorted(model.topics):
        t = model.topics[name]
        print("logcheck:   %-18s %-4s first %4d next %4d segments %2d segmentRecords %d"
              % (name, t.rule, t.first(), t.next, len(t.segments), t.seg_records))


main()
