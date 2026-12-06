"""groupcheck.py holds Parquet.Footer and Parquet.ReadGroups to pyarrow.

    groupcheck.py write DIR      writes DIR/foreign-v1.parquet and
                                 DIR/foreign-v2.parquet with pyarrow's
                                 own writer
    groupcheck.py check FILE JSON
                                 compares groupread's JSON of FILE with
                                 what pyarrow reads of FILE

The foreign files are pyarrow's defaults where they matter: dictionary
pages for strings, statistics for every column, row groups of 7 rows
(20 rows in 3 groups), NULLs in an INT64, a DOUBLE, a string and a
BOOLEAN column, an empty string beside a NULL, a TIMESTAMP column, ten
key-value pairs beside pyarrow's own ARROW:schema.  -v1 has data pages
version 1 and zstd, -v2 version 2 pages and snappy.

Every number in the check comes from pyarrow, never from M9: the row
groups and their sizes, the columns and whether they are OPTIONAL, the
key-value pairs, each INT64 chunk's min, max and null_count (raw), and
each row group's values (read_row_group).  A column pyarrow keeps no
INT64 min and max for must have none in Footer.
"""
import json
import math
import sys

import pyarrow as pa
import pyarrow.parquet as pq

checks = 0
fails = 0


def ok(what, cond):
    global checks, fails
    checks += 1
    if not cond:
        fails += 1
        print("FAIL: " + what)


def write(d):
    n = 20
    t = pa.table({
        "i": pa.array(list(range(n)), pa.int64()),
        "ni": pa.array([None if r % 4 == 3 else r * r - 50 for r in range(n)], pa.int64()),
        "d": pa.array([None if r % 5 == 0 else r / 3 for r in range(n)], pa.float64()),
        "s": pa.array([None if r % 6 == 1 else ("" if r % 7 == 0 else "s%d" % (r % 3)) for r in range(n)],
                      pa.string()),
        "b": pa.array([None if r % 3 == 2 else r % 2 == 0 for r in range(n)], pa.bool_()),
        "ts": pa.array([1796000000000 + r * 1000 for r in range(n)], pa.timestamp("ms", tz="UTC")),
        "allnull": pa.array([None if r < 7 else r for r in range(n)], pa.int64()),
    })
    kv = {("k%d" % i).encode(): ("v%d é" % i).encode() for i in range(10)}
    t = t.replace_schema_metadata({**(t.schema.metadata or {}), **kv})
    pq.write_table(t, d + "/foreign-v1.parquet", row_group_size=7, compression="zstd",
                   data_page_version="1.0")
    pq.write_table(t, d + "/foreign-v2.parquet", row_group_size=7, compression="snappy",
                   data_page_version="2.0")


def same(a, b):
    if isinstance(a, float) and isinstance(b, float):
        return (math.isnan(a) and math.isnan(b)) or a == b
    if isinstance(b, float) and isinstance(a, int) and not isinstance(a, bool):
        return float(a) == b
    return a == b and type(a) is type(b)


def check(path, js):
    got = json.load(open(js))
    pf = pq.ParquetFile(path)
    md = pf.metadata
    name = path.rsplit("/", 1)[-1]
    ok(f"{name}: rows {md.num_rows} ({got['rows']})", got["rows"] == md.num_rows)
    ok(f"{name}: row groups {md.num_row_groups} ({got['groups']})", got["groups"] == md.num_row_groups)
    sizes = [md.row_group(g).num_rows for g in range(md.num_row_groups)]
    ok(f"{name}: row group sizes {sizes} ({got['groupRows']})", got["groupRows"] == sizes)
    names = [md.schema.column(i).name for i in range(md.num_columns)]
    ok(f"{name}: columns {names} ({got['names']})", got["names"] == names)
    opt = [md.schema.column(i).max_definition_level == 1 for i in range(md.num_columns)]
    ok(f"{name}: OPTIONAL {opt} ({got['optional']})", got["optional"] == opt)
    kv = {k.decode(): v.decode() for k, v in (md.metadata or {}).items()}
    gkv = {k: v for k, v in got["kv"]}
    ok(f"{name}: {len(kv)} key-value pairs, every one ({len(gkv)})", gkv == kv and len(got["kv"]) == len(kv))
    nc = md.num_columns
    for g in range(md.num_row_groups):
        for c in range(nc):
            col = md.row_group(g).column(c)
            st = col.statistics
            has, smin, smax, snull = got["stats"][g * nc + c]
            int64 = col.physical_type == "INT64"
            want_has = bool(int64 and st is not None and st.has_min_max)
            ok(f"{name}: group {g} {names[c]} statistics kept: {want_has} ({has})", has == want_has)
            if want_has:
                lo = int.from_bytes(st.min_raw if isinstance(st.min_raw, bytes) else
                                    int(st.min_raw).to_bytes(8, "little", signed=True), "little", signed=True)
                hi = int.from_bytes(st.max_raw if isinstance(st.max_raw, bytes) else
                                    int(st.max_raw).to_bytes(8, "little", signed=True), "little", signed=True)
                ok(f"{name}: group {g} {names[c]} min {lo} max {hi} ({smin}, {smax})", (smin, smax) == (lo, hi))
            want_null = st.null_count if st is not None and st.has_null_count else -1
            ok(f"{name}: group {g} {names[c]} null_count {want_null} ({snull})", snull == want_null)
        rg = pf.read_row_group(g)
        mine = got["data"][g]
        for c, cn in enumerate(names):
            want = rg.column(cn).cast(pa.int64()).to_pylist() if pa.types.is_timestamp(rg.schema.field(cn).type) \
                else rg.column(cn).to_pylist()
            vals = mine.get(cn)
            mask = mine.get(cn + "?")
            if opt[c]:
                ok(f"{name}: group {g} {cn} has its mask column", mask is not None and len(mask) == len(want))
                if mask is not None and vals is not None:
                    vals = [None if m else v for v, m in zip(vals, mask)]
            else:
                ok(f"{name}: group {g} {cn} has no mask column", mask is None)
            ok(f"{name}: group {g} {cn} = {want} (M9 reads {vals})",
               vals is not None and len(vals) == len(want) and all(
                   (w is None and v is None) or (w is not None and v is not None and same(v, w))
                   for v, w in zip(vals, want)))
    if "pick" in got:
        last = names[-1]
        want_keys = {last, last + "?"} if opt[-1] else {last}
        ok(f"{name}: group 1 of {last} alone: only it is read ({sorted(got['pick'])})",
           set(got["pick"]) == want_keys)
        w1 = pf.read_row_group(1, columns=[last]).column(last).to_pylist()
        v1 = got["pick"][last]
        if opt[-1]:
            v1 = [None if m else v for v, m in zip(v1, got["pick"][last + "?"])]
        ok(f"{name}: group 1 of {last} alone = {w1} ({v1})", v1 == w1)


if __name__ == "__main__":
    if sys.argv[1] == "write":
        write(sys.argv[2])
        sys.exit(0)
    for i in range(2, len(sys.argv), 2):
        check(sys.argv[i], sys.argv[i + 1])
    if fails:
        print(f"FAILED {fails} of {checks} -- groupread (pyarrow {pa.__version__} judges Footer, ReadGroups)")
        sys.exit(1)
    print(f"PASS ({checks} checks) -- groupread (pyarrow {pa.__version__} judges Footer, ReadGroups)")
