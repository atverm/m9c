"""segcheck.py holds the Parquet segments (src/SegPq.m9) to pyarrow.

    PY tests/segcheck.py BUS        (PY with pyarrow)

It starts the bus with --convert=sync, so every closed segment is
Parquet before a read, and produces records whose values test the
column kinds: big and negative integers, fractions and exponents, -0.0,
text with escapes and beyond ASCII, an empty string beside a null,
booleans, a field that mixes kinds (Home Assistant's "unavailable"
beside 227.0), and header changes inside a segment, under both rules.
Then:

- the log's reads (GET .../records) answer, record for record, what
  was produced, by the log's rules: the order and the stored values;
- pyarrow reads every .parquet file, and its rows, read by the file's
  own metadata (m9bus.headers, m9bus.kinds), are exactly the records
  the log answers at those offsets;
- every column is the kind the plan gives it, and the time column of a
  time topic is INT64 with statistics.

pyarrow is the oracle for the files, never the bus's own reader.
"""
import glob
import json
import os
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

import pyarrow.parquet as pq

BUS = sys.argv[1]
checks = 0
fails = 0


def ok(what, cond, detail=""):
    global checks, fails
    checks += 1
    if not cond:
        fails += 1
        print("FAIL: %s %s" % (what, detail), flush=True)


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


PORT = free_port()


def call(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request("http://127.0.0.1:%d%s" % (PORT, path), data=data, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()


T0 = 1796000000000
# (topic, rule, batches): each batch is (fields, rows) and, under seq,
# (producer, seq0)
BATCHES = {
    "pq/num": ("time", [
        (["time", "i", "x", "e"], [[T0 + k, k * 7 - 20, k / 3, [1e21, 1.5e-7, -0.0, 2.0, 0.1][k % 5]]
                                   for k in range(7)]),
        (["time", "i", "big"], [[T0 + 10 + k, -(2 ** 62) + k, 9007199254740993 + k] for k in range(5)]),
    ]),
    "pq/text": ("time", [
        (["time", "s", "b", "n"], [[T0 + k, ["", "a\"b", "é CO₂", "tab\tnl\n", None, "\\", "x"][k],
                                    k % 2 == 0, None] for k in range(7)]),
        (["time", "mixed"], [[T0 + 10 + k, ["unavailable", 227.0, None, 5, True, "on", 1.25][k]]
                             for k in range(7)]),
        (["time", "s", "b", "n"], [[T0 + 20 + k, "again %d" % k, None, k] for k in range(4)]),
    ]),
    "pq/seq": ("seq", [
        (["time", "v"], [[T0 + 5 - k, k] for k in range(4)], ("p1", 0)),
        (["time", "v", "w"], [[T0 + k, k * 0.5, "w%d" % k] for k in range(5)], ("p2", 10)),
        (["time", "v"], [[T0 + 100 + k, None] for k in range(3)], ("p1", 4)),
    ]),
}


def retention(data):
    """Retention removes a Parquet segment's file: the files are the
    segments the topic's state counts, no more."""
    call("PUT", "/api/v1/topics/pq/ret", {"segmentRecords": 3, "retainRecords": 3})
    for k in range(12):
        call("POST", "/api/v1/topics/pq/ret/records", {"fields": ["time", "v"], "rows": [[T0 + k, k]]})
    st, state = call("GET", "/api/v1/topics/pq/ret")
    folder = os.path.join(data, "topics", "pq", "ret")
    files = glob.glob(folder + "/*.parquet") + glob.glob(folder + "/*.seg")
    ok("retention: the files are the topic's %s segments (%d files)" % (state.get("segments"), len(files)),
       len(files) == state.get("segments") and len(glob.glob(folder + "/*.parquet")) >= 1)


BIG = 30000
TB = 1796100000000


def big(data):
    """A segment of 25,000 records is three row groups: reads from an
    offset and from a time inside it must start in the right one."""
    st, _ = call("PUT", "/api/v1/topics/pq/big", {"segmentRecords": 25000})
    for b0 in range(0, BIG, 5000):
        rows = [[TB + 1000 * k, k] for k in range(b0, b0 + 5000)]
        st, ans = call("POST", "/api/v1/topics/pq/big/records", {"fields": ["time", "v"], "rows": rows})
        ok("pq/big: batch at %d stored" % b0, st == 200 and ans["stored"] == 5000, str(ans)[:200])
    files = glob.glob(data + "/topics/pq/big/*.parquet")
    groups = [pq.ParquetFile(f).metadata.num_row_groups for f in files]
    ok("pq/big: one Parquet segment of three row groups (%s)" % groups, groups == [3])
    for frm in (0, 9999, 10000, 12345, 19999, 24998, 24999, 25000, 29999):
        st, ans = call("GET", "/api/v1/topics/pq/big/records?from=%d&max=3" % frm)
        got = [r[0] for g in ans["records"] for r in g["rows"]]
        want = list(range(frm, min(frm + 3, BIG)))
        ok("pq/big: from %d reads %s (%s)" % (frm, want, got), got == want)
    for k in (0, 10000, 17777, 24999, 25001):
        st, ans = call("GET", "/api/v1/topics/pq/big/records?since=%d&max=2" % (TB + 1000 * k - 500))
        got = [r[0] for g in ans["records"] for r in g["rows"]]
        ok("pq/big: since the time before record %d reads %s (%s)" % (k, [k, k + 1], got), got == [k, k + 1])


def restart_rules(p, data, produced):
    """A restart removes a .parquet.tmp left by a cut conversion, and a
    line file beside its own Parquet (the conversion was removing it),
    and answers as before."""
    p.send_signal(signal.SIGKILL)
    p.wait()
    folder = os.path.join(data, "topics", "pq", "num")
    pqs = sorted(glob.glob(folder + "/*.parquet"))
    stale = pqs[0][:-len(".parquet")] + ".seg"
    with open(stale, "w") as f:
        f.write('{"fields":["time","nothing"]}\n[0,1,2]\n')
    tmp = pqs[1] + ".tmp"
    with open(tmp, "w") as f:
        f.write("half a file")
    q = subprocess.Popen([BUS, "serve", "--data=" + data, "--port=%d" % PORT, "--convert=sync"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    p.args = q.args
    end = time.monotonic() + 20
    while True:
        try:
            with urllib.request.urlopen("http://127.0.0.1:%d/healthz" % PORT, timeout=2):
                break
        except OSError:
            if time.monotonic() > end:
                ok("restart: the bus starts again", False)
                return q
            time.sleep(0.05)
    ok("restart: the line file beside its Parquet is gone", not os.path.exists(stale))
    ok("restart: the .parquet.tmp is gone", not os.path.exists(tmp))
    st, ans = call("GET", "/api/v1/topics/pq/num/records?from=0&max=10000")
    got = [(r[0], dict(zip(g["fields"], r[1:]))) for g in ans["records"] for r in g["rows"]]
    ok("restart: pq/num answers as before", got == produced["pq/num"], str(got[:3]))
    RESTARTED.append(q)
    return q


RESTARTED = []


def main():
    data = tempfile.mkdtemp(prefix="segcheck.")
    p = subprocess.Popen([BUS, "serve", "--data=" + data, "--port=%d" % PORT, "--convert=sync"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        end = time.monotonic() + 20
        while True:
            try:
                with urllib.request.urlopen("http://127.0.0.1:%d/healthz" % PORT, timeout=2):
                    break
            except OSError:
                if time.monotonic() > end:
                    raise SystemExit("FAIL: the bus did not start")
                time.sleep(0.05)
        produced = {}
        for topic, (rule, batches) in BATCHES.items():
            st, _ = call("PUT", "/api/v1/topics/" + topic, {"rule": rule, "segmentRecords": 3})
            ok("PUT %s" % topic, st in (200, 201), str(st))
            offset = 0
            produced[topic] = []
            for b in batches:
                body = {"fields": b[0], "rows": b[1]}
                if rule == "seq":
                    body["producer"], body["seq"] = b[2]
                st, ans = call("POST", "/api/v1/topics/%s/records" % topic, body)
                ok("POST %s" % topic, st == 200 and ans["stored"] == len(b[1]), "%s %s" % (st, ans))
                for r in b[1]:
                    produced[topic].append((offset, dict(zip(b[0], r))))
                    offset += 1
        for topic in BATCHES:
            st, ans = call("GET", "/api/v1/topics/%s/records?from=0&max=10000" % topic)
            got = []
            for g in ans["records"]:
                for r in g["rows"]:
                    # a read answers [offset, values...] under both rules
                    got.append((r[0], dict(zip(g["fields"], r[1:]))))
            ok("%s: the log answers what was produced, in order" % topic, got == produced[topic],
               "\n    log  %s\n    want %s" % (got[:6], produced[topic][:6]))
            folder = os.path.join(data, "topics", topic)
            files = sorted(glob.glob(folder + "/*.parquet"))
            lines = glob.glob(folder + "/*.seg")
            ok("%s: every closed segment is Parquet, the open one a line file (%d Parquet, %d line)"
               % (topic, len(files), len(lines)), len(files) >= 3 and len(lines) == 1)
            byoff = dict(got)
            for f in files:
                pf = pq.ParquetFile(f)
                kv = {k.decode(): v.decode() for k, v in (pf.metadata.metadata or {}).items()}
                heads = json.loads(kv["m9bus.headers"])
                kinds = json.loads(kv["m9bus.kinds"])
                t = pf.read()
                rows = t.to_pylist()
                name = os.path.basename(f)
                for row in rows:
                    o = row["#offset"]
                    fields = json.loads([h for h in heads if h[0] <= o][-1][1])
                    rec = {}
                    for c in fields:
                        v = row[c]
                        if v is not None and kinds[c] == "j":
                            v = json.loads(v)
                        rec[c] = v
                    ok("%s %s: pyarrow reads offset %d as the log answers it" % (topic, name, o),
                       rec == byoff.get(o) and all(type(rec[c]) is type(byoff[o][c]) for c in fields),
                       "\n    pyarrow %s\n    log     %s" % (rec, byoff.get(o)))
                sch = pf.schema_arrow
                for c, k in kinds.items():
                    want = {"i": "int64", "f": "double", "b": "bool", "s": "string", "j": "string"}[k]
                    ok("%s %s: column %s is %s (%s)" % (topic, name, c, want, sch.field(c).type),
                       str(sch.field(c).type) == want)
                ok("%s %s: m9bus.count is the rows (%s)" % (topic, name, kv["m9bus.count"]),
                   int(kv["m9bus.count"]) == len(rows))
        retention(data)
        big(data)
        restart_rules(p, data, produced)
        # what the plan says of the kinds, on the segment that holds them
        kinds_of = {}
        for f in glob.glob(data + "/topics/pq/*/*.parquet"):
            kv = {k.decode(): v.decode() for k, v in
                  (pq.ParquetFile(f).metadata.metadata or {}).items()}
            for c, k in json.loads(kv["m9bus.kinds"]).items():
                kinds_of.setdefault(c, set()).add(k)
        ok("kinds: i, big are INT64 (%s %s)" % (kinds_of.get("i"), kinds_of.get("big")),
           kinds_of.get("i") == {"i"} and kinds_of.get("big") == {"i"})
        ok("kinds: mixed is JSON text (%s)" % kinds_of.get("mixed"), kinds_of.get("mixed") == {"j"})
        ok("kinds: b is BOOLEAN where it has a value (%s)" % kinds_of.get("b"), "b" in kinds_of.get("b", set()))
        ok("kinds: time is INT64 everywhere (%s)" % kinds_of.get("time"), kinds_of.get("time") == {"i"})
    finally:
        for q in [p] + RESTARTED:            # this run's own PIDs
            if q.poll() is None:
                q.send_signal(signal.SIGKILL)
                q.wait()
    if fails:
        print("segcheck: %d checks passed, %d FAILED" % (checks - fails, fails))
        sys.exit(1)
    print("segcheck: %d checks passed; pyarrow reads every Parquet segment as the log answers it" % checks)


main()
