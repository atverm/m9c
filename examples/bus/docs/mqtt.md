# MQTT: the subset, and how it is judged

m9bus speaks a subset of MQTT 3.1.1
(OASIS, 2014).  The judge is a real broker, **mosquitto 2.0.20**, run
from the image `eclipse-mosquitto:2.0.20` in a container, with the
configuration below.  The same scripted sessions are played against
mosquitto and against m9bus.  Every byte each client receives must be
the same from both.

## The subset

| packet | m9bus does |
|---|---|
| CONNECT, CONNACK | protocol level 4 only; clean session 1 only.  A client id of any length, or an empty one, which the broker names: mosquitto takes a 30-character id, as 3.1.1 allows (the control, 2026-12-02).  The keep-alive is held: a client silent for 1.5 times it is disconnected.  No username or password yet; no will. |
| PUBLISH | QoS 0 and QoS 1 in both directions.  A QoS 1 PUBLISH from a client is answered with PUBACK.  A message goes to every subscription that matches, at the lower of the two QoS.  The retain flag keeps the topic's last message; an empty retained message removes it. |
| PUBACK | for each QoS 1 message the broker sends. |
| SUBSCRIBE, SUBACK | topic filters with `+` and `#`.  Each filter is granted the lower of the QoS asked and 1.  The topic's retained messages are sent at once, with the retain flag. |
| UNSUBSCRIBE, UNSUBACK | yes |
| PINGREQ, PINGRESP | yes |
| DISCONNECT | yes |

Left out, and refused by closing the connection: QoS 2, MQTT 5,
persistent sessions (clean session 0), will messages.  A topic that
begins with `$` is matched only by a filter that begins with `$`
(par 4.7.2).  m9bus publishes no `$SYS` topics.

## The judge's configuration

mosquitto is set to the same subset, so that where m9bus is right it
answers the same bytes:

    listener 1883
    allow_anonymous true
    max_qos 1
    persistence false
    sys_interval 0

`max_qos 1` makes mosquitto grant QoS 1 where QoS 2 is asked.
`sys_interval 0` stops `$SYS` updates, which m9bus does not send.

## Overlapping subscriptions

A client whose subscriptions match a message more than once gets one
copy, at the QoS of the subscription found first.  mosquitto 2.0
searches its tree of filters depth first, level by level: the literal
level, then `+`, then `#`.  A `#` also matches its parent level, and is
found before the parent's own subscriptions.  With
`allow_duplicate_messages` off, 2.0's default, the later matches of the
same message for the same client are skipped.  So `a/o/a` at QoS 0 and
`a/o/#` at QoS 1 deliver `a/o/a` once at QoS 0, in either order of
subscribing (probed 2026-12-02).  m9bus searches the same way.

## How it is judged

`tests/mqttcheck.py` plays scripted sessions.  Each is a list of steps
for one or more clients: connect, send a packet's bytes, wait, and
read.  The clients are raw sockets that encode and decode MQTT in the
test.  The broker under test is either mosquitto or m9bus.  For each
session the bytes each client received, in order, are compared between
the two brokers.  Nothing is masked.  Packet identifiers that the
broker chooses are compared too: both number a client's outgoing QoS 1
messages from 1.

A session that mosquitto answers in a way that depends on timing is
not used: the script waits for each answer before it sends the next
step.

Then `paho-mqtt` 2.2, a client M9 did not write, talks to m9bus:
publish and subscribe with wildcards, QoS 1 with acknowledgements, and
retained messages.  It must see what it sees with mosquitto.

## What is held

- Connect: CONNACK for a good CONNECT, a long client id included;
  refusal code 1 for protocol level 3; the connection closed for a
  first packet that is not CONNECT.
- Publish and subscribe: exact filters, `+`, `#`, `+/#`, overlapping
  subscriptions (one copy, see below), QoS 0 to QoS 1 and back, the
  order of messages kept per publisher.
- QoS 1: PUBACK to the publisher; the subscriber's PUBLISH with a
  packet identifier and its PUBACK.
- Retained: kept, replaced, removed by an empty message, sent on
  subscribe with the retain flag, and live messages sent without it.
- Unsubscribe; ping; disconnect; the keep-alive.
- `$` topics against `#` and `+`.
- Many clients: 1,000 subscribers on tasks, each receiving its
  messages.
