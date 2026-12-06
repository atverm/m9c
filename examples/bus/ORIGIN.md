# Where this example comes from

The m9bus repository, commit 892864e (2026-12-05), copied on purpose
for m9 0.30.0.  A later change there reaches this copy only by another
deliberate copy.

- `src/Log.m9`, `src/SegPq.m9`, `src/Mqtt.m9`, `src/Adapt.m9`,
  `src/Page.m9`: as there.  Five comments of Log.m9 and SegPq.m9
  were reworded, to stop naming the parts and the hosts this copy
  leaves out.  No code line differs.
- `src/Bus.m9`: the program with the vendor API, the monitor polling,
  the admin API and its console, and the token commands taken out.
  `/` leads to the page.
- `tests/`: the checks of the log, the broker and the Parquet
  segments, unchanged but for one topic name: a real monitor's serial
  became the made-up `0a1b2c3d4e5f`, in `logcheck.py` and in the
  examples of `docs/log.md`.  The gate that runs them is the m9 tree's
  `runtime/test/bus.sh`.
- `docs/`: `log.md` and `mqtt.md` as there, but for that serial and
  their first line's pointer to the repository's plan; `adapters.md`
  and `page.md` without the parts this copy leaves out;
  `parquet-plan.md` and `scaling-plan.md` rewritten from that
  repository's plans as the design they arrived at.
- `runtime/test/bussabotage.txt`: the 56 entries of that repository's
  sabotage list whose files are here and whose checks are the gate's.
