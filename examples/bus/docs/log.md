# The log: rules

This page fixes what the log does.  Two
programs are written from it: the bus (`src/`, M9), and a model
(`tests/logmodel.py`, Python), written from this page alone, without
reading the bus.  The gate runs the same random operations against both
and compares every answer.  Where this page is silent, the gate cannot
judge.  So a rule that matters is written here first.

Every rule is deterministic.  Nothing depends on the wall clock, on
byte counts or on the order threads run.  The model can then predict
every answer exactly.

## Names

- A **topic** is 1 to 200 characters: segments joined by `/`.  A
  segment is 1 to 64 characters of `A-Z a-z 0-9 . _ -`, and is not
  `.` or `..`.  The first segment does not begin with `_`.  The last
  segment is not `records`: `/topics/a/records` reads topic `a`.
  Examples: `air/0a1b2c3d4e5f`, `lab/t1/temp`.
- A **field**, a **producer** and a **group** are 1 to 64 characters
  of `A-Z a-z 0-9 . _ -`.
- A name that breaks these rules is refused with 400.
- A request's checks run in this order: the names, then whether the
  topic exists (404), then the parameters and the body (400).  So a
  read of a missing topic with a bad `max` is 404 (the second gate
  seed, 2026-12-02).

## Topics

- A topic has a **rule**: `time` or `seq`.  It also has
  **segmentRecords** (default 10,000; 100,000 before 2026-12-02: a closed
  segment is stored as Parquet, docs/parquet-plan.md), **retainMs** (0: keep all) and
  **retainRecords** (0: keep all).
- `PUT /api/v1/topics/{topic}` with `{"rule": R, "segmentRecords": N,
  "retainMs": N, "retainRecords": N}` creates the topic, or changes
  its settings.  Every key may be left out; a left-out key keeps its
  value, or its default on creation.  segmentRecords is 1 to
  10,000,000; retainMs and retainRecords are 0 or more.  The answer is
  the topic's state, as `GET` gives it: 201 when created, 200 when
  changed.  Changing the rule of a topic that exists is refused with
  409.
- Producing to a topic that does not exist creates it with the rule
  `time` and the defaults.

## Records

- A record is an **offset**, a **time** and **values** under
  **fields**.
- Offsets start at 0 in each topic and grow by 1 for each stored
  record.  An offset is never used twice, even after retention removes
  its record.
- A time is a whole number of milliseconds since 1970-01-01 UTC, from
  946,684,800,000 (2000) up to but not including 4,102,444,800,000
  (2100).
- The fields of a record are the batch's fields.  `time` is always the
  first field, and the record's time is its value.

## Producing

`POST /api/v1/topics/{topic}/records` with

```json
{"fields": ["time", "co2", ...], "rows": [[1795969093000, 797, ...], ...],
 "producer": "p1", "seq": 41}
```

The batch is checked whole before anything is stored.  It is refused
with 400 when any of these fails:

- `fields`: 1 to 200 distinct field names, `time` first.
- `rows`: 0 to 100,000 rows.  Each is an array with as many values as
  there are fields.  A value is a number, a string, `true`, `false` or
  `null`, never an array or an object.  The first value is a time, as
  above.
- Under the rule `time`: the times strictly increase within the batch.
  `producer` and `seq` must be absent.
- Under the rule `seq`: `producer` is a name, and `seq` is a whole
  number from 0.  Row i of the batch carries the sequence number
  `seq + i`.  Times may come in any order.
- The body is at most 4 MB of JSON.

Then each row, in order, is **stored once**:

- Under `time`, a row is stored when its time is after the newest time
  the topic holds, and skipped otherwise.  A topic with no record
  holds no time, and the first row is stored.
- Under `seq`, a row is stored when its sequence number is after the
  last one stored from its producer, and skipped otherwise.  A
  producer the topic has not seen has stored none, and its first row
  is stored.

A stored row gets the next offset.  The topic's newest time is then
the largest time it has stored, under either rule.  Under `time` that
is the time of the last stored row.

The answer is 200 with

```json
{"stored": 3, "skipped": 1, "first": 17, "next": 20, "newest": 1795969099000}
```

`first` is the offset of the first row stored by this batch, or `null`
when none was.  `next` is the offset the next stored row will get.
`newest` is the topic's newest time, or `null` when it holds none.

Repeating a batch therefore stores nothing the second time, under
either rule.

## Segments and retention

- A topic's records are kept in segments, in offset order.  A segment
  holds at most segmentRecords records.  A row that would make the
  open segment hold more starts a new segment.  The old one is then
  closed.
- **Retention** runs whenever a segment closes, after the row that
  started the new segment is stored: that row counts in the topic's
  newest time and in the records it holds.  It removes closed
  segments whole, oldest first, and never the open one.  A closed
  segment is removed when:
  - retainMs > 0, and the newest time in the segment is before the
    topic's newest time minus retainMs;
  - or retainRecords > 0, and the records the topic would still hold
    without the segment are at least retainRecords.
  It stops at the first closed segment that neither condition removes.
- The topic's **first** offset is the first offset of its oldest
  segment.  It is `next` when the topic holds no record.
- Retention changes neither `next` nor `newest`, nor any producer's
  last sequence number.

## Reading

`GET /api/v1/topics/{topic}/records?from=N&max=M&wait=W`, or `since=T`
in place of `from`:

- `from` (default 0) is the first offset wanted.  A `from` below the
  topic's first offset reads from the first offset.  A `from` past
  `next` is refused with 400.
- `since=T` reads from the first record, in offset order, whose time
  is T or later.  When there is none, it reads from `next`.
- `max` is 1 to 10,000 records; the default is 1,000.
- `wait` is 0 to 30,000 ms; the default is 0.  When there is nothing
  to read and wait > 0, the read waits until a record arrives or wait
  has passed.  Then it answers what there is.
- A topic that does not exist is 404.

The answer is 200 with

```json
{"first": 0, "next": 20, "records": [
   {"fields": ["time", "co2"], "rows": [[17, 1795969093000, 797], ...]},
   {"fields": ["time", "co2", "pm02"], "rows": [[19, 1795969099000, 801, 3]]}]}
```

- `records` holds the records read, at most `max`, in offset order.
  Records that follow each other with the same fields are one group.
  A row is the record's offset, then its values.
- `first` is the topic's first offset.
- `next` is the offset after the last record read.  When none was
  read, it is where the read began.  A reader passes it as `from` the
  next time.

## The topic's state

`GET /api/v1/topics/{topic}` answers

```json
{"topic": "air/0a1b2c3d4e5f", "rule": "time", "first": 0, "next": 20,
 "newest": 1795969099000, "records": 20, "segments": 1,
 "segmentRecords": 100000, "retainMs": 0, "retainRecords": 0}
```

`records` is the records the topic holds now, `next - first`.
`segments` counts its segments, the open one included; 0 when it holds
none.  A topic that does not exist is 404.

`GET /api/v1/topics` answers `{"topics": [...]}`, every topic's name,
sorted by code point.

## Groups

- `PUT /api/v1/groups/{group}/topics/{topic}` with `{"offset": N}`
  keeps a reader's place: 0 ≤ N ≤ the topic's `next`.  The answer is
  200 with `{"offset": N}`.  A topic that does not exist is 404; an N
  outside the range is 400.
- `GET` of the same path answers `{"offset": N}`, or 404 when the
  group has kept no place in that topic.
- A place may move backwards.  Retention does not change it.

## Restart

The bus keeps everything in files under its data folder.  After a
restart every answer is what it would have been without the restart:
the topics and their settings, every record, `first`, `next`, `newest`,
each producer's last sequence number, and the groups' places.

A batch is answered only after its records are written.  A crash in
the middle of a write may leave the last line of a segment cut short.
That line is dropped at the next start: the batch it belonged to was
never answered.  So nothing answered is lost, and nothing is stored
twice.  The bus does not call fsync.  A power cut may lose what the
system had not yet written to disk.

## Health

`GET /healthz` answers 200 with `ok`.
