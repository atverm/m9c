# Parquet segments

The log keeps a topic's records in segments of JSON lines
([log.md](log.md)).  Data should rest on disk as Parquet, not as the
JSON it arrived in, so every closed segment becomes Parquet.

## The design

- **The open segment stays a line file.**  Parquet cannot be appended
  to, and a write must stay one append.  Nothing about producing
  changes.
- **A segment that closes becomes Parquet.**  `<first>.parquet`
  replaces `<first>.seg` once it is written and read back equal.  The
  closing write does not wait for it.  A thread converts closed
  segments, and until one is done the line file serves its reads.
  `--convert=sync` converts before Produce answers, for the gates, and
  `--convert=off` does not convert.
- **Columns:** `offset` (INT64), `time` (INT64, ms, annotated as
  TIMESTAMP(MILLIS, UTC)), under the rule seq also `producer` (string)
  and `seq` (INT64), then one column per field, in the order the
  segment's headers first name them.  A field a header does not name
  is null in that header's rows.  So a header change within a segment
  needs no new file.  The file's key_value_metadata holds each distinct
  header and the offset where it starts, so a read answers the same
  groups as before.
- **Types, per column and per segment:**
  - every value a JSON integer (no `.` or exponent) that fits INT64:
    INT64;
  - every value a number, some not integers: DOUBLE;
  - every value `true` or `false`: BOOLEAN;
  - every value a string: string (UTF-8);
  - anything mixed (`"unavailable"` beside `227.0`, an integer beside
    a fraction where the text matters): a string column holding each
    value's JSON text, named as such in the metadata.  Reading it back
    gives the value exactly as stored.  Other tools see text in such a
    column.
  - `null` anywhere: the column is OPTIONAL and the cell is a Parquet
    null.
- **A read answers exactly what it would from the line file.**  A
  record read from Parquet is rendered as the line it was stored as,
  byte for byte.  The conversion keeps an INT64 column only when every
  value's text is the integer's plain digits.  It keeps a DOUBLE column
  only when every value's text is the shortest round-trip form of its
  double.  Otherwise the column is JSON text.
- **Row groups of 10,000 records**, each with min and max statistics
  for `offset` and `time`.  A read by offset or by time opens only the
  row groups that can hold its answer.  The statistics are the index;
  there is no index file.
- **Compression ZSTD.**
- **Retention** removes `.parquet` files whole.
- **Crash safety:** the conversion writes `<first>.parquet.tmp`, reads
  it back and compares it with the line file, renames it, and only
  then removes `<first>.seg`.  At start, a `.tmp` is removed.  A
  segment with both files keeps the Parquet one if it reads back
  equal, else the line file, and converts again.
- **Smaller open segments:** with closed segments cheap to read, the
  default segmentRecords is 10,000, so the one line file a read may
  still load whole is at most about 2 MB.

## What it uses of m9

m9's Parquet module (`docs/modules/Parquet.md`) since 0.30.0:

1. a writer of several row groups, with min/max statistics for INT64
   columns, OPTIONAL columns of every type, ZSTD and
   key_value_metadata, and a stream writer that takes a row group at a
   time;
2. a reader of the footer alone: row groups, their row counts and
   statistics, the schema and the metadata;
3. a reader of chosen row groups and chosen columns.

pyarrow is the oracle for all three in m9's own gates.  The example's
gate holds the converted segments to pyarrow too
([../README.md](../README.md)).
