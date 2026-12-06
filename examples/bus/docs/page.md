# The page: rules

`bus serve` shows its topics on a page of its own at `/bus/`; `/`
leads there.  The page needs no token: it shows names, counts and
times, and a plot of one field.

Every number the page shows is defined here from the log's records
([log.md](log.md)), so that a check (`tests/pagecheck.py` in the m9bus repository) can compute it from
the records it posted, without reading the bus's code.

## /bus/

A table with one row per topic, in the order `GET /api/v1/topics`
gives.  Each row is

    <tr data-topic="T" data-rule="R" data-records="N" data-newest="MS" data-rate="X">

- `data-records` is the records the topic holds (`next - first`).
- `data-newest` is the topic's newest time in ms, or empty when it
  holds none.
- `data-rate` is the records whose time lies in the hour up to and
  including the newest time (`newest - 3,600,000 < time <= newest`),
  per minute: that count divided by 60, with two decimals (`2.50`),
  rounded half away from zero.  It is `0.00` for a topic with no
  records.
- The row shows the same, with the newest time in UTC and its age at
  the moment the page was made, and links to `/bus/topic?t=T`.

## /bus/topic?t=T&field=F

The topic's page: a plot of field F against time, over the day before
the newest time.

- F defaults to the topic's first field after `time` whose value in
  the last record (the highest offset) is a number.  A topic with no such field has no
  plot.
- The points are the records with `newest - 86,400,000 <= time <=
  newest`, at most the 10,000 newest of them, in offset order.  A
  record whose value under F is not a number, or that has no field F,
  is a gap.
- The page carries `<div class="plot" data-field="F" data-points="N">`
  around the plot, N the points that are numbers.  The plot is
  Plot.Chart's SVG, one trace, times as days since 1970.
- A topic that does not exist is 404; a field it never had is a plot
  with no points.

## /api/v1/series/{topic}?field=F

The data the plot draws, as JSON:

    {"field": "co2", "t": [1795969093000, ...], "v": [797, null, ...]}

`t` and `v` follow the points above; `v` is `null` for a gap.  So the
plot can be checked against the records it stands for.  F defaults as
for the page.  A topic that does not exist is 404.  (Not under
`/api/v1/topics/`: there `a/series` would be a topic's name.)

### A span: from, to and level (S3)

`/api/v1/series/{topic}?field=F&from=A&to=B[&level=L]` answers a span
of times in ms (from 2000-01-01 when `from` is missing, to now when
`to` is).  Without `from`, `to` and `level` the answer is the day's,
as above.

- `level=raw`: the records' points from A to B, as above (the last
  10,000 when there are more), with `"level":"raw"`.
- `level=1m`, `1h` or `1d`: one bucket per minute, hour or UTC day
  from the one holding A to the one holding B, for each bucket that
  holds a number of F:

      {"field": "co2", "level": "1h", "t": [start, ...],
       "v": [mean, ...], "min": [...], "max": [...], "n": [count, ...]}

  The buckets come from the log's summaries of closed segments
  (docs/scaling-plan.md, S3) and from the records not yet summarized.
  A topic under the rule seq has no summaries: 400.
- No level: raw when the segments that can hold the span hold at most
  10,000 records, else the finest level with at most 10,000 buckets in
  the span (1d when none has).
- `from` after `to`, a `from` or `to` that is not a whole number, or
  another level: 400.  A topic that does not exist is 404.

In the m9bus repository, `tests/sumcheck.py` holds every number to a model that computes the
buckets from the records it posted.
