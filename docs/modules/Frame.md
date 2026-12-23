# Frame

Frame provides dataframes for scientific computing: typed columns
that carry their own metadata and missing value, a timeseries
frame that carries its resolution and time convention, and the two
operations every pipeline otherwise reinvents: resample-average
and make-contiguous.  docs/dataframe-plan.md is the design; the
oracle is polars, in runtime/test/frame_driver.c.

THE MISSING VALUE LIVES INSIDE THE TYPED ARM, so it can never
have the wrong width for its column.  The ICOS roundtrip demo got
the missing-value rule wrong twice precisely because it lived
outside the data.  For float columns a NaN is ALWAYS missing, on
top of whatever `miss` says; for Strs the empty string is.

THERE IS NO TYPE INFERENCE anywhere here, by the same rule as
Csv.m9: the caller states what a column is, and a frame built
from a CSV inherits the kinds the caller declared there.

Time is I64 SECONDS SINCE THE UNIX EPOCH, UTC, and nothing else:
the roundtrip demo found a "CF time axis" that was silently local
time, an hour of error nobody could see.  A zone is the caller's
problem exactly once, at construction.

### EXCEPTION Unknown

Unknown says there is no column of that name.

### EXCEPTION WrongType

WrongType says the accessor's type is not the column's, or a
reducer was asked of a column that cannot answer it (a mean of
flags).

### EXCEPTION Duplicate

_(documented with the group below)_

### EXCEPTION Disorder

Disorder says the time axis is not strictly increasing at this
row, or a stamp is off the resolution grid.

### TYPE Data

Bools carries NO missing value: a boolean has no spare state,
and a null that silently became FALSE would be the exact lie
this module exists to refuse.  A gap row or a foreign null in a
boolean column REFUSES with the column named.

### TYPE Col

_(undocumented)_

- `name : STR` -- short; the key.  Required, unique.
- `long : STR` -- optional long name; '' = absent
- `cf : STR` -- optional CF standard_name
- `unit : STR` -- optional; becomes CF units on export
- `data : Data`

### TYPE Fr

a plain frame

### TYPE Ts

a timeseries frame: Fr + time axis

### TYPE Conv

How is the per-column reducer for Average.  Mean answers F64
(polars' own rule) and is refused on non-float columns; Sum keeps
the column's type and integer sums are overflow-checked; Lo/Hi are
min/max; First/Last are positional within the window, exactly
polars' first()/last().

### TYPE How

_(undocumented)_

### New (VAR pool: POOL ; rows: I64) : PTR Fr IN pool RAISES Faults.SizeError

New refuses rows < 0; 0 is a legal empty frame.

### AddF64 (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF F64 ; miss: F64) RAISES Faults.SizeError, Duplicate

_(undocumented)_

### AddF32 (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF F32 ; miss: F32) RAISES Faults.SizeError, Duplicate

_(undocumented)_

### AddI64 (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF I64 ; miss: I64) RAISES Faults.SizeError, Duplicate

_(undocumented)_

### AddI32 (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF I32 ; miss: I32) RAISES Faults.SizeError, Duplicate

_(undocumented)_

### AddI16 (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF I16 ; miss: I16) RAISES Faults.SizeError, Duplicate

_(undocumented)_

### AddBytes (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF BYTE ; miss: BYTE) RAISES Faults.SizeError, Duplicate

_(undocumented)_

### AddBools (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF BOOL) RAISES Faults.SizeError, Duplicate

_(undocumented)_

### AddStrs (VAR pool: POOL ; VAR f: PTR Fr ; RO name: STR ; RO KEPT v: SLICE OF STR) RAISES Faults.SizeError, Duplicate

the slice is TAKEN, not copied: the frame views the caller's
storage, the AddRoute/Json.Parse retention contract.  Length
must equal the frame's rows.

### SetMeta (VAR pool: POOL ; VAR f: PTR Fr ; RO name, long, cf, unit: STR) RAISES Unknown

'' leaves a field as it was, so one call can set just the unit.
The strings are COPIED into the pool: metadata outlives every
caller's buffer, and the first driver proved it by writing
'units = NOTE' into a file.

### Rows (f: PTR Fr) : I64

_(documented with the group below)_

### Cols (f: PTR Fr) : I64

_(documented with the group below)_

### NameAt (f: PTR Fr ; c: I64) : STR RAISES IndexError

_(documented with the group below)_

### Find (f: PTR Fr ; RO name: STR) : I64

Find answers the column index, or -1: the question, not the
diagnosis.

### GetCol (f: PTR Fr ; RO name: STR) : Col RAISES Unknown

GetCol answers the whole column record.  CASE over .data handles
every type, and the checker holds the CASE total.

### ColF64 (f: PTR Fr ; RO name: STR) : SLICE OF F64 RAISES Unknown, WrongType

_(documented with the group below)_

### ColF32 (f: PTR Fr ; RO name: STR) : SLICE OF F32 RAISES Unknown, WrongType

_(documented with the group below)_

### ColI64 (f: PTR Fr ; RO name: STR) : SLICE OF I64 RAISES Unknown, WrongType

_(documented with the group below)_

### ColStrs (f: PTR Fr ; RO name: STR) : SLICE OF STR RAISES Unknown, WrongType

_(documented with the group below)_

### ColBools (f: PTR Fr ; RO name: STR) : SLICE OF BOOL RAISES Unknown, WrongType

These are the everyday accessors; the other types go through
GetCol.

### FromCsv (VAR pool: POOL ; KEPT t: PTR Csv.Table) : PTR Fr IN pool RAISES Faults.SizeError, Duplicate, IndexError, ValueRange

FromCsv takes every non-Skip column of a PARSED Csv.Table, with
the kinds the caller declared there: Real -> F32s (miss NaN),
Int -> I64s (miss MIN I64, stated below), Stamp -> I64s epoch
seconds, Text -> Strs (materialised).  The integer missing value is
-9223372036854775808: an integer column has no NaN, a sentinel must
exist, and the far end of the line is the one value real data never
means.

### WriteCsv (f: PTR Fr ; RO path: STR) RAISES Io.IOError, ValueRange, Overflow, IndexError

WriteCsv writes a header of short names.  A missing value writes
an EMPTY field.  Floats write 17 significant digits, round-trip
exact: the driver proves parse (print (x)) = x bit for bit.  A
text field containing the delimiter, a quote or a newline is
quoted with "" doubling.

### ColI32 (f: PTR Fr ; RO name: STR) : SLICE OF I32 RAISES Unknown, WrongType

_(documented with the group below)_

### ColI16 (f: PTR Fr ; RO name: STR) : SLICE OF I16 RAISES Unknown, WrongType

_(documented with the group below)_

### ColBytes (f: PTR Fr ; RO name: STR) : SLICE OF BYTE RAISES Unknown, WrongType

_(documented with the group below)_

### MissF64 (f: PTR Fr ; RO name: STR) : F64 RAISES Unknown, WrongType

_(documented with the group below)_

### MissF32 (f: PTR Fr ; RO name: STR) : F32 RAISES Unknown, WrongType

_(documented with the group below)_

### MissI64 (f: PTR Fr ; RO name: STR) : I64 RAISES Unknown, WrongType

_(documented with the group below)_

### MissI32 (f: PTR Fr ; RO name: STR) : I32 RAISES Unknown, WrongType

_(documented with the group below)_

### MissI16 (f: PTR Fr ; RO name: STR) : I16 RAISES Unknown, WrongType

_(documented with the group below)_

### MissByte (f: PTR Fr ; RO name: STR) : BYTE RAISES Unknown, WrongType

_(documented with the group below)_

### ConvName (conv: Conv) : STR

ConvName answers 'start' | 'end' | 'mid'.

### WriteNc (VAR pool: POOL ; f: PTR Fr ; RO path: STR ; RO dim: STR) RAISES NetCDF.Error, Faults.SizeError, ValueRange, Overflow, IndexError

WriteNc writes a netCDF-4 file with one dimension named `dim`,
one variable per column in its OWN storage type, the column's
missing value as a TYPED _FillValue, and units / long_name /
standard_name attributes exactly when the column carries them.
Nothing is invented at export time.  Strs columns become an n x
width char matrix over a per-column length dimension, the PutChars
convention.

### WriteTsNc (VAR pool: POOL ; ts: PTR Ts ; RO path: STR) RAISES NetCDF.Error, Faults.SizeError, ValueRange, Overflow, IndexError

WriteTsNc is WriteNc over the dimension 'time', plus the time
coordinate: I64 seconds, units 'seconds since 1970-01-01
00:00:00 +00:00' (the zone STATED: the roundtrip demo found a CF
axis that was silently local time), standard_name time, and
time_bnds giving each stamp's [period start, period end] under the
frame's own convention.  The resolution, convention and description
ride as global attributes so TsFromNc can answer the same frame
back.  cell_methods is deliberately NOT written: the frame does not
know whether a column is a mean over its period or a point sample,
and writing 'mean' unasked would be a lie in metadata.

### FromNc (VAR pool: POOL ; RO path: STR ; RO dim: STR) : PTR Fr RAISES NetCDF.Error, Faults.BadArg, Faults.SizeError, Duplicate, ValueRange, Overflow, IndexError

FromNc reads every variable whose FIRST dimension is `dim`: 1-D
numerics into their matching arms, 2-D char matrices into Strs.
A variable on the dimension with a type this frame cannot hold
is REFUSED with its name.  A column that silently vanished is
the failure this module exists to prevent.  _FillValue becomes the
column's missing value; units / long_name / standard_name are
read when present.

### TsFromNc (VAR pool: POOL ; RO path: STR) : PTR Ts RAISES NetCDF.Error, Faults.BadArg, Faults.SizeError, Duplicate, Disorder, ValueRange, Overflow, IndexError

TsFromNc is FromNc over 'time', with the time variable itself
parsed from its CF units: seconds, minutes, hours or days since
a date, any other unit refused with the string.  A nonzero zone
offset in the units is refused too; no zone means UTC, which is
CF's rule and the best that can be done with a file that does not
say.  The convention and resolution come from the global attributes
WriteTsNc writes; a foreign file without them gets convention start
and the axis's own smallest gap, both stated choices rather than
inference.

### NewTs (VAR pool: POOL ; f: PTR Fr ; RO time: SLICE OF I64 ; res: I64 ; conv: Conv ; RO descr: STR) : PTR Ts IN pool RAISES Faults.SizeError, Disorder, Faults.BadArg

time is epoch seconds UTC, one per row, STRICTLY increasing and
on the res grid (relative to its own first stamp); res > 0.
Gaps are legal -- MakeContiguous is how they close.

### TsFrame (ts: PTR Ts) : PTR Fr

_(documented with the group below)_

### TsTime (ts: PTR Ts) : SLICE OF I64

_(documented with the group below)_

### TsRes (ts: PTR Ts) : I64

_(documented with the group below)_

### TsConv (ts: PTR Ts) : Conv

_(documented with the group below)_

### TsDescr (ts: PTR Ts) : STR

_(documented with the group below)_

### Average (VAR pool: POOL ; KEPT ts: PTR Ts ; toRes: I64 ; how: SLICE OF How ; minCount: I64) : PTR Ts IN pool RAISES Faults.SizeError, WrongType, Faults.BadArg, ValueRange, Overflow, IndexError

Average resamples to a coarser resolution.  toRes must be a
positive multiple of the frame's resolution (refused otherwise,
named); how has one entry per column.  Windows are aligned to the
epoch (floor (t / toRes) * toRes over PERIOD-START times, whatever
the convention labels), and only windows containing rows are
emitted: polars' own group_by_dynamic behaviour.  Run
MakeContiguous after if a full grid is wanted.  Missing values are
excluded from Mean/Sum/Lo/Hi; a window with fewer than minCount
live values answers the column's missing value.  Output labels
follow the frame's own convention at toRes.

### MakeContiguous (VAR pool: POOL ; KEPT ts: PTR Ts) : PTR Ts IN pool RAISES Faults.SizeError, Duplicate, Disorder, Faults.BadArg, WrongType, ValueRange, Overflow, IndexError

every absent period between the first and last stamp becomes a
row of missing values (Strs: '').  The time axis comes out
exactly first..last by res.  A frame with a Bools column
REFUSES (WrongType, the column named): no missing value exists
for a boolean.

### Take (VAR pool: POOL ; KEPT f: PTR Fr ; RO rows: SLICE OF I64) : PTR Fr IN pool RAISES IndexError, Faults.SizeError, Duplicate

Take answers f's columns, in f's order, with their metadata, and
the rows named, in the order named; a row may be named more than
once, or not at all.  A number outside 0 .. Rows (f) - 1 is
IndexError.

### Filter (VAR pool: POOL ; KEPT f: PTR Fr ; RO mask: SLICE OF BOOL) : PTR Fr IN pool RAISES IndexError, Faults.SizeError, Duplicate

Filter answers the rows where mask is TRUE, in their order:
polars' filter.
LEN (mask) must be Rows (f), or it is Faults.SizeError.

### OrderBy (f: PTR Fr ; RO name: STR ; descending: BOOL) : SLICE OF I64 RAISES Unknown, IndexError

_(documented with the group below)_

### SortBy (VAR pool: POOL ; KEPT f: PTR Fr ; RO name: STR ; descending: BOOL) : PTR Fr IN pool RAISES Unknown, IndexError, Faults.SizeError, Duplicate

OrderBy and SortBy put the rows in the order of one column.
OrderBy answers the row numbers and SortBy the frame, which is
Take of them.  Both are STABLE: rows equal in the column keep
the order they had.
The rules are polars' sort with its defaults, a missing value
being its null:

  a missing value comes FIRST, ascending and descending, the
    missing among themselves in the order they had;
  strings by code point, the shorter first, and the empty
    string is a value; FALSE before TRUE.

### GroupBy (VAR pool: POOL ; KEPT f: PTR Fr ; RO key: STR ; RO how: SLICE OF How ; minCount: I64) : PTR Fr IN pool RAISES Unknown, WrongType, Faults.SizeError, ValueRange, Overflow, IndexError

GroupBy answers one row for every distinct value of the column
`key`, the rows in ASCENDING ORDER OF THE KEY, and the rows whose
key is missing as one group, first (OrderBy's order; polars'
group_by, sorted by the key).  Every other column is reduced over
the rows of its group by its entry of how, which has one entry per
column of f, the key's being ignored: Average's reducers and
Average's rules.  Missing values are left out of Mean/Sum/Lo/Hi.  A
group with fewer than minCount values left answers the column's
missing value.  First and Last are the first and the last ROW of
the group in f's order.  As from Average, an F32 column comes back
F64.

### GroupSizes (f: PTR Fr ; RO key: STR) : SLICE OF I64 RAISES Unknown, IndexError

GroupSizes answers how many rows each group of GroupBy (f, key)
has, in the same order.

### Join (VAR pool: POOL ; KEPT a, b: PTR Fr ; RO key: STR) : PTR Fr IN pool RAISES Unknown, WrongType, Duplicate, Faults.SizeError, IndexError

_(documented with the group below)_

### JoinLeft (VAR pool: POOL ; KEPT a, b: PTR Fr ; RO key: STR) : PTR Fr IN pool RAISES Unknown, WrongType, Duplicate, Faults.SizeError, IndexError

Join and JoinLeft answer the rows of a and b that hold the same
value in the column `key`, which both have: a's columns, then b's
but its key.  They answer one row for every PAIR that matches, so a
key held twice on each side gives four; a's rows in a's order and,
for each, its matches in b's order.  Join is the inner join: a row
of a that matches nothing is left out.  JoinLeft keeps it, with the
missing value in every column of b ('' in a Strs column) and
WrongType for a Bools column of b, which has none.

A MISSING KEY MATCHES NOTHING, another missing key included
(polars' rule, and SQL's).  The two key columns must be of one
family: integers of any width with integers, strings with
strings, booleans with booleans.  A REAL key is refused, and a
mismatch is, as WrongType naming the key: equality of two
computed reals is not something to build a table on.  A column
name that a and b share, other than the key, is Duplicate: no
suffix is invented, rename before joining.

### Describe (VAR pool: POOL ; f: PTR Fr) : PTR Fr IN pool RAISES Duplicate, Faults.SizeError, IndexError

Describe answers nine rows about every NUMERIC column of f: a
Strs column `statistic` naming the rows (count, missing, mean,
std, min, 25%, 50%, 75%, max) and one F64 column for each
numeric column of f, under its name.  count is of the values that
are not missing; std is the sample one (ddof 1); the percentiles
are Stats.Percentile's, numpy's linear rule (polars' describe with
interpolation = 'linear').  A statistic that has too few values to
exist is NaN.  Strs and Bools columns are left out, and an I64
beyond 2^53 is rounded on its way to F64.

### TYPE Agg

An Agg answers one number for the values of a group.  v holds
the values THAT ARE THERE, in row order: a missing value is not
among them, so v may be empty.  The procedure says what a group
of nothing answers.  NaN, which is Frame's missing value, is the
honest one.

### TYPE RowFn

A RowFn answers one number for a row.  row[j] is the row's value
in the j-th column asked for, and NaN where that is missing.  So
plain arithmetic answers NaN for a row with a gap, which is
right.

### TYPE RowTest

A RowTest answers yes or no for a row; a comparison with a NaN
is FALSE.

### Aggregate (VAR pool: POOL ; KEPT f: PTR Fr ; RO key, name: STR ; agg: Agg ; RO p: SLICE OF F64) : PTR Fr IN pool RAISES Unknown, WrongType, Duplicate, Faults.SizeError, ValueRange, IndexError

Aggregate answers GroupBy's groups, in GroupBy's order, and two
columns: the key, and the column `name' reduced by agg, as F64
with NaN for its missing value.  It is polars' group_by
(key).agg (an expression over name), sorted by the key.

### Compute (VAR pool: POOL ; VAR f: PTR Fr ; RO cols: SLICE OF STR ; RO name: STR ; fn: RowFn ; RO p: SLICE OF F64) RAISES Unknown, WrongType, Duplicate, Faults.SizeError, ValueRange, IndexError

Compute ADDS a new F64 column `name' to f, each value fn of that
row's values in the columns cols; its missing value is NaN.  It
is polars' with_columns.

### FilterBy (VAR pool: POOL ; KEPT f: PTR Fr ; RO cols: SLICE OF STR ; test: RowTest ; RO p: SLICE OF F64) : PTR Fr IN pool RAISES Unknown, WrongType, Duplicate, Faults.SizeError, ValueRange, IndexError

FilterBy answers the rows for which test is TRUE of their values
in the columns cols, in their order: Filter, with the mask
computed here.  It is polars' filter over an expression, where a
null is not a yes.

### TYPE Cond

A Cond is made by the constructors below.  Nothing outside this
module reads its fields.

- `kind : I64` -- which test
- `col : STR`
- `lo, hi : F64` -- real bounds
- `ilo, ihi : I64` -- integer bounds
- `hasLo, hasHi : BOOL` -- a bound is there
- `loIn, hiIn : BOOL` -- a bound is included
- `set : SLICE OF STR` -- IsIn's and StrEquals' strings

### Between (RO col: STR ; lo, hi: F64) : Cond

Between holds for lo <= v <= hi: both ends included, as in
polars' is_between.

### Above (RO col: STR ; x: F64) : Cond

Above holds for v > x.

### AtLeast (RO col: STR ; x: F64) : Cond

AtLeast holds for v >= x.

### Below (RO col: STR ; x: F64) : Cond

Below holds for v < x.

### AtMost (RO col: STR ; x: F64) : Cond

AtMost holds for v <= x.

### Equals (RO col: STR ; x: F64) : Cond

Equals holds for v = x.

### BetweenI (RO col: STR ; lo, hi: I64) : Cond

_(documented with the group below)_

### AboveI (RO col: STR ; x: I64) : Cond

_(documented with the group below)_

### AtLeastI (RO col: STR ; x: I64) : Cond

_(documented with the group below)_

### BelowI (RO col: STR ; x: I64) : Cond

_(documented with the group below)_

### AtMostI (RO col: STR ; x: I64) : Cond

_(documented with the group below)_

### EqualsI (RO col: STR ; x: I64) : Cond

The I forms are the real ones with I64 bounds.

### IsIn (RO col: STR ; RO set: SLICE OF STR) : Cond

IsIn holds when a Strs value is one of set, compared as text:
polars' is_in.  The condition views set, so it lives no longer
than set does.

### StrEquals (RO col: STR ; RO s: STR) : Cond

StrEquals holds when a Strs value is s.

### Missing (RO col: STR) : Cond

Missing holds when the row has no value in the column: polars'
is_null.

### NotMissing (RO col: STR) : Cond

NotMissing holds when it has one: polars' is_not_null.

### Mask (f: PTR Fr ; RO c: Cond) : SLICE OF BOOL RAISES Unknown, WrongType, IndexError

Mask answers, for every row, whether c holds there.

### And (RO a, b: SLICE OF BOOL) : SLICE OF BOOL RAISES Faults.SizeError

_(documented with the group below)_

### Or (RO a, b: SLICE OF BOOL) : SLICE OF BOOL RAISES Faults.SizeError

And and Or combine two masks of one length, row by row; masks of
two lengths are Faults.SizeError.

### Not (RO a: SLICE OF BOOL) : SLICE OF BOOL

Not answers the mask turned over, row by row.  A row whose value
was missing did not pass the condition, so Not keeps it, where
polars' ~ drops a null.  For polars' answer, And the result with
Mask (f, NotMissing (col)).

### Where (VAR pool: POOL ; KEPT f: PTR Fr ; RO conds: SLICE OF Cond) : PTR Fr IN pool RAISES Unknown, WrongType, Duplicate, Faults.SizeError, IndexError

Where answers the rows of f for which every condition holds, in
their order: polars' filter over the conditions joined with &.  No
condition keeps every row.

### TsWindow (VAR pool: POOL ; KEPT ts: PTR Ts ; from, to: I64) : PTR Ts IN pool RAISES IndexError, Faults.SizeError, Duplicate

TsWindow answers the rows of ts stamped from <= t < to, epoch
seconds, with their time axis, resolution, convention and
description.  The end is left out, so consecutive windows tile
the axis with no row twice.  A window with no stamp in it answers
a frame of no rows.  The axis is sorted, so the rows are found by
binary search.

### TsWindowIso (VAR pool: POOL ; KEPT ts: PTR Ts ; RO from, to: STR) : PTR Ts IN pool RAISES ValueRange, IndexError, Faults.SizeError, Duplicate

TsWindowIso is TsWindow with the ends as RFC 3339 text,
'2025-06-01T00:00:00Z', read by Time.ParseRfc3339.  Text it
refuses is ValueRange.  A fraction of a second is honoured: from
.5 keeps the stamps from the next whole second on.

### TsWhere (VAR pool: POOL ; KEPT ts: PTR Ts ; RO conds: SLICE OF Cond) : PTR Ts IN pool RAISES Unknown, WrongType, Duplicate, Faults.SizeError, IndexError

TsWhere is Where on a timeseries frame, answering one: the rows
kept bring their stamps along.
