#!/usr/bin/env python3
"""zipremote.py PROG: the judge of Zip.OpenUrl (an archive read by HTTP
ranges), against Python's zipfile on the same archives.

It writes two archives with zipfile into a scratch folder:
- a.zip: a deflated text, a stored random megabyte, an empty member, a
  UTF-8 name, a deflated member of several read blocks, and a
  1,000-byte archive comment, so the end of the central directory is
  not the file's last bytes;
- z64.zip: two members whose central directory is ZIP64 throughout:
  each size and offset 0xFFFFFFFF with the truth in the ZIP64 extra
  field, a ZIP64 end record and its locator.  zipfile writes those only
  past 4 GB, so the judge rewrites a small archive's directory by hand,
  and zipfile must read it back first;
- small.zip: 2 KB, which a server without ranges answers whole within
  the bytes asked for.
It serves them from a thread of its own, on a free port, by ranges:

  /a.zip, /z64.zip       206 with Content-Range, as a store answers
  /r/a.zip               302 to /a.zip; /r3/a.zip three redirects on
  /loop/a.zip            a redirect to itself, forever
  /norange/a.zip         200 and the whole file: no ranges
  /badrange/a.zip        206 that says another range

PROG is ZipRemote.  The judge requires each archive's names, sizes and
CRC-32s as zipfile reads them, and each member's bytes, by SHA-256.  A
small member must cost a small part of the archive's bytes.  The
redirects must be followed, the loop refused, and the two bad servers
refused by name.  A control comes first: a member whose bytes the
judge changes must be seen as changed.  Each failure prints a line;
the last line counts them; the status is 1 on any."""
import hashlib
import http.server
import os
import random
import shutil
import subprocess
import sys
import tempfile
import threading
import zipfile

prog = sys.argv[1]
checks = fails = 0
sent = {"bytes": 0, "requests": 0}


def ok(what, cond, detail=""):
    global checks, fails
    checks += 1
    if not cond:
        fails += 1
        print("zipremote: FAIL %s %s" % (what, detail))


W = tempfile.mkdtemp(prefix="m9zipremote.")
rnd = random.Random(20261205)
names = {}
with zipfile.ZipFile(os.path.join(W, "a.zip"), "w") as z:
    z.comment = b"c" * 1000
    z.writestr("text.txt", ("line %d of the text\n" * 1 % 0) * 0 + "".join("line %d\n" % i for i in range(4000)),
               compress_type=zipfile.ZIP_DEFLATED)
    z.writestr("random.bin", bytes(rnd.getrandbits(8) for _ in range(1 << 20)), compress_type=zipfile.ZIP_STORED)
    z.writestr("empty", b"", compress_type=zipfile.ZIP_DEFLATED)
    z.writestr("café/über.txt", "été\n".encode() * 100, compress_type=zipfile.ZIP_DEFLATED)
    z.writestr("big.txt", "".join("%08x" % rnd.getrandbits(32) for _ in range(150000)),
               compress_type=zipfile.ZIP_DEFLATED)
with zipfile.ZipFile(os.path.join(W, "small.zip"), "w") as z:
    z.writestr("a.txt", "small " * 300, compress_type=zipfile.ZIP_DEFLATED)


def zip64_directory(src, dst):
    """dst is src with its central directory rewritten as ZIP64: every
    member's sizes and offset 0xFFFFFFFF, the values in extra field 1,
    and a ZIP64 end record and locator before the classic one, whose
    counts and offsets say 0xFFFF and 0xFFFFFFFF."""
    import struct
    with zipfile.ZipFile(src) as z:
        infos = z.infolist()
    data = open(src, "rb").read()
    cd_off = min(i.header_offset for i in infos) if False else None
    body_end = struct.unpack("<I", data[data.rfind(b"PK\x05\x06") + 16:][:4])[0]
    out = bytearray(data[:body_end])
    cd = bytearray()
    for i in infos:
        name = i.filename.encode("utf-8")
        extra = struct.pack("<HHQQQ", 1, 24, i.file_size, i.compress_size, i.header_offset)
        cd += struct.pack("<IHHHHHHIIIHHHHHII", 0x02014B50, 45, 45, i.flag_bits, i.compress_type,
                          0, 0x21, i.CRC, 0xFFFFFFFF, 0xFFFFFFFF, len(name), len(extra), 0, 0, 0,
                          0, 0xFFFFFFFF)
        cd += name + extra
    cd_start = len(out)
    out += cd
    e64 = len(out)
    out += struct.pack("<IQHHIIQQQQ", 0x06064B50, 44, 45, 45, 0, 0, len(infos), len(infos), len(cd), cd_start)
    out += struct.pack("<IIQI", 0x07064B50, 0, e64, 1)
    out += struct.pack("<IHHHHIIH", 0x06054B50, 0, 0, 0xFFFF, 0xFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0)
    open(dst, "wb").write(bytes(out))


with zipfile.ZipFile(os.path.join(W, "plain64.zip"), "w") as z:
    z.writestr("one.bin", bytes(range(256)) * 400, compress_type=zipfile.ZIP_STORED)
    z.writestr("two.txt", b"zip64 " * 5000, compress_type=zipfile.ZIP_DEFLATED)
zip64_directory(os.path.join(W, "plain64.zip"), os.path.join(W, "z64.zip"))
with zipfile.ZipFile(os.path.join(W, "z64.zip")) as z:      # the fixture is a ZIP64 zipfile reads
    assert [i.file_size for i in z.infolist()] == [102400, 30000]
    assert z.read("two.txt") == b"zip64 " * 5000


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send_bytes(self, code, data, extra=()):
        self.send_response(code)
        for k, v in extra:
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        sent["bytes"] += len(data)
        sent["requests"] += 1

    def do_GET(self):
        p = self.path
        host = "http://127.0.0.1:%d" % self.server.server_port
        if p.startswith("/r/"):
            return self.send_bytes(302, b"", [("Location", host + "/" + p[3:])])
        if p.startswith("/r3/"):
            return self.send_bytes(302, b"", [("Location", host + "/r2/" + p[4:])])
        if p.startswith("/r2/"):
            return self.send_bytes(302, b"", [("Location", host + "/r/" + p[4:])])
        if p.startswith("/loop/"):
            return self.send_bytes(302, b"", [("Location", host + p)])
        mode = "ok"
        for m in ("norange", "badrange"):
            if p.startswith("/" + m + "/"):
                mode, p = m, p[len(m) + 1:]
        path = os.path.join(W, p.lstrip("/"))
        if not os.path.isfile(path):
            return self.send_bytes(404, b"")
        data = open(path, "rb").read()
        rng = self.headers.get("Range", "")
        if mode == "norange" or not rng.startswith("bytes="):
            return self.send_bytes(200, data)
        a, b = rng[6:].split("-")
        a, b = int(a), min(int(b), len(data) - 1)
        if mode == "badrange":
            a2 = max(0, a - 7)
            return self.send_bytes(206, data[a2:b + 1], [("Content-Range", "bytes %d-%d/%d" % (a2, b, len(data)))])
        return self.send_bytes(206, data[a:b + 1], [("Content-Range", "bytes %d-%d/%d" % (a, b, len(data)))])


class Server(http.server.ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        pass                                # a client that hangs up mid-body is expected


srv = Server(("127.0.0.1", 0), Handler)
threading.Thread(target=srv.serve_forever, daemon=True).start()
base = "http://127.0.0.1:%d" % srv.server_port


def run(*args):
    r = subprocess.run([prog] + list(args), capture_output=True, text=True, timeout=120)
    return r.stdout.strip()


try:
    for arch in ("a.zip", "z64.zip"):
        with zipfile.ZipFile(os.path.join(W, arch)) as z:
            want_list = ["%s\t%d\t%d" % (i.filename, i.file_size, i.CRC) for i in z.infolist()]
            want_read = {i.filename: "%d %s" % (i.file_size, hashlib.sha256(z.read(i.filename)).hexdigest())
                         for i in z.infolist()}
        got = run("list", base + "/" + arch).split("\n")
        ok("%s: the names, sizes and CRC-32s zipfile reads" % arch, got == want_list,
           "\n  got  %s\n  want %s" % (got[:3], want_list[:3]))
        for name, want in want_read.items():
            if arch == "a.zip" and name == "text.txt":
                # the control: a changed want must be seen as changed
                ok("the control: a wrong hash is noticed", run("read", base + "/" + arch, name) != want[:-1] + "0")
            b0 = sent["bytes"]
            got = run("read", base + "/" + arch, name)
            ok("%s: %s, its bytes" % (arch, name), got == want, "got %r" % got[:80])
            if name == "empty" or name == "text.txt":
                cost = sent["bytes"] - b0
                ok("%s: %s costs a small part of the archive" % (arch, name),
                   cost < os.path.getsize(os.path.join(W, arch)) // 10, "%d bytes" % cost)
    want = run("read", base + "/a.zip", "text.txt")
    ok("a redirect is followed", run("read", base + "/r/a.zip", "text.txt") == want)
    ok("three redirects are followed", run("read", base + "/r3/a.zip", "text.txt") == want)
    r = run("list", base + "/loop/a.zip")
    ok("a redirect loop is refused", r.startswith("Error:") and "redirect" in r, r)
    r = run("list", base + "/norange/a.zip")
    ok("a server without ranges is refused by name", r.startswith("Error:") and "byte ranges" in r, r)
    r = run("read", base + "/norange/small.zip", "a.txt")
    ok("and so is one that answers a small archive whole", r.startswith("Error:") and "byte ranges" in r, r)
    r = run("list", base + "/badrange/a.zip")
    ok("a server answering another range is refused by name", r.startswith("Error:") and "another range" in r, r)
    r = run("list", base + "/missing.zip")
    ok("a missing archive is refused", r.startswith("Error:") and "404" in r, r)
    ok("a missing member is said", run("read", base + "/a.zip", "nothing").startswith("Error: no member"))
finally:
    srv.shutdown()
    shutil.rmtree(W, ignore_errors=True)

print("zipremote: %d checks, %d failed" % (checks, fails))
sys.exit(1 if fails else 0)
