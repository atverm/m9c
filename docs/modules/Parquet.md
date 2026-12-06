# Parquet

Parquet reads and writes a subset for Frame.m9: flat schemas.
pyarrow is the oracle both ways: files pyarrow wrote are read
value-exact against what pyarrow reads from them
(corpus/ParquetTest.m9), files this module writes are read back by
pyarrow (runtime/test/columnar.sh).

THE READER reads what pyarrow and polars write with their DEFAULTS:
several row groups, several data pages a chunk (version 1 or 2), a
dictionary page with RLE_DICTIONARY indices (and PLAIN_DICTIONARY,
its old name), PLAIN values, RLE booleans, and pages compressed
with SNAPPY, GZIP or ZSTD or not at all.  Everything outside that is
refused BY NAME: a codec (brotli, lz4), an encoding (the DELTA
family, BYTE_STREAM_SPLIT), a nesting, a repeated column.  A
half-read Parquet file is a numbers-shaped lie.  An OPTIONAL
column's null is the arm's own missing value, the mapping CSV import
applies to an empty field; a null BOOLEAN is refused, BOOL keeping
no missing value.  Strings are UTF-8 both ways.  Footer reads a
file's row groups and INT64 statistics without decoding a page, and
ReadGroups reads chosen row groups and columns, with NULLs as BOOL
mask columns when asked (any kind, a null BOOLEAN too).

THE WRITER emits one row group (or row groups of Options.rowGroup
rows), one PLAIN data page a column chunk, no dictionary,
compressed as Options.codec asks (none by default), with min/max
statistics for the INT64 columns Options.statCols names.
Its columns are REQUIRED by default: Frame's missing values live in
the data (NaN, the sentinels), not as Parquet nulls, so no
definition levels are written.  Asked for (`Options.nulls`,
WriteOpt), every numeric column is OPTIONAL and a missing cell is a
NULL.  That is what pyarrow writes from pandas, and what a reader
that knows no sentinel needs.

### Write (VAR pool: POOL ; f: PTR Frame.Fr ; RO path: STR) RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

_(undocumented)_

### WriteTs (VAR pool: POOL ; KEPT ts: PTR Frame.Ts ; RO path: STR) RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

the time axis becomes an INT64 column 'time' (epoch seconds),
and the resolution, convention and description ride in the
file-level key_value_metadata, so TsRead answers the same
frame back

### WriteX (VAR pool: POOL ; f: PTR Frame.Fr ; RO path: STR ; RO kvK: SLICE OF STR ; RO kvV: SLICE OF STR ; RO nsCols: SLICE OF STR) RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

WriteX is Write plus two things a data service needs: file-level
key_value_metadata pairs (the zarr proxy rides its JSON-LD
data passport under 'data_passport', as pyarrow's writer
does), and INT64 columns named in nsCols annotated as
TIMESTAMP(NANOS, adjusted-to-UTC).  pyarrow then reads a real
timestamp[ns] column, not a bare integer.

### BytesX (VAR pool: POOL ; f: PTR Frame.Fr ; RO kvK: SLICE OF STR ; RO kvV: SLICE OF STR ; RO nsCols: SLICE OF STR) : SLICE OF BYTE RAISES Faults.BadArg, ValueRange, Overflow, IndexError

BytesX answers WriteX's document, IN MEMORY, for a caller that is
answering a request rather than filling a directory.  The whole
file was already assembled in a buffer before WriteX touched the
disk; this hands that buffer over instead, so a server does not
need a per-request temp file it must then read back and remove.
It raises no Io.IOError, because nothing is opened.

### CONST CodecNone

_(undocumented)_

### CONST CodecSnappy

_(undocumented)_

### CONST CodecGzip

_(undocumented)_

### CONST CodecZstd

_(undocumented)_

### TYPE Options

Options holds what WriteX takes, and three things a dataframe
written for pandas and pyarrow needs.  The cp-kernel's time
series renditions (2026-10-09), which pyarrow writes from pandas,
found them:

  usCols -- INT64 columns (microseconds since the epoch)
            annotated TIMESTAMP(MICROS, isAdjustedToUTC false):
            pandas' naive datetime64[us], a time WITHOUT a zone
            said.  nsCols, which says UTC, is the other one;
            a column in both is BadArg.
  i8Cols -- I16 or I32 columns written as INT32 annotated
            INT_8, which pyarrow reads as int8: Frame has no
            signed 8-bit arm (BYTE is unsigned, written UINT_8).
            A value outside -128 .. 127 is BadArg, the column
            named; a missing cell is not looked at when nulls.
  nulls  -- every column but BOOL and STR is OPTIONAL, and a
            cell that is the column's missing value (or NaN, in
            a real column) is a NULL: definition levels, one
            bit-packed run, and the value left out.  FALSE
            writes WriteX's bytes.

  codec  -- every page compressed so, and said in the column's
            metadata; another number is BadArg.

  usUtcCols -- INT64 columns (microseconds since the epoch)
            annotated TIMESTAMP(MICROS, isAdjustedToUTC true):
            polars' Datetime('us', 'UTC') and pandas'
            datetime64[us, UTC].  The icos-atm port asked for it
            (2026-11-20): a file with usCols beside one polars
            wrote compared a zoned time with a naive one.  It was
            added last, so a record value built in field order
            keeps its meaning.  A column in two of nsCols, usCols
            and usUtcCols is BadArg.

  rowGroup -- the rows of a row group, the last one holding the
            rest; 0 writes one row group, as before.  m9bus
            asked for these four (2026-12-02): a log segment
            stored as Parquet, read a row group at a time.
  statCols -- INT64 columns whose chunks carry Statistics: min and
            max of the values written (both the deprecated and
            the min_value/max_value fields) and null_count, with
            TYPE_ORDER column orders so a reader trusts them.  A
            chunk with no value carries null_count alone.
  nullOf, nullBy -- pairs: column nullOf[i] is OPTIONAL, and a row
            where the BOOL column nullBy[i] is TRUE is a NULL in
            it.  Any kind may be so, BOOL and STR too (an empty
            string is then a value, a null is a null).  The
            nullBy columns are not written.  A pair names columns
            of the frame, nullBy ones BOOL, or BadArg says which.

A zeroed record is WriteX with nothing asked: empty slices,
nulls FALSE, CodecNone.  Every name in usCols, usUtcCols and i8Cols must be a column
of the frame of the right kind, or BadArg says which (nsCols is
not held to the frame, as WriteX never held it).

- `kvK, kvV : SLICE OF STR` -- file-level key_value_metadata
- `nsCols : SLICE OF STR` -- INT64 as TIMESTAMP(NANOS, UTC)
- `usCols : SLICE OF STR` -- INT64 as TIMESTAMP(MICROS, local)
- `i8Cols : SLICE OF STR` -- an I16 or I32 column as INT_8
- `nulls : BOOL` -- missing cells as Parquet nulls
- `codec : I64` -- CodecNone, CodecSnappy, CodecGzip, CodecZstd
- `usUtcCols : SLICE OF STR` -- INT64 as TIMESTAMP(MICROS, UTC)
- `rowGroup : I64` -- rows a row group; 0: one group
- `statCols : SLICE OF STR` -- INT64 columns with min/max statistics
- `nullOf, nullBy : SLICE OF STR` -- a column, and the BOOL column marking its nulls

### WriteOpt (VAR pool: POOL ; f: PTR Frame.Fr ; RO path: STR ; RO o: Options) RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

_(undocumented)_

### TYPE Stream

Stream is a file written a row group at a time, for rows that do
not fit in one Frame: StreamBegin, StreamAdd as often as wanted,
StreamEnd.  m9bus merges a month of log segments so (2026-12-03).
The fields are the writer's own.  Every call on one stream names
the same pool, which keeps the options, the columns and the row
groups' metadata, a few hundred bytes a group; the pages go to the
file as they are made.  The file is a Parquet file only after
StreamEnd.

- `path : STR`
- `o : Options`
- `began, ended, fixed : BOOL`
- `at, rows, ngroups, ncols : I64`
- `names : SLICE OF STR`
- `kinds : SLICE OF I64`
- `opt : SLICE OF BOOL`
- `gb : SLICE OF BYTE`
- `gn : I64`

### StreamBegin (VAR pool: POOL ; RO path: STR ; RO o: Options ; VAR s: Stream) RAISES Io.IOError, Faults.BadArg, ValueRange

StreamBegin writes the magic to path, replacing a file there, and
keeps a copy of o.

### StreamAdd (VAR pool: POOL ; VAR s: Stream ; f: PTR Frame.Fr) RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

StreamAdd appends f's rows as row groups of o.rowGroup rows (0:
one group), as WriteOpt writes them; a frame of no rows adds none.
The first frame fixes the columns: a later one whose columns,
kinds or OPTIONAL ones differ is BadArg and adds nothing.  Frames
whose rows are whole multiples of o.rowGroup, but the last, give
the bytes WriteOpt gives for all their rows in one frame.

### StreamEnd (VAR pool: POOL ; VAR s: Stream) RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

StreamEnd writes the footer: the columns, every row group, o's
key-value pairs.  A stream no frame was added to is BadArg.

### BytesOpt (VAR pool: POOL ; f: PTR Frame.Fr ; RO o: Options) : SLICE OF BYTE RAISES Faults.BadArg, ValueRange, Overflow, IndexError

BytesOpt answers WriteOpt's document in memory, as BytesX is
WriteX's.

### Read (VAR pool: POOL ; RO path: STR) : PTR Frame.Fr RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

_(undocumented)_

### TsRead (VAR pool: POOL ; RO path: STR) : PTR Frame.Ts RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

_(undocumented)_

### TYPE Info

Info is what a file's footer says, for a reader that chooses
row groups before reading any (m9bus, 2026-12-02).  A chunk's
statistics are kept when its column is INT64 and they say a min
and a max of 8 bytes: min_value and max_value, or the deprecated
min and max when only those are there.  hasStat is FALSE for every
other chunk, and statMin and statMax are then 0.

- `rows : I64` -- all row groups' rows
- `groups : I64`
- `groupRows : SLICE OF I64` -- each row group's rows
- `names : SLICE OF STR` -- the columns, in order
- `optional : SLICE OF BOOL` -- each column OPTIONAL
- `kvK, kvV : SLICE OF STR` -- key_value_metadata
- `hasStat : SLICE OF BOOL` -- group g, column c: g * LEN (names) + c
- `statMin, statMax : SLICE OF I64`
- `nullCount : SLICE OF I64` -- -1 when not said

### TYPE ColInfo

_(undocumented)_

- `name : STR`
- `phys : I64`
- `conv : I64` -- converted_type, -1 none
- `optional : BOOL`

### TYPE Chunk

one column of one row group

- `codec : I64`
- `nvals : I64` -- values, nulls counted
- `off : I64` -- data_page_offset
- `dictOff : I64` -- dictionary_page_offset, -1 none
- `size : I64` -- total_compressed_size, -1 not said
- `hasStat : BOOL` -- an INT64 min and max were said
- `smin, smax : I64`
- `snull : I64` -- null_count, -1 not said

### TYPE Footing

Footing is a file's metadata parsed: its columns, its row groups'
column chunks (group g, column c at g * ncols + c), their
statistics and the key-value pairs.  A reader that reads a file
more than once parses it once (ReadFooting) and hands it to
InfoOf and ReadGroupsFrom: m9bus's month files have footers of
some 250 row groups, 3.8 ms to parse (2026-12-03).  A file's
footing holds while the file is not written again.

- `rows : I64`
- `ncols : I64`
- `cols : SLICE OF ColInfo`
- `ngroups : I64`
- `chunks : SLICE OF Chunk` -- group g, column c: g * ncols + c
- `kvKeys : SLICE OF STR`
- `kvVals : SLICE OF STR`
- `nkv : I64`

### ReadFooting (VAR pool: POOL ; RO path: STR) : Footing RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

ReadFooting reads and parses the metadata as Footer does.

### InfoOf (VAR pool: POOL ; RO m: Footing) : Info RAISES Faults.BadArg

InfoOf answers what Footer answers, from a footing.

### ReadGroupsFrom (VAR pool: POOL ; RO path: STR ; RO m: Footing ; g0, gn: I64 ; RO cols: SLICE OF STR ; RO nullSuffix: STR) : PTR Frame.Fr RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

ReadGroupsFrom is ReadGroups with the file's footing given.

### CopyFooting (VAR pool: POOL ; RO f: Footing) : Footing

CopyFooting answers a copy of f in pool.

### Footer (VAR pool: POOL ; RO path: STR) : Info RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

Footer reads the file's metadata only: its row groups, columns,
key_value_metadata and INT64 statistics.  It reads the first 4
bytes, the last 8 and the metadata, by Io.ReadFileAt, not the
file: a start of m9bus reads every segment's footer (S1,
2026-12-03).  No page is decoded.

### ReadGroups (VAR pool: POOL ; RO path: STR ; g0, gn: I64 ; RO cols: SLICE OF STR ; RO nullSuffix: STR) : PTR Frame.Fr RAISES Io.IOError, Faults.BadArg, ValueRange, Overflow, IndexError

ReadGroups reads row groups g0 .. g0 + gn - 1, and only the
columns cols names, in the file's order (cols empty: all).  A
name that is no column, or a group range outside the file, is
BadArg.  nullSuffix '' reads NULLs as Read does: the arm's missing
value, and a null BOOLEAN refused.  Otherwise each OPTIONAL column
X is followed by a BOOL column X + nullSuffix, TRUE where X is
NULL; X then holds 0, FALSE or '' there, and a null BOOLEAN is
read too.  It reads the footer as Footer does and then each
column chunk it decodes by itself (its total_compressed_size from
its first page), not the file.

These are libzstd's one-shot calls.  Each makes and frees its own
context, so any number of threads may call them at once.  An error is
a size_t near 2 ** 64, which I64 () refuses with ValueRange.

### ZstdDecompress (dst: C.MutPtr ; cap: C.SizeT ; src: C.ConstPtr ; n: C.SizeT) : C.SizeT [REENTRANT]

_(undocumented)_

### ZstdCompress (dst: C.MutPtr ; cap: C.SizeT ; src: C.ConstPtr ; n: C.SizeT ; level: C.Int) : C.SizeT [REENTRANT]

_(undocumented)_

### ZstdBound (n: C.SizeT) : C.SizeT [REENTRANT]

_(undocumented)_
