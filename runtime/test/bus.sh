#!/bin/sh
# This gate holds examples/bus, a message bus for instruments: an
# append-only log with an HTTP API, its closed segments as Parquet, and
# an MQTT 3.1.1 broker.  It has three parts; all run when none is named.
#
#   log       examples/bus/tests/logcheck.py: 3,000 requests of a seeded
#             mix, each answer held to tests/logmodel.py, a model of
#             docs/log.md written from that page alone.  A kill and a
#             restart are among them.
#   mqtt      tests/mqttcheck.py plays scripted MQTT sessions against
#             mosquitto, the judge, and against the bus, and requires
#             the same packets back; its control is a session whose
#             answer it changes, which must be seen.  Then paho-mqtt, a
#             client M9 did not write, publishes and subscribes through
#             both, and must get the same messages.
#   segments  tests/segcheck.py: pyarrow reads every Parquet segment the
#             bus converts, and must find the records the log answers.
#             Then the log part again with --convert=sync, so that most
#             of its reads cross Parquet segments.
#
#   sh bus.sh [log] [mqtt] [segments]
#
# The judges: mosquitto (the binary on PATH, else the
# eclipse-mosquitto:2.0.20 image under docker), paho-mqtt 2 and pyarrow
# (BUSPAHO_PY and BUSARROW_PY when they name a Python that has them,
# as the macOS round's pinned wrappers do; else the CI image's venv
# /opt/m9judge; else the python3 here when it imports them; else uv,
# which fetches paho-mqtt 2.2.0 and pyarrow 21.0.0).  A judge that is missing is a
# SKIP, said out loud.  Under CI it is a failure: the CI image carries
# all three.
#
# BUS names a bus to judge instead of building one: the sabotage
# runner hands it a broken copy's (runtime/test/bussabotage.txt).
# Every server is stopped by the PID this script started, never by name.
TG=$(mktemp -d "${TMPDIR:-/tmp}/m9gate.XXXXXX")
pids=
cname=
# stop: the servers this script started, by their PIDs, and the judge's
# container by its name
stop () {
  for p in $pids; do kill "$p" 2> /dev/null; wait "$p" 2> /dev/null || :; done
  pids=
  if [ -n "$cname" ]; then docker stop "$cname" > /dev/null 2>&1 || :; fi
  cname=
}
trap 'stop; rm -rf "$TG"' EXIT
set -e
cd "$(dirname "$0")"
EX=$(cd ../../examples/bus && pwd)
PARTS=${*:-log mqtt segments}
command -v python3 > /dev/null || { echo "SKIP: bus (no python3)"; exit 0; }

# skip WHAT: a SKIP on a machine, a failure under CI
skip () {
  if [ -n "${CI:-}" ]; then echo "bus: FAIL -- $1, which CI must have"; exit 1; fi
  echo "bus: SKIP $1"
}

if [ -z "${BUS:-}" ]; then
  . ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
  export M9RUNTIME=$(cd .. && pwd)
  export M9LIBRARY=$(cd ../../corpus && pwd)
  ( cd "$TG" && "$M9C" --make -o bus -I "$EX/src" "$EX/src/Bus.m9" ) > "$TG/build.txt" 2>&1 ||
    { echo "bus: FAIL building the bus:"; tail -8 "$TG/build.txt"; exit 1; }
  BUS=$TG/bus
fi

# log [ARGS]: the log's gate, its answers against the model
log () {
  for s in ${LOGCHECK_SEEDS:-1}; do
    BUS_ARGS="$*" LOGCHECK_SEED=$s python3 -I "$EX/tests/logcheck.py" "$BUS" ||
      { echo "bus: FAIL the log (seed $s${*:+, $*})"; exit 1; }
  done
}

# py MODULE PIN: a Python that imports MODULE: the CI image's judges'
# venv, this python3, or uv with PIN
py () {
  if [ -x /opt/m9judge/bin/python ] && /opt/m9judge/bin/python -I -c "import $1" 2> /dev/null; then
    echo "/opt/m9judge/bin/python -I"
  elif python3 -I -c "import $1" 2> /dev/null; then echo "python3 -I"
  elif command -v uv > /dev/null; then echo "uv run -q --python 3.12 --with $2 python -I"
  fi
}

for part in $PARTS; do
  case $part in
  log)
    log
    echo "bus: log ok (seeds ${LOGCHECK_SEEDS:-1})" ;;
  mqtt)
    P=${MQTT_PORT:-18883}
    Q=$((P + 1))
    if command -v mosquitto > /dev/null; then
      printf 'listener %s 127.0.0.1\nallow_anonymous true\nmax_qos 1\npersistence false\nsys_interval 0\n' "$P" > "$TG/mosquitto.conf"
      mosquitto -c "$TG/mosquitto.conf" > "$TG/mosquitto.log" 2>&1 &
      pids="$pids $!"
      judge="mosquitto $(mosquitto -h 2>/dev/null | sed -n 's/^mosquitto version \([0-9.]*\).*/\1/p')"
    elif command -v docker > /dev/null && docker info > /dev/null 2>&1; then
      cname=m9gate-bus-mosquitto-$P
      docker rm -f "$cname" > /dev/null 2>&1 || :
      docker run --rm -d --name "$cname" -p 127.0.0.1:$P:1883 \
        -v "$EX/tests/mosquitto.conf:/mosquitto/config/mosquitto.conf:ro" \
        eclipse-mosquitto:2.0.20 > /dev/null
      judge="mosquitto 2.0.20 (docker)"
    else
      skip "mqtt (no mosquitto and no docker for the judge)"
      continue
    fi
    "$BUS" mqtt --port=$Q > "$TG/mqtt.log" 2>&1 &
    pids="$pids $!"
    ulimit -n 4096 2> /dev/null || :
    python3 -I -c 'import time; time.sleep(2)'
    python3 -I "$EX/tests/mqttcheck.py" $P $Q || { echo "bus: FAIL mqtt against $judge"; exit 1; }
    PAHO=${BUSPAHO_PY:-$(py 'paho.mqtt.client as m; m.CallbackAPIVersion' paho-mqtt==2.2.0)}
    if [ -n "$PAHO" ]; then
      $PAHO "$EX/tests/mqttpaho.py" $P $Q || { echo "bus: FAIL paho-mqtt through the bus"; exit 1; }
      echo "bus: mqtt ok (judge $judge, and paho-mqtt)"
    else
      echo "bus: mqtt ok (judge $judge)"
      skip "paho (no paho-mqtt 2 and no uv)"
    fi
    stop ;;
  segments)
    ARROW=${BUSARROW_PY:-$(py pyarrow.parquet pyarrow==21.0.0)}
    if [ -n "$ARROW" ]; then
      $ARROW "$EX/tests/segcheck.py" "$BUS" || { echo "bus: FAIL segments (pyarrow)"; exit 1; }
    else
      skip "segments' pyarrow check (no pyarrow and no uv)"
    fi
    log --convert=sync
    echo "bus: segments ok" ;;
  *)
    echo "bus: no part '$part' (log, mqtt, segments)"; exit 2 ;;
  esac
done
echo "PASS: bus ($PARTS)"
