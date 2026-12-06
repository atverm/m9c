#!/usr/bin/env python3
"""iolinks.py PROG: the judge of Io's links and directory removal
(Io.Symlink, ReadLink, IsLink, IsDir, RemoveDir, RemoveTree), against
Python's os on the same files.

PROG is IoLinks (runtime/test/iolinks/IoLinks.m9), which does one
call a run and prints what Io answered.  Python makes the fixtures and
judges what Io made or removed with os.readlink, os.path.islink, lstat
and os.walk.  Links go both ways: Io reads links Python made, and
Python reads links Io made.

Each check prints its line on failure; the last line counts them, and
the exit status is 1 on any failure.  A control is checked first: a
fixture Python changes by hand must be seen as changed, or the judge
is blind and says so."""
import os
import shutil
import subprocess
import sys
import tempfile

prog = sys.argv[1]
checks = fails = 0


def run(*args):
    r = subprocess.run([prog] + list(args), capture_output=True, text=True, timeout=30)
    return r.stdout.strip()


def ok(what, cond, detail=""):
    global checks, fails
    checks += 1
    if not cond:
        fails += 1
        print("iolinks: FAIL %s %s" % (what, detail))


def tree_of(root):
    """every path under root, with what it is, links not followed"""
    out = {}
    for d, dirs, files in os.walk(root, followlinks=False):
        for n in dirs + files:
            p = os.path.join(d, n)
            rel = os.path.relpath(p, root)
            if os.path.islink(p):
                out[rel] = "link:" + os.readlink(p)
            elif os.path.isdir(p):
                out[rel] = "dir"
            else:
                out[rel] = "file:" + open(p, "rb").read().hex()
    return out


W = os.path.realpath(tempfile.mkdtemp(prefix="m9iolinks."))
try:
    os.chdir(W)
    # ---- the control: the judge sees a change ----
    os.makedirs("ctl/a")
    open("ctl/a/f", "w").write("x")
    before = tree_of("ctl")
    open("ctl/a/f", "w").write("y")
    ok("the control: a changed file is seen", tree_of("ctl") != before)

    # ---- Symlink: Python reads what Io made ----
    os.makedirs("a")
    open("a/file", "w").write("hello")
    ok("Symlink relative", run("symlink", "a/file", "L1") == "ok" and os.readlink("L1") == "a/file")
    ok("and the link leads to the file", open("L1").read() == "hello")
    ok("Symlink to nothing (dangling)", run("symlink", W + "/nowhere/x", "L2") == "ok"
       and os.path.islink("L2") and os.readlink("L2") == W + "/nowhere/x" and not os.path.exists("L2"))
    ok("Symlink keeps a target beyond ASCII", run("symlink", "caf\u00e9/\u00fc\u00df", "L3") == "ok"
       and os.readlink("L3") == "caf\u00e9/\u00fc\u00df")
    r = run("symlink", "a/other", "a/file")
    ok("Symlink over an existing path is IOError", r.startswith("IOError") and not os.path.islink("a/file")
       and open("a/file").read() == "hello", r)

    # ---- ReadLink: Io reads what Python made ----
    long_target = "d/" + "x" * 300 + "/" + "y" * 300           # past the first buffer
    for name, target in [("P1", "a/file"), ("P2", W + "/a"), ("P3", "missing/thing"),
                         ("P4", long_target), ("P5", "\u00e9t\u00e9")]:
        os.symlink(target, name)
        ok("ReadLink of %s" % name, run("readlink", name) == target, repr(run("readlink", name)[:60]))
    ok("ReadLink of a file is IOError", run("readlink", "a/file").startswith("IOError"))
    ok("ReadLink of nothing is IOError", run("readlink", "nothing").startswith("IOError"))

    # ---- IsLink and IsDir: neither follows ----
    for p in ["a/file", "a", "P1", "P2", "P3", "nothing"]:
        want_link = os.path.islink(p)
        want_dir = os.path.isdir(p) and not os.path.islink(p)
        ok("IsLink %s" % p, run("islink", p) == ("TRUE" if want_link else "FALSE"))
        ok("IsDir %s" % p, run("isdir", p) == ("TRUE" if want_dir else "FALSE"))

    # ---- RemoveDir ----
    os.makedirs("empty")
    ok("RemoveDir of an empty directory", run("rmdir", "empty") == "ok" and not os.path.lexists("empty"))
    ok("RemoveDir of a full one is IOError", run("rmdir", "a").startswith("IOError") and os.path.isdir("a")
       and open("a/file").read() == "hello")
    ok("RemoveDir of a file is IOError", run("rmdir", "a/file").startswith("IOError") and os.path.isfile("a/file"))
    ok("RemoveDir of nothing is IOError", run("rmdir", "nothing").startswith("IOError"))

    # ---- RemoveTree never follows a link ----
    os.makedirs("keep/sub")
    open("keep/precious", "w").write("keep me")
    open("keep/sub/deep", "w").write("me too")
    keep_before = tree_of("keep")
    os.makedirs("t/b/c/d")
    os.makedirs("t/empty")
    for p in ["t/x", "t/b/y", "t/b/c/z", "t/b/c/d/w"]:
        open(p, "w").write(p)
    os.symlink(W + "/keep", "t/b/to-keep")                   # a link to a directory outside
    os.symlink("../../keep/precious", "t/b/c/to-file")       # a link to a file outside
    os.symlink("gone", "t/dangling")
    os.symlink(W + "/t/b", "t/loop")                         # a link back into the tree
    r = run("rmtree", "t")
    ok("RemoveTree removes the tree", r == "ok" and not os.path.lexists("t"), r)
    ok("and follows none of its links: what they point to is whole", tree_of("keep") == keep_before)
    os.symlink(W + "/keep", "lk")
    r = run("rmtree", "lk")
    ok("RemoveTree of a link removes the link alone", r == "ok" and not os.path.lexists("lk")
       and tree_of("keep") == keep_before, r)
    open("f1", "w").write("x")
    ok("RemoveTree of a file removes it", run("rmtree", "f1") == "ok" and not os.path.lexists("f1"))
    ok("RemoveTree of nothing is IOError", run("rmtree", "nothing").startswith("IOError"))
    # '/' itself is never handed to RemoveTree here: a regression in the
    # refusal would remove the machine.  The rule is one loop over the
    # separators, and it is held on '\\', 'C:/' and 'c:', which are no
    # roots on this system, and on ''.  Broken, those find nothing to
    # remove and fail here, harmlessly.
    for root in ["", "\\", "\\\\", "C:/", "c:", "C:\\"]:
        r = run("rmtree", root)
        ok("RemoveTree refuses %r by name" % root, r.startswith("IOError: RemoveTree refuses a root"), r)

    # ---- the atomic switch a release makes ----
    os.makedirs("rel1")
    os.makedirs("rel2")
    os.symlink("rel1", "current")
    ok("a new link renamed over the current one",
       run("symlink", "rel2", "current.new") == "ok" and run("rename", "current.new", "current") == "ok"
       and os.readlink("current") == "rel2" and not os.path.lexists("current.new"))
finally:
    os.chdir("/")
    shutil.rmtree(W, ignore_errors=True)

print("iolinks: %d checks, %d failed" % (checks, fails))
sys.exit(1 if fails else 0)
