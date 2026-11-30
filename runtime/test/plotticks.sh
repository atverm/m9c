#!/bin/sh
# plotticks.sh -- Plot's ticks held to an oracle that reads only the SVG
# (tools/plotticks/ticks.py, the airgradient project's, see ORIGIN.md
# there).  plotticks.m9 draws the figures:
#   - Chart over six short windows (90 s to 3 days): clock ticks in UTC,
#     5 to 16 of them, each at its time's place within 0.15 px, one step
#     of the list, no multiple of it missing (`clock');
#   - Render log-log over 2.4 decades, under one decade, a span where 1
#     to 9 give fewer than two ticks, and 5 decades: the 1-2-5, 1..9,
#     round-step and decade rules, labels on one log scale, no gridline
#     outside the axes, every vertex on the labels' scale within 0.2 px
#     (`log');
#   - Render log-log of a single point, an axis of no width: answered
#     within 20 s (it hung until 2026-11-30, NiceStep (0));
#   - Chart on a local clock (SetZone) over six windows, the offsets
#     and the judgement from Python's tz database (`tzparam',
#     `clockzone').
# A control for each mode: a figure with one label taken out, or a UTC
# chart judged as Amsterdam's, must FAIL, or the oracle is blind and
# the gate says so.
set -e
cd "$(dirname "$0")"

REPO=$(cd ../.. && pwd)
. ./lib/freshm9c.sh   # M9C: built from runtime/gen, or the caller's $M9C
command -v python3 >/dev/null 2>&1 || { echo "SKIP: plotticks (no python3)"; exit 0; }

OUT=$(mktemp -d "${TMPDIR:-/tmp}/m9plotticks.XXXXXX")
trap 'rm -rf "$OUT"' EXIT INT TERM
export M9RUNTIME="$REPO/runtime"
export M9LIBRARY="${M9LIBRARY_OVERRIDE:-$REPO/corpus}"   # Sabotage.m9 hands a broken copy
# built in OUT: --make leaves its headers and objects where it runs
cp plotticks.m9 "$OUT/"
( cd "$OUT" && "$M9C" --make -o plotticks plotticks.m9 >/dev/null ) ||
  { echo "FAIL: plotticks.m9 does not build"; exit 1; }
mkdir "$OUT/fig"
timeout 20 "$OUT/plotticks" "$OUT/fig" ||
  { echo "FAIL: plotticks did not answer in 20 s (a log axis of no width hangs?)"; exit 1; }
grep -q '<svg' "$OUT/fig/one.svg" ||
  { echo "FAIL: the single-point log figure is no SVG"; exit 1; }
# a single point: no coordinate divides by a range of no width
for f in one onelin; do
  if grep -q -i -E '(^|[^a-z])(nan|inf)([^a-z]|$)' "$OUT/fig/$f.svg"; then
    echo "FAIL: the single-point figure $f.svg holds NaN or Inf"; exit 1
  fi
done

ORACLE="$REPO/tools/plotticks/ticks.py"
bad=0; n=0
judge () {   # judge WHAT ARGS... : one oracle verdict, counted
  r=$(python3 -I "$ORACLE" "$@")
  n=$((n+1))
  case $r in
    ok*) echo "plotticks: $(basename "$2") ${r#ok }" ;;
    *) echo "FAIL: plotticks $1 $(basename "$2"): ${r#FAIL }"; bad=$((bad+1)) ;;
  esac
}
while read -r name from to; do
  judge clock "$OUT/fig/clock-$name.svg" "$from" "$to"
done < "$OUT/fig/clock.txt"
while read -r name t0 t1; do
  judge log "$OUT/fig/log-$name.svg" "$OUT/fig/log-$name.json" "$t0" "$t1"
done < "$OUT/fig/log.txt"
judge log "$OUT/fig/one.svg" "$OUT/fig/one.json" 1 100
[ "$n" -eq 11 ] || { echo "FAIL: plotticks judged $n figures, want 11"; exit 1; }

# the y side, which the oracle holds only label to label: our own judge
# (tools/plotticks/yscale.py) puts every vertex on the y labels' scale
YS="$REPO/tools/plotticks/yscale.py"
ny=0
for name in $(cut -d' ' -f1 "$OUT/fig/log.txt") one; do
  case $name in
    one) f="$OUT/fig/one"; t0=1; t1=100 ;;
    *) f="$OUT/fig/log-$name"
       read -r _ t0 t1 <<EOF2
$(grep "^$name " "$OUT/fig/log.txt")
EOF2
       ;;
  esac
  r=$(python3 -I "$YS" "$f.svg" "$f.json" "$t0" "$t1" 2>&1) || :
  ny=$((ny+1))
  case $r in
    ok*) echo "plotticks: $name ${r#ok }" ;;
    *) echo "FAIL: plotticks y axis $name: ${r#FAIL }"; bad=$((bad+1)) ;;
  esac
done
[ "$ny" -eq 5 ] || { echo "FAIL: plotticks judged $ny y axes, want 5"; bad=$((bad+1)); }

# the oracle takes a midnight labelled 00:00 for a clock time; Plot
# labels it with the date (the 2-day window holds 30 Nov and 1 Dec)
for day in '30 Nov' '1 Dec'; do
  grep -q "class=\"cv-tick\"[^>]*text-anchor=\"middle\">$day<" "$OUT/fig/clock-2d.svg" ||
    { echo "FAIL: plotticks: the 2-day chart's midnight is not labelled $day"; bad=$((bad+1)); }
done
grep -q '>00:00<' "$OUT/fig/clock-2d.svg" &&
  { echo "FAIL: plotticks: a midnight is labelled 00:00"; bad=$((bad+1)); }
echo "plotticks: the 2-day chart labels its midnights with the date"

# the controls: one label taken out of a figure the oracle passed
python3 -I - "$OUT/fig" <<'PY'
import re, sys
d = sys.argv[1]
s = open(d + "/clock-1h.svg").read()
ticks = list(re.finditer(r'<text [^>]*class="cv-tick"[^>]*text-anchor="middle"[^>]*>[^<]*</text>', s))
labels = list(re.finditer(r'<text [^>]*text-anchor="middle">[0-9.]+</text>', open(d + "/log-2dec.svg").read()))
if len(ticks) < 4 or len(labels) < 2:
    sys.exit("too few labels to cut for a control")
open(d + "/cut-clock.svg", "w").write(s[:ticks[3].start()] + s[ticks[3].end():])
s = open(d + "/log-2dec.svg").read()
open(d + "/cut-log.svg", "w").write(s[:labels[1].start()] + s[labels[1].end():])
PY
[ -f "$OUT/fig/cut-log.svg" ] || { echo "FAIL: plotticks: no controls could be cut"; exit 1; }
grep '^1h ' "$OUT/fig/clock.txt" > "$OUT/fig/c1"
read -r name from to < "$OUT/fig/c1"
case $(python3 -I "$ORACLE" clock "$OUT/fig/cut-clock.svg" "$from" "$to") in
  FAIL*) echo "plotticks: the clock control (a label cut) fails, as it must" ;;
  *) echo "FAIL: plotticks: the oracle passed a clock axis with a label cut -- it is blind"; bad=$((bad+1)) ;;
esac
case $(python3 -I "$ORACLE" log "$OUT/fig/cut-log.svg" "$OUT/fig/log-2dec.json" 1 256) in
  FAIL*) echo "plotticks: the log control (a label cut) fails, as it must" ;;
  *) echo "FAIL: plotticks: the oracle passed a log axis with a label cut -- it is blind"; bad=$((bad+1)) ;;
esac
# the y control: every y label 3 px lower, still one scale among them
sed -E 's/<text x="([0-9.]+)" y="([0-9.]+)" font-size="11" fill="#444" text-anchor="end">/<text x="\1" y="\2+3" font-size="11" fill="#444" text-anchor="end">/' \
  "$OUT/fig/log-2dec.svg" | python3 -I -c '
import re, sys
s = sys.stdin.read()
print(re.sub(r"y=\"([0-9.]+)\+3\"", lambda m: "y=\"%.1f\"" % (float(m[1]) + 3), s), end="")' > "$OUT/fig/shift-y.svg"
case $(python3 -I "$YS" "$OUT/fig/shift-y.svg" "$OUT/fig/log-2dec.json" 1 256) in
  FAIL*) echo "plotticks: the y control (every y label 3 px off) fails, as it must" ;;
  *) echo "FAIL: plotticks: yscale.py passed y labels 3 px off -- it is blind"; bad=$((bad+1)) ;;
esac

# SetZone: a chart on a local clock.  The oracle asks Python's tz
# database (zoneinfo) for the window's offsets (tzparam), the driver
# hands them to SetZone, and the oracle judges the ticks against the
# same database (clockzone): exactly the times whose local clock is a
# whole step, so a repeated hour is labelled twice.  The windows: both
# 2026 changes in Amsterdam, 2 and 20 days over the autumn one, India's
# half-hour offset, and New York with no change.
nz=0
if python3 -I -c "import zoneinfo; zoneinfo.ZoneInfo('Europe/Amsterdam')" 2>/dev/null; then
  while read -r name from to zone; do
    tz=$(python3 -I "$ORACLE" tzparam "$zone" "$from" "$to")
    "$OUT/plotticks" zone "$OUT/fig" "$name" "$from" "$to" "$tz" ||
      { echo "FAIL: plotticks zone $name did not draw"; bad=$((bad+1)); continue; }
    r=$(python3 -I "$ORACLE" clockzone "$OUT/fig/clock-$name.svg" "$from" "$to" "$zone")
    nz=$((nz+1))
    case $r in
      ok*) echo "plotticks: zone $name ${r#ok }" ;;
      *) echo "FAIL: plotticks zone $name: ${r#FAIL }"; bad=$((bad+1)) ;;
    esac
  done <<'ZONES'
spring 1774738800 1774753200 Europe/Amsterdam
autumn 1792879200 1792900800 Europe/Amsterdam
autumn2d 1792821600 1792994400 Europe/Amsterdam
autumn20d 1792022400 1793750400 Europe/Amsterdam
kolkata 1782864600 1782879000 Asia/Kolkata
newyork 1783166400 1783170000 America/New_York
ZONES
  [ "$nz" -eq 6 ] || { echo "FAIL: plotticks judged $nz zone charts, want 6"; bad=$((bad+1)); }
  # the control: the autumn window drawn in UTC is not the Amsterdam clock
  "$OUT/plotticks" zone "$OUT/fig" utc 1792879200 1792900800 0
  case $(python3 -I "$ORACLE" clockzone "$OUT/fig/clock-utc.svg" 1792879200 1792900800 Europe/Amsterdam) in
    FAIL*) echo "plotticks: the zone control (UTC judged as Amsterdam) fails, as it must" ;;
    *) echo "FAIL: plotticks: the oracle passed a UTC chart as Amsterdam's clock -- it is blind"; bad=$((bad+1)) ;;
  esac
elif [ -n "${CI:-}" ]; then
  echo "FAIL: plotticks: Python has no tz database here (zoneinfo), and CI must judge SetZone"; bad=$((bad+1))
else
  echo "plotticks: SKIP the SetZone charts -- Python has no tz database here (zoneinfo)"
fi

[ "$bad" -eq 0 ] || { echo "plotticks: $bad FAIL"; exit 1; }
echo "plotticks: $n figures and $nz zone charts held to the oracle, $ny y axes to yscale.py, 4 controls refused, the single point answered"
