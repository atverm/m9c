# Scaling: a sensor of 100 million records

The aim was that two years or more of a sensor's records at one a
second, about 100 million, stay manageable.  This page lists where the
log would break at that size and the steps that fix it.  The code
refers to the steps by name: S0 to S5, and S2b.

## Where it would break

At segmentRecords 10,000 a sensor of 100 million records has 10,000
segments.  A closed segment of a typical air-quality monitor is about
240 KB of Parquet, 2.4 GB a sensor on disk.  That part is fine.  These
parts were not:

1. **Start-up read every Parquet file whole**, to learn each segment's
   first offset, count and newest time from its footer.
2. **One claim for the whole log.**  Every read held it while it loaded
   and decoded its segment, so reads were served one at a time.
3. **A long view read every row.**  A month or a year of one field
   meant reading millions of records; nothing kept a summary.
4. **The segment table was searched from the front.**
5. **10,000 files a sensor in one folder.**

## The steps

- **S0, a scale bench first.**  A program fills a data folder with N
  synthetic records whose Parquet is about as dense as real data, and
  measures start-up, reads old and new, one and eight readers, and the
  bus's memory.  Every answer is checked.  The bench ran before and
  after each step.
- **S1, positioned reads.**  m9's Parquet reads a footer by its tail
  and its metadata alone (`Parquet.Footer`), and a row group by its own
  bytes (`ReadGroups`).  A cold start reads footers, not files.
- **S2, reads outside the claim.**  A closed segment never changes.  A
  read takes the claim briefly to copy the segment table (View), reads
  the closed segments without it, then takes it again to check that
  retention did not pass it and to read the open segment (Finish).  A
  read whose file went meanwhile begins again; the third try reads
  under the claim throughout.
- **S2b, columns, not records.**  The series and the topics page's rate
  read the time column and one field's column only
  (`Log.Points`, `SegPq.Column`), from the row groups whose time
  statistics can hold the span.
- **S3, statistics for long views.**  Each topic under the rule time
  keeps, for three bucket widths (1m, 1h, 1d), one row a complete
  bucket that holds a record, in the internal topic
  `_stats/<level>/<topic>`: its start, and for each numeric field F
  the bucket's F.n, F.mean, F.sd (sample, n - 1; null under two
  numbers), F.min, F.max, F.p5 and F.p95 (numpy's linear rule).  A
  bucket is complete when the topic's newest time has passed its end:
  under the rule time no later record can fall in it.  A crash loses
  nothing and repeats nothing.  The series API chooses the finest
  level that gives at most 10,000 points over the span asked
  ([page.md](page.md)).
- **S4, binary searches** of the segment table, by first offset and,
  under the rule time, by newest time.
- **S5, compaction.**  The closed segments of a complete month are
  merged into one Parquet file, `<first>.m.parquet`, written a row
  group at a time through m9's Parquet stream writer.  Where a field's
  kind differs between the parts it becomes JSON text, the kind that
  holds any value exactly.  Every row group is read back against its
  part before the parts are removed.  A merged file is never renamed
  over a file a reader may hold.  A start removes a file inside the
  previous one's offsets, which is a swap cut short.  Footers of files
  of more than one row group are parsed once and kept, since such a
  file never changes.  Only topics under the rule time without
  retention are compacted.  `--compact=off` turns it off.

## What the bench showed

Ten million records of one sensor, on a laptop, medians of ten:

| read | before | after |
|---|---:|---:|
| a page of records, far back (ms) | 9.2 | 9.7 |
| eight readers at once (req/s) | 81 | 248 |
| the last day of one field (ms) | 879 | 94 |
| the whole span at 1h (ms) | -- | 172 |
| the bus's peak memory (MB) | 445 | 209 |

No read grows with the number of records: a page ten million records
back costs what one a hundred thousand back does.

## How it is judged

In the m9bus repository each step has a gate and its sabotages.  A
writer-and-reader churn test makes about six million checks against the
writers' own records.  A model of the statistics takes p5 and p95 from
numpy, and every stored row must equal it to the last bit.  The
example here keeps the log's gate and the Parquet check
([../README.md](../README.md)).
