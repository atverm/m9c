"""jsonpath.py judges Json.Path by the JSONPath compliance test suite (RFC 9535).

    python3 -I jsonpath.py JsonPathCts jsonpath/cts.json ANSWERED OUTSIDE INVALID

JsonPathCts (M9) prints what Json.Path did with every case.  This script
knows the suite and nothing of the implementation.  For each case:

  the suite calls the selector invalid
      Path must refuse it (as invalid or as outside its subset).
  the selector is valid and inside the subset (decided here, see subset())
      Path must answer the first node of the suite's result, by value, or
      NONE when the result is empty.  Where the suite gives alternatives
      (an object's member order is not fixed), the first node of any one.
  the selector is valid and outside the subset
      Path must refuse it as outside the subset.  It must not answer, and
      it must not call it invalid.

The counts of answered, outside and invalid cases are held, so that the
subset cannot shrink unseen.

The control runs first: the driver's own lines with one answer changed,
one answer dropped to NONE and one refusal turned into an answer must each
be reported.  A judge that passes them is blind and says so.

Exit 0 when every case holds and the counts are the held ones.
"""
import json
import subprocess
import sys


def strip_strings(sel):
    """the selector with each string literal replaced by S (escapes passed over)"""
    out, i = [], 0
    while i < len(sel):
        c = sel[i]
        if c in "'\"":
            j = i + 1
            while j < len(sel) and sel[j] != c:
                j += 2 if sel[j] == "\\" else 1
            out.append("S")
            i = j + 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


def subset(sel):
    """Is this VALID selector inside Json.Path's subset?  The reason when not.

    The subset: $, .name, ['name'], [index], and a filter of one == or !=
    between singular paths and literals.  Everything else the RFC has is
    outside: it is told here by its sign in the selector, strings set aside.
    """
    s = strip_strings(sel)
    for sign, why in (("*", "wildcard"), ("..", "descendant"), (":", "slice"), (",", "several selectors"),
                      ("<", "ordering"), (">", "ordering"), ("&&", "and"), ("||", "or"), ("(", "parentheses or function")):
        if sign in s:
            return why
    if "!" in s.replace("!=", ""):
        return "negation"
    if s.count("?") > s.count("==") + s.count("!="):
        return "existence test"
    return None


def canon(v):
    return json.dumps(v, sort_keys=True, ensure_ascii=True)


def judge(tests, lines):
    """(failures, counts): the messages of what does not hold, and how many cases Path answered, refused as outside, refused as invalid"""
    fails = []
    counts = {"answered": 0, "outside": 0, "invalid": 0}
    if len(lines) != len(tests):
        return ["the driver printed %d lines for %d cases" % (len(lines), len(tests))], counts
    for i, (t, line) in enumerate(zip(tests, lines)):
        parts = line.split("\t", 2)
        if len(parts) != 3 or parts[0] != str(i):
            fails.append("case %d: a line that is not the driver's: %r" % (i, line[:80]))
            continue
        status, payload = parts[1], parts[2]
        name = "case %d (%s) %r" % (i, t["name"], t["selector"])
        if status == "error":
            fails.append("%s: the driver reports an error: %s" % (name, payload))
        elif t.get("invalid_selector"):
            if status not in ("invalid", "outside"):
                fails.append("%s: an invalid selector is not refused (%s %s)" % (name, status, payload[:60]))
            else:
                counts["invalid"] += 1
        else:
            why = subset(t["selector"])
            if why:
                if status != "outside":
                    fails.append("%s: outside the subset (%s) and not refused as such (%s %s)" % (name, why, status, payload[:60]))
                else:
                    counts["outside"] += 1
                continue
            alts = t["results"] if "results" in t else [t["result"]]
            want = {canon(a[0]) if a else None for a in alts}
            if status == "hit":
                try:
                    got = canon(json.loads(payload))
                except ValueError:
                    fails.append("%s: the answer is no JSON: %r" % (name, payload[:60]))
                    continue
            elif status == "none":
                got = None
            else:
                fails.append("%s: inside the subset and refused (%s %s)" % (name, status, payload))
                continue
            if got not in want:
                fails.append("%s: the first node differs: Path %s, the suite %s" % (name, got, sorted(w or "nothing" for w in want)))
            else:
                counts["answered"] += 1
    return fails, counts


def control(tests, lines):
    """each of three tampered copies of the lines must be reported; the names of those that pass unseen"""
    blind = []
    hit = next(i for i, l in enumerate(lines) if l.split("\t")[1] == "hit" and not tests[i].get("invalid_selector"))
    out = next(i for i, l in enumerate(lines) if l.split("\t")[1] == "outside" and not tests[i].get("invalid_selector"))
    inv = next(i for i, l in enumerate(lines) if tests[i].get("invalid_selector"))
    for what, i, new in (("an answer changed", hit, '%d\thit\t"tampered by the control"' % hit),
                         ("an answer dropped to NONE", hit, "%d\tnone\t" % hit),
                         ("a refusal outside the subset turned into an answer", out, "%d\tnone\t" % out),
                         ("an invalid selector answered", inv, "%d\tnone\t" % inv)):
        tampered = list(lines)
        tampered[i] = new
        fails, _ = judge(tests, tampered)
        if not any(f.startswith("case %d " % i) for f in fails):
            blind.append(what)
    return blind


def main():
    driver, suite = sys.argv[1], sys.argv[2]
    held = dict(zip(("answered", "outside", "invalid"), map(int, sys.argv[3:6])))
    tests = json.load(open(suite, encoding="utf-8"))["tests"]
    r = subprocess.run([driver, suite], capture_output=True, timeout=120)
    if r.returncode != 0:
        print("FAIL: jsonpath: the driver ended with %d: %s" % (r.returncode, r.stdout.decode("utf-8", "replace")[:300]))
        return 1
    lines = r.stdout.decode("utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    blind = control(tests, lines)
    if blind:
        print("FAIL: jsonpath: the judge is blind to: " + "; ".join(blind))
        return 1
    fails, counts = judge(tests, lines)
    for f in fails:
        print("FAIL: jsonpath: " + f)
    for k in ("answered", "outside", "invalid"):
        if counts[k] != held[k]:
            fails.append("count")
            print("FAIL: jsonpath: %d cases %s, %d are held" % (counts[k], k, held[k]))
    if fails:
        return 1
    print("PASS: jsonpath (%d cases of the RFC 9535 suite: %d answered as the suite says, %d refused as outside the subset, "
          "%d invalid refused; the control's four tampered answers seen)" % (len(tests), counts["answered"], counts["outside"], counts["invalid"]))
    return 0


sys.exit(main())
