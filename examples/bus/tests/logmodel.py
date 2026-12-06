"""logmodel.py is the log's rules (docs/log.md) as a Python model.

It is written from docs/log.md alone, not from the bus's code.  Each
method takes a request as the HTTP API sees it and answers
(status, body), the body as parsed JSON, or a string for a refusal.  A
refusal's text is not compared, only its status.  logcheck.py sends the
same requests to the bus and compares the answers.

The model keeps everything in memory.  A restart of the bus must change
nothing, so the model has no restart.
"""
import re

MIN_TIME = 946684800000
MAX_TIME = 4102444800000
SEG_DEFAULT = 10000
MAX_FIELDS = 200
MAX_ROWS = 100000
MAX_READ = 10000
NAME = re.compile(r"^[A-Za-z0-9._-]{1,64}$")


def valid_name(s):
    return isinstance(s, str) and NAME.match(s) is not None


def valid_topic(t):
    if not isinstance(t, str) or not 1 <= len(t) <= 200:
        return False
    segs = t.split("/")
    for s in segs:
        if not valid_name(s) or s in (".", ".."):
            return False
    return not segs[0].startswith("_") and segs[-1] != "records"


def is_whole(v):
    return isinstance(v, int) and not isinstance(v, bool)


def is_scalar(v):
    return v is None or isinstance(v, (bool, int, float, str))


def valid_time(v):
    return is_whole(v) and MIN_TIME <= v < MAX_TIME


class Topic:
    def __init__(self, name, rule):
        self.name = name
        self.rule = rule
        self.seg_records = SEG_DEFAULT
        self.retain_ms = 0
        self.retain_records = 0
        self.segments = []          # each: list of (offset, fields, values)
        self.next = 0
        self.newest = None
        self.last_seq = {}          # producer -> last sequence number stored

    def first(self):
        return self.segments[0][0][0] if self.segments else self.next

    def held(self):
        return sum(len(s) for s in self.segments)

    def state(self):
        return {"topic": self.name, "rule": self.rule, "first": self.first(),
                "next": self.next, "newest": self.newest, "records": self.held(),
                "segments": len(self.segments), "segmentRecords": self.seg_records,
                "retainMs": self.retain_ms, "retainRecords": self.retain_records}

    def store(self, fields, values):
        closed = False
        if not self.segments:
            self.segments.append([])
        elif len(self.segments[-1]) >= self.seg_records:
            self.segments.append([])
            closed = True
        self.segments[-1].append((self.next, fields, values))
        self.next += 1
        if self.newest is None or values[0] > self.newest:
            self.newest = values[0]
        if closed:
            # after the row that started the new segment is stored
            self.retain()

    def retain(self):
        # runs when a segment closes; never removes the open (last) one
        while len(self.segments) > 1:
            seg = self.segments[0]
            seg_newest = max(r[2][0] for r in seg)
            by_age = self.retain_ms > 0 and seg_newest < self.newest - self.retain_ms
            by_count = (self.retain_records > 0
                        and self.held() - len(seg) >= self.retain_records)
            if not (by_age or by_count):
                return
            self.segments.pop(0)

    def records(self):
        for seg in self.segments:
            for r in seg:
                yield r


class Model:
    def __init__(self):
        self.topics = {}
        self.groups = {}            # (group, topic) -> offset

    # ---- topics -------------------------------------------------------

    def put_topic(self, name, body):
        if not valid_topic(name):
            return 400, "topic name"
        if not isinstance(body, dict):
            return 400, "body"
        rule = body.get("rule")
        if "rule" in body and rule not in ("time", "seq"):
            return 400, "rule"
        for k in ("segmentRecords", "retainMs", "retainRecords"):
            if k in body and not is_whole(body[k]):
                return 400, k
        if "segmentRecords" in body and not 1 <= body["segmentRecords"] <= 10000000:
            return 400, "segmentRecords"
        for k in ("retainMs", "retainRecords"):
            if k in body and body[k] < 0:
                return 400, k
        t = self.topics.get(name)
        created = t is None
        if created:
            t = Topic(name, rule or "time")
        elif "rule" in body and rule != t.rule:
            return 409, "rule"
        if "segmentRecords" in body:
            t.seg_records = body["segmentRecords"]
        if "retainMs" in body:
            t.retain_ms = body["retainMs"]
        if "retainRecords" in body:
            t.retain_records = body["retainRecords"]
        self.topics[name] = t
        return (201 if created else 200), t.state()

    def get_topic(self, name):
        if not valid_topic(name):
            return 400, "topic name"
        t = self.topics.get(name)
        if t is None:
            return 404, "no topic"
        return 200, t.state()

    def list_topics(self):
        return 200, {"topics": sorted(self.topics)}

    # ---- producing ----------------------------------------------------

    def produce(self, name, body):
        if not valid_topic(name):
            return 400, "topic name"
        t = self.topics.get(name)
        rule = t.rule if t else "time"
        why = self._check(body, rule)
        if why:
            return 400, why
        if t is None:
            t = Topic(name, "time")
            self.topics[name] = t
        fields = list(body["fields"])
        stored = skipped = 0
        first = None
        for i, row in enumerate(body["rows"]):
            if rule == "time":
                ok = t.newest is None or row[0] > t.newest
            else:
                p, s = body["producer"], body["seq"] + i
                ok = p not in t.last_seq or s > t.last_seq[p]
                if ok:
                    t.last_seq[p] = s
            if ok:
                if first is None:
                    first = t.next
                t.store(fields, list(row))
                stored += 1
            else:
                skipped += 1
        return 200, {"stored": stored, "skipped": skipped, "first": first,
                     "next": t.next, "newest": t.newest}

    def _check(self, body, rule):
        if not isinstance(body, dict):
            return "body"
        f = body.get("fields")
        if not isinstance(f, list) or not 1 <= len(f) <= MAX_FIELDS:
            return "fields"
        if any(not valid_name(x) for x in f) or len(set(f)) != len(f) or f[0] != "time":
            return "fields"
        rows = body.get("rows")
        if not isinstance(rows, list) or len(rows) > MAX_ROWS:
            return "rows"
        prev = None
        for r in rows:
            if not isinstance(r, list) or len(r) != len(f):
                return "row length"
            if any(not is_scalar(v) for v in r):
                return "row value"
            if not valid_time(r[0]):
                return "row time"
            if rule == "time":
                if prev is not None and r[0] <= prev:
                    return "times do not increase"
                prev = r[0]
        if rule == "time":
            if "producer" in body or "seq" in body:
                return "producer under time"
        else:
            if not valid_name(body.get("producer")):
                return "producer"
            s = body.get("seq")
            if not is_whole(s) or s < 0:
                return "seq"
        return None

    # ---- reading ------------------------------------------------------

    def read(self, name, frm=None, since=None, mx=None):
        """read answers what a read with wait=0 answers.  A read that
        waits and gets nothing answers the same."""
        if not valid_topic(name):
            return 400, "topic name"
        t = self.topics.get(name)
        if t is None:
            return 404, "no topic"
        if mx is None:
            mx = 1000
        if not is_whole(mx) or not 1 <= mx <= MAX_READ:
            return 400, "max"
        if since is not None:
            if not is_whole(since):
                return 400, "since"
            start = t.next
            for off, _, vals in t.records():
                if vals[0] >= since:
                    start = off
                    break
        else:
            if frm is None:
                frm = 0
            if not is_whole(frm) or frm < 0:
                return 400, "from"
            if frm > t.next:
                return 400, "from past next"
            start = max(frm, t.first())
        groups = []
        n = 0
        last = None
        for off, fields, vals in t.records():
            if off < start or n >= mx:
                continue
            if not groups or groups[-1]["fields"] != fields:
                groups.append({"fields": fields, "rows": []})
            groups[-1]["rows"].append([off] + vals)
            n += 1
            last = off
        nxt = start if last is None else last + 1
        return 200, {"first": t.first(), "next": nxt, "records": groups}

    # ---- groups ---------------------------------------------------------

    def put_group(self, group, name, body):
        if not valid_name(group) or not valid_topic(name):
            return 400, "name"
        t = self.topics.get(name)
        if t is None:
            return 404, "no topic"
        if not isinstance(body, dict):
            return 400, "body"
        o = body.get("offset")
        if not is_whole(o) or not 0 <= o <= t.next:
            return 400, "offset"
        self.groups[(group, name)] = o
        return 200, {"offset": o}

    def get_group(self, group, name):
        if not valid_name(group) or not valid_topic(name):
            return 400, "name"
        if (group, name) not in self.groups:
            return 404, "no place"
        return 200, {"offset": self.groups[(group, name)]}
