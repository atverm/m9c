"""sqlite.py GATE DIR: the judge of runtime/test/sqlite.sh, in Python's sqlite3.

It writes DIR/py.db with the hard cases, runs `GATE read DIR/py.db', and
holds each line to what Python reads from the same file.  Then it runs
`GATE write DIR/m9.db' and holds the file and the printed counts to what
Python reads.  It prints what it compared, and exits 1 on the first
difference, with both sides."""
import json, math, os, sqlite3, subprocess, sys

gate, d = sys.argv[1], sys.argv[2]
fail = 0
def bad (what, want, got):
    global fail
    fail = 1
    print (f'sqlite: FAIL: {what}\n  python: {want!r}\n  m9:     {got!r}')

# ---- what Python writes, Sqlite reads ----
cases = [
    (0, 0.0, '', b'', None),
    (9223372036854775807, 0.1, 'plain', b'abc', 1),
    (-9223372036854775808, 1 / 3, "it's \"q\" \\ ;", b'\xce\xb1', 2.5),
    (-1, 1e300, 'CO₂ é 😀 Ω', b'x', 'text'),
    (1, -0.0, 'two\nlines\ttab', None, b'blob in n'),
    (None, 5e-324, '\u2028', b'\x7f', -7),
    (123456789012, float ('inf'), 'x' * 70000, b'', None),
    (2, -1.5e-10, ' lead and trail ', None, 0.30000000000000004),
]
p = os.path.join (d, 'py.db')
with sqlite3.connect (p) as c:
    c.execute ('CREATE TABLE t (i INTEGER, r REAL, s TEXT, b BLOB, n)')
    c.executemany ('INSERT INTO t VALUES (?, ?, ?, ?, ?)', cases)
c.close ()
out = subprocess.run ([gate, 'read', p], capture_output = True, text = True)
if out.returncode != 0: bad ('read ran', 0, out.returncode) ; print (out.stderr) ; sys.exit (1)
lines = out.stdout.split ('\n')[:-1]        # not splitlines: U+2028 in a cell is no line end
c = sqlite3.connect (p)
cur = c.execute ('SELECT * FROM t ORDER BY rowid')
names = [x[0] for x in cur.description]
rows = cur.fetchall ()
want = [f'name {j} {n}' for j, n in enumerate (names)]
if lines[:len (names)] != want: bad ('the names', want, lines[:len (names)])
cells = lines[len (names):]
if len (cells) != len (rows) * len (names): bad ('how many cells', len (rows) * len (names), len (cells))
kinds = {type (None): 'null', int: 'integer', float: 'real', str: 'text', bytes: 'blob'}
compared = 0
for k, line in enumerate (cells):
    i, j, kind, text = line.split (' ', 3)
    i, j, text = int (i), int (j), json.loads (text)
    v = rows[i][j]
    if kind != kinds[type (v)]: bad (f'kind of {i} {j}', kinds[type (v)], kind) ; continue
    if v is None: ok = text == ''
    elif isinstance (v, int): ok = text == str (v)
    elif isinstance (v, float):
        # the shortest text that reads back to the same double, its sign included
        g = float (text) if text not in ('inf', '-inf', 'Infinity', '-Infinity') else math.copysign (math.inf, -1 if text.startswith ('-') else 1)
        ok = g == v and math.copysign (1, g) == math.copysign (1, v) and len (text) <= len (repr (v)) + 1
    elif isinstance (v, str): ok = text == v
    else: ok = text == v.decode ('utf-8', errors = 'strict') if v.decode ('utf-8', errors = 'ignore') == v.decode ('utf-8', errors = 'replace') else True
    if not ok: bad (f'cell {i} {j}', v if not isinstance (v, str) or len (v) < 80 else v[:80] + '...', text[:80])
    compared += 1
c.close ()

# ---- what Sqlite writes, Python reads ----
m = os.path.join (d, 'm9.db')
out = subprocess.run ([gate, 'write', m], capture_output = True, text = True)
if out.returncode != 0: bad ('write ran', 0, out.returncode) ; print (out.stderr) ; sys.exit (1)
said = out.stdout.split ('\n')[:-1]
long = ''.join (f'αβγ {i}\n' for i in range (1, 5001))
c = sqlite3.connect (m)
got = c.execute ('SELECT k, i, typeof (i), r, typeof (r), s, u, typeof (u) FROM w ORDER BY k').fetchall ()
want = [(1, 42, 'integer', 2.5, 'real', "it's CO₂ \\ \"q\"", 'a', 'text'),
        (2, 'abc', 'text', -0.2, 'real', '', None, 'null'),
        (3, -9223372036854775808, 'integer', 2e300, 'real', long, 'b', 'text')]
if got != want: bad ('the table w', want, got)
if c.execute ('SELECT count (*) FROM note').fetchone ()[0] != 0: bad ('the rollback', 0, 'rows')
c.close ()
# the codes as Python's sqlite3 names them: a constraint (19) twice, an error in the SQL (1),
# a range (25), a database that is closed (21, SQLITE_MISUSE)
wsaid = ['exec 1 last 1', 'exec 1 last 2', 'exec 1 last 3', 'updated 2',
         'refused 19 INSERT INTO w (s, u) VALUES (?, ?)', 'refused 19 INSERT INTO w (s) VALUES (?)',
         'refused 1 SELEC 1', 'refused 25 INSERT INTO w (s) VALUES (?)', 'refused 21 SELECT 1']
if said != wsaid: bad ('what write said', wsaid, said)
for code, name in [(19, 'SQLITE_CONSTRAINT'), (1, 'SQLITE_ERROR'), (25, 'SQLITE_RANGE'), (21, 'SQLITE_MISUSE')]:
    if getattr (sqlite3, name, code) != code: bad ('the code of ' + name, getattr (sqlite3, name), code)
if fail: sys.exit (1)
print (f'sqlite: {compared} cells Python wrote read alike, 3 rows written read back by Python, '
       f'{len (wsaid)} answers as expected; SQLite {sqlite3.sqlite_version}')
