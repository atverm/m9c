# Adapters: rules

An adapter turns an instrument's own
data into log records ([log.md](log.md)).  The bus has one kind here:

- **mqttmap**, configured, not programmed: a message published to the
  bus's MQTT broker ([mqtt.md](mqtt.md)) whose topic matches a mapping
  becomes a record in a log topic.  Its payload is read as JSON or as
  a CSV line.  Most instruments need only a mapping.  The first is a
  Tasmota energy plug.
It runs inside the bus.  A program outside the bus that publishes over
MQTT or HTTP needs nothing new.

## One process

`bus serve --data=DIR --port=N --mqtt-port=M` serves the log's HTTP
API and the MQTT broker together.  The mappings are read from
`DIR/adapters.json` at start.  A mapping changes with a restart.

## Mappings

`DIR/adapters.json` is an array of mappings:

```json
[{"filter": "tele/+/SENSOR",
  "topic": "lab/tasmota/{1}",
  "format": "json",
  "time": {"field": "Time", "zone": "+01:00"},
  "fields": {"power": "ENERGY.Power", "total": "ENERGY.Total",
             "voltage": "ENERGY.Voltage"}}]
```

- **filter** is an MQTT topic filter (`+`, `#`).  A message whose topic
  it matches is mapped.  A message may match several mappings; each
  makes its record.
- **topic** is the log topic.  `{N}` is the N-th level of the MQTT
  topic, counted from 0.  The result must be a log topic name
  (log.md, "Names"); a message whose result is not one is counted as
  refused and stored nowhere.
- **format** is `json`, `csv` or `value`.
- **fields** names each record field (after `time`) and where its
  value comes from:
  - under `json`, a dotted path into the payload object:
    `ENERGY.Power`.  A path that is not there, or ends at an array or
    an object, gives `null`.
  - under `csv`, the column, counted from 0, of the payload's line,
    read as RFC 4180: `"co2": 1`.  The payload is one line; a line
    break at its end is ignored, and a payload of two lines is
    refused.  A column the line does not have gives `null`.  A cell
    is a number when it is exactly a JSON number
    (`-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?`, no spaces), and
    text otherwise; an empty cell is `null`.
  - under `value`, there is no `fields`: the payload is one JSON value
    (RFC 8259: a number, a string, `true`, `false` or `null`, with
    white space around it allowed), stored as JSON says, in the one
    field **field** names (default `value`).  An array, an object, or a
    payload that is not one JSON value (`NaN`, bare `on`, nothing) is
    refused.  Home Assistant's mqtt_statestream sends attributes so:
    `84`, `null`, `"Oven Voltage"`.
- **time** says where the record's time comes from:
  - `{"field": PATH}`, or `{"column": N}` under `csv`: an RFC 3339
    time, `YYYY-MM-DDTHH:MM:SS` with 1 to 9 fraction digits optional,
    a capital `T`, and `Z` or `+HH:MM` or `-HH:MM`.  A time with no
    offset is read in `zone` (`Z` or `+HH:MM`, default `Z`): Tasmota
    sends its local time with no offset.  The time is in ms, the
    fraction cut to ms.  A time that breaks the form or the calendar
    is refused.
  - `{"field": PATH, "unit": "s"}` or `"ms"` (or `"column"` under
    `csv`): a whole number of seconds or milliseconds since 1970.  A
    fraction is refused: two languages multiplying it out to ms need
    not round alike.
  - `"arrival"`: the time the broker received the message, in ms.
    Under `value` the time is always `"arrival"`; any other is a
    mistake in adapters.json, and the bus does not start.
  A message whose time cannot be read is refused and stored nowhere.
- The record is stored under the log's rules for its topic.  A topic
  the mapping makes for the first time gets the rule `time`.  So a
  message repeated with the same time is skipped, as a repeated row is.

## Collect mappings

Some instruments publish one value per topic: DSMR-reader's smart
gateway sends `dsmr/reading/electricity_currently_delivered`,
`dsmr/reading/phase_voltage_l1` and forty more, each holding one
number, in a burst every 10 s.  A collect mapping gathers such a burst
into one record:

```json
{"collect": "dsmr/reading/+", "topic": "home/dsmr", "key": 2, "quiet": 3000}
```

- **collect** is the MQTT filter whose messages are gathered.
- **key** is the topic level, from 0, that names the record's field:
  `dsmr/reading/phase_voltage_l1` gives `phase_voltage_l1`.  A name the
  log refuses as a field name (log.md, "Names") makes the message
  refused.
- A payload is one value, read as a CSV cell is: a number when it is
  exactly a JSON number, `null` when empty, text otherwise
  (`000*A` stays text).  A line break at its end is ignored.
- **A group closes** when a message names a field the open group holds
  already: the group is stored as one record, and that message opens
  the next group.  It also closes when no message has come for `quiet`
  ms (default 3,000), so the last burst is not held back.  A group
  holds at most 16 KB of fields and values: a message that would pass
  that closes the group first, and one that cannot fit an empty group,
  or whose MQTT topic is longer than 1 KB, is refused.  A group closes
  on nothing else.
- The record's fields are `time`, then the fields in the order their
  first message arrived.  Its time is the arrival time of the group's
  first message, in ms.  It is stored under the log's rules for the
  topic, a new topic getting the rule `time`.
- **topic** may hold `{N}` levels as a mapping's may, taken from the
  group's first message.
- The counts are those of a mapping: `mapped` counts messages, and
  `stored`, `skipped` and `refused` count records (a refused message
  counts one).  A collect entry's line in `/api/v1/adapters` has
  `"collect"` in place of `"filter"`.

## What is counted

`GET /api/v1/adapters` answers, for each mapping in order:
`{"filter": F, "topic": T, "mapped": N, "stored": N, "skipped": N,
"refused": N}`.  `mapped` counts the messages its filter matched.
The other three count what became of them.  The counts start at 0
with each start of the bus.

## How it is judged

In the m9bus repository, `tests/adaptermodel.py` is these rules in
Python, written from this page, and `tests/adaptercheck.py` publishes
payloads with paho-mqtt and reads the log's topics and counts back over
HTTP.  Every record and count must be the model's.  The payloads are
recorded: a Tasmota plug's, others from the vendors' documented
examples, and the edge cases by hand.  The example keeps the log's
gate and the broker's ([../README.md](../README.md)).
