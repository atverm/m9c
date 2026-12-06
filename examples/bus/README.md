# bus: a message bus for instruments

A small message bus written in M9, about 6,200 lines.  It is an
append-only log in the manner of Kafka, with an HTTP API and an MQTT
3.1.1 broker as its ways in, and adapters that turn an instrument's
messages into records.  The log rests on disk as JSON lines while a
segment is open, and as Parquet once it closes.  It runs in front of
real air-quality monitors and energy meters.

What it shows of M9:

- **Tasks for connections.**  `HttpServer` with `cfg.tasks`, so every
  connection is a TASK, and a long poll (`wait=`) parks its task rather
  than a thread.  The MQTT broker serves each client in a task over
  `Tcp`.
- **A monitor and reads outside it.**  The log's one claim guards the
  segment table only.  Closed segments never change, so they are read
  without it ([docs/scaling-plan.md](docs/scaling-plan.md), S2).
- **Parquet as the store.**  `Parquet`'s footer reads, row-group reads
  by statistics, column reads and its stream writer
  ([docs/parquet-plan.md](docs/parquet-plan.md)).
- **Every rule written down and judged.**  Each page under `docs/`
  fixes what a part does.  A model written from that page alone, in
  Python, judges the bus.

## The parts

| file | what it is |
|---|---|
| `src/Bus.m9` | the program: arguments, routes, the broker's thread |
| `src/Log.m9` | the log: topics, segments, the rules time and seq, consumer groups, retention, crash recovery, statistics ([docs/log.md](docs/log.md)) |
| `src/SegPq.m9` | closed segments as Parquet, and their reads |
| `src/Mqtt.m9` | the MQTT 3.1.1 broker: QoS 0 and 1, retained messages, wildcards ([docs/mqtt.md](docs/mqtt.md)) |
| `src/Adapt.m9` | adapters configured in `DIR/adapters.json`: JSON, CSV and single-value payloads, bursts collected into one record ([docs/adapters.md](docs/adapters.md)) |
| `src/Page.m9` | the page at `/bus/` and the series API ([docs/page.md](docs/page.md)) |

## Running it

    m9c --make -o bus -I src src/Bus.m9
    ./bus serve --data=data --port=8150 --mqtt-port=1883

It needs m9 0.30.0 or later (`Tcp`, and Parquet's footer and stream
calls).  Then, with the bus's own HTTP API:

    curl -X PUT localhost:8150/api/v1/topics/lab/t1 -d '{"rule": "time"}'
    curl -X POST localhost:8150/api/v1/topics/lab/t1/records \
         -d '{"fields": ["time", "co2"], "rows": [[1795969093000, 412]]}'
    curl 'localhost:8150/api/v1/topics/lab/t1/records?from=0'

and open `http://localhost:8150/bus/`.  An instrument that publishes
over MQTT needs one mapping in `data/adapters.json`, read at start:

    [{"filter": "tele/+/SENSOR", "topic": "lab/plug/{1}", "format": "json",
      "time": {"field": "Time"}, "fields": {"power": "ENERGY.Power"}}]

    mosquitto_pub -p 1883 -t tele/plug1/SENSOR \
         -m '{"Time": "2026-12-05T10:00:00Z", "ENERGY": {"Power": 84}}'

`./bus` without arguments prints its options.

## How it is judged

`runtime/test/bus.sh` in the m9 tree is the gate.  It has three parts:

- **log**: `tests/logcheck.py` sends 3,000 requests of a seeded mix,
  kills and restarts the bus among them, and holds every answer to
  `tests/logmodel.py`, a model of [docs/log.md](docs/log.md).
- **mqtt**: `tests/mqttcheck.py` plays scripted sessions against
  mosquitto and against the bus and requires the same packets.  Then
  paho-mqtt, a client M9 did not write, goes through both.
- **segments**: `tests/segcheck.py` has pyarrow read every converted
  segment and requires the records the log answers.  Then the log part
  runs again with every closed segment in Parquet.

`runtime/test/bussabotage.txt` lists 56 small breaks of the bus, each
naming the check that must go red.

This is the core of a larger repository, m9bus, from which it was
copied ([ORIGIN.md](ORIGIN.md)).  That repository also serves an API
for one vendor's monitors, polls them, has an admin console, and holds
the deployment.  Those parts are not here.
