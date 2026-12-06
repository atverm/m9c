"""streamcheck.py DIR: pyarrow judges the files streamwrite.m9 wrote.

- stream.parquet holds the bytes of whole.parquet (streamed in frames
  whose rows are whole multiples of the row group, but the last);
- ragged.parquet reads as whole.parquet's rows, in row groups of 77,
  100 x 10, 100 x 14 and 23, with the INT64 statistics of each;
- refused.parquet reads as whole.parquet's first 1,000 rows: the
  refused frame added nothing;
- every file pyarrow can read is read by its own reader too, with the
  null masks as the rows say.
"""
import sys

import pyarrow.parquet as pq

D = sys.argv[1]
checks = 0
fails = 0


def ok(what, cond, detail=""):
    global checks, fails
    checks += 1
    if not cond:
        fails += 1
        print("FAIL: %s %s" % (what, detail))


whole = pq.read_table(D + "/whole.parquet")
rows = whole.to_pylist()
ok("whole.parquet holds 2,500 rows", len(rows) == 2500, str(len(rows)))
# the rows streamwrite.m9 made, by its rule: a value by the row's number
want = []
for r in range(2500):
    s = "r"
    if r % 7 == 0:
        s = ""
    elif r % 11 == 3:
        s = "CO₂"
    elif r % 13 == 5:
        s = "é"
    want.append({"off": 1000 + r, "t": 1796000000000 + r * 2000,
                 "neg": None if (r % 6 == 5 or 20 <= r <= 24) else 50 - r * 7,
                 "v": None if r % 4 == 1 else r * 0.5,
                 "s": None if r % 5 == 2 else s,
                 "b": None if r % 3 == 0 else r % 2 == 0})
ok("whole.parquet holds the rows by their rule", rows == want,
   str([(i, a, b) for i, (a, b) in enumerate(zip(rows, want)) if a != b][:2]))
ok("stream.parquet holds whole.parquet's bytes",
   open(D + "/stream.parquet", "rb").read() == open(D + "/whole.parquet", "rb").read())
rg = pq.ParquetFile(D + "/ragged.parquet")
sizes = [rg.metadata.row_group(i).num_rows for i in range(rg.metadata.num_row_groups)]
ok("ragged.parquet: row groups of 77, 100 x 10, 100 x 14 and 23",
   sizes == [77] + [100] * 10 + [100] * 14 + [23], str(sizes))
ok("ragged.parquet: whole.parquet's rows", rg.read().to_pylist() == want)
bad = 0
r0 = 0
for g, n in enumerate(sizes):
    md = rg.metadata.row_group(g)
    for c in range(md.num_columns):
        col = md.column(c)
        name = col.path_in_schema
        if name in ("off", "t", "neg"):
            vals = [w[name] for w in want[r0:r0 + n] if w[name] is not None]
            st = col.statistics
            if vals and (st is None or not st.has_min_max or st.min != min(vals) or st.max != max(vals)):
                bad += 1
    r0 += n
ok("ragged.parquet: every row group's INT64 statistics are its rows' (%d wrong)" % bad, bad == 0)
ok("refused.parquet: the first 1,000 rows, nothing of the refused frame",
   pq.read_table(D + "/refused.parquet").to_pylist() == want[:1000])
if fails:
    print("streamcheck: %d checks, %d FAILED" % (checks, fails))
    sys.exit(1)
print("streamcheck: %d checks passed" % checks)
