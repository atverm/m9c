"""mqttpaho.py runs paho-mqtt, a client M9 did not write, against
mosquitto and against the bus, and compares what it sees.

    uv run --python 3.12 --with paho-mqtt==2.2.0 python -I tests/mqttpaho.py ORACLE-PORT BUS-PORT

One client subscribes to three filters at QoS 1; another publishes a
retained message first, then live messages at QoS 0 and 1 across the
filters.  The subscriber records each message's topic, payload, QoS
and retain flag in order, and the grants of its SUBSCRIBE.  The
records from the two brokers must be equal.
"""
import sys
import threading
import time

import paho.mqtt.client as mqtt

ORACLE, BUS = int(sys.argv[1]), int(sys.argv[2])


def run(port, tag):
    seen = []
    grants = []
    subscribed = threading.Event()

    def on_connect(c, ud, flags, rc, props=None):
        c.subscribe([(tag + "/a/#", 1), (tag + "/+/b", 0), (tag + "/c", 1)])

    def on_subscribe(c, ud, mid, reason_codes, props=None):
        grants.extend(int(x.value) if hasattr(x, "value") else int(x) for x in reason_codes)
        subscribed.set()

    def on_message(c, ud, m):
        seen.append((m.topic, m.payload.decode(), m.qos, bool(m.retain)))

    pub = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=tag + "-pub")
    pub.connect("127.0.0.1", port)
    pub.loop_start()
    pub.publish(tag + "/a/kept", "retained", qos=1, retain=True).wait_for_publish(5)

    sub = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=tag + "-sub")
    sub.on_connect = on_connect
    sub.on_subscribe = on_subscribe
    sub.on_message = on_message
    sub.connect("127.0.0.1", port)
    sub.loop_start()
    subscribed.wait(5)
    time.sleep(0.5)
    for k, (topic, qos) in enumerate([("/a/x", 0), ("/a/b", 1), ("/z/b", 1), ("/c", 0),
                                      ("/c", 1), ("/d", 1), ("/a/x/y", 1)]):
        pub.publish(tag + topic, "m%d" % k, qos=qos).wait_for_publish(5)
    time.sleep(1.0)
    pub.publish(tag + "/a/kept", "", qos=1, retain=True).wait_for_publish(5)
    time.sleep(0.5)
    for c in (sub, pub):
        c.loop_stop()
        c.disconnect()
    return grants, [(t.replace(tag, "T"), p, q, r) for t, p, q, r in seen]


a = run(ORACLE, "paho-o")
b = run(BUS, "paho-o")
if a != b:
    print("FAIL: paho sees the bus differently\n    bus       %s\n    mosquitto %s" % (b, a))
    sys.exit(1)
print("mqttpaho: paho-mqtt 2.2.0 sees the bus as it sees mosquitto: grants %s, %d messages"
      % (a[0], len(a[1])))
