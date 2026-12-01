#!/usr/bin/env bash
# Live check of the rosbridge action-client race (Phase I1, step 2, test 2), against a running
# `src/agent/scripts/fleet_up.sh --conformance` (laptop: emulated cars, not hardware).
#
#   tests/rosbridge/live_pairs.sh fresh stock|overlay K   K rounds. Each round starts its own rosbridge (launch
#                                                         namespace i1_live, ws://127.0.0.1:9095, the Hive domain) from
#                                                         the chosen rosbridge_library, sends one pair of goals at once
#                                                         through it and stops it.
#   tests/rosbridge/live_pairs.sh warm K                  K pairs, one connection, through the fleet's own :9090.
#
# A pair: two conformance_hold succeed goals sent at once to the camera car and the lidar car (src/agent's
# scripts/a1_checks.py roles), by tests/rosbridge/pairs.mjs, i.e. @corebrum/core's rosbridge transport (the one Hive's
# bridge sends goals with). Fresh rounds, because the race is a first-use one: a rosbridge process imports an action's
# type support once, on its first goal of that type (tests/rosbridge/test_stress_action_clients.py), and the field
# failures were the first goals of a freshly started fleet. A warm rosbridge can only race on its first pair.
# stock = /opt/ros's rosbridge_library with hive_interfaces from $HIVE_WS/install on its own (not the workspace's
# setup.bash, which carries the overlay); overlay = $HIVE_WS/install/setup.bash, as fleet_up.sh starts :9090. The
# imported rosbridge_library is printed and checked against the choice before any round.
# Each round's rosbridge log is searched for the TypeError ("is not an instance of 'capsule'").
# Ported from hive-agent's first A12 attempt (branch a12-rosbridge-pin, f1a6fc1, rosbridge/live_pairs.sh).
# Output in var/runs/live_pairs/<stamp>_<mode>/ (ignored). Ends "LIVE <mode>: <n> of K pairs failed" and exits 0 only
# when none failed; 1 on a failed pair or a refusal, 2 on a usage error.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd -P)"
AGENT="$ROOT/src/agent"
export HIVE_WS="$ROOT"
# shellcheck source=/dev/null
source "$AGENT/scripts/pins.sh"   # HIVE_DOMAIN_ID

usage() { echo "usage: tests/rosbridge/live_pairs.sh fresh stock|overlay K | warm K" >&2; exit 2; }
MODE="${1:-}"
case "$MODE" in
  fresh) WHICH="${2:-}"; K="${3:-}"; [ "$WHICH" = stock ] || [ "$WHICH" = overlay ] || usage ;;
  warm) WHICH=fleet; K="${2:-}" ;;
  *) usage ;;
esac
[[ "$K" =~ ^[1-9][0-9]*$ ]] || usage

PORT=9095
FLEET_PORT=9090
LABEL="$MODE${WHICH:+_$WHICH}"
OUT="$ROOT/var/runs/live_pairs/$(date +%Y%m%dT%H%M%S)_$LABEL"
mkdir -p "$OUT"
PY="$AGENT/.venv/bin/python"
PAIRS="$HERE/pairs.mjs"
say() { echo "[live] $*"; }
refuse() { say "REFUSED - $*"; echo "LIVE $LABEL: FAIL"; exit 1; }
port_listening() { ss -ltn 2>/dev/null | grep -qE "[:.]$1[[:space:]]"; }

# --- the Hive domain, loopback Cyclone, and the chosen rosbridge_library ----------------------------------------------
# shellcheck source=/dev/null
source "$AGENT/scripts/ros_local_env.sh"
export ROS_DOMAIN_ID="$HIVE_DOMAIN_ID"
case "$WHICH" in
  stock)
    want="/opt/ros/jazzy/lib/python3.12/site-packages/rosbridge_library"
    iface="$HIVE_WS/install/hive_interfaces/share/hive_interfaces/local_setup.bash"
    [ -f "$iface" ] || refuse "no $iface (src/agent/scripts/build_ws.sh)"
    set +u
    # shellcheck source=/dev/null
    source "$iface"; set -u ;;
  overlay)
    want="$HIVE_WS/install/rosbridge_library/lib/python3.12/site-packages/rosbridge_library"
    [ -f "$HIVE_WS/install/rosbridge_library/hive_overlay.json" ] || refuse "no overlay stamp: run scripts/rosbridge_build.sh"
    set +u; source "$HIVE_WS/install/setup.bash"; set -u ;;
  fleet)
    want=""
    set +u; source "$HIVE_WS/install/setup.bash"; set -u ;;
esac
command -v node >/dev/null 2>&1 || { [ -s "$HOME/.nvm/nvm.sh" ] && source "$HOME/.nvm/nvm.sh" >/dev/null; }
command -v node >/dev/null 2>&1 || refuse "node not found"
if [ -n "$want" ]; then
  lib="$(python3 -c 'import os, rosbridge_library as m; print(os.path.dirname(m.__file__))' 2>/dev/null)"
  say "rosbridge_library: ${lib:-<import failed>}"
  [ "$lib" = "$want" ] || refuse "$WHICH wanted $want, python3 imports '${lib:-nothing}'"
fi

# --- the fleet: up, in conformance, answering one pair on :9090 (the positive control) --------------------------------
"$PY" "$AGENT/scripts/a1_checks.py" roles >"$OUT/roles.txt" 2>&1 || refuse "a1_checks.py roles: $(tail -1 "$OUT/roles.txt")"
role() { sed -n "s/^role $1 \([a-z0-9_]*\)$/\1/p" "$OUT/roles.txt"; }
CAM="$(role camera)"; LIDAR="$(role lidar)"
[ -n "$CAM" ] && [ -n "$LIDAR" ] || refuse "camera and lidar roles not resolved"
export CHECK_ROBOTS="$CAM,$LIDAR"
port_listening "$FLEET_PORT" || refuse "nothing listens on :$FLEET_PORT: run src/agent/scripts/fleet_up.sh --conformance first"
if [ "$MODE" = fresh ]; then
  port_listening "$PORT" && refuse "port $PORT already listens"
  ROSBRIDGE_URL="ws://127.0.0.1:$FLEET_PORT" timeout -k 5 120 node "$PAIRS" 1 \
    --json "$OUT/control.json" >"$OUT/control.out" 2>&1 \
    || refuse "the positive control (one pair on :$FLEET_PORT) failed: is the fleet up with --conformance? $(grep -m1 -A1 '^FAIL' "$OUT/control.out" | tail -1 | cut -c1-300)"
  say "positive control: one pair on :$FLEET_PORT succeeded"
fi

ROUND_PGID=""
stop_round() {
  [ -n "$ROUND_PGID" ] || return 0
  local sig
  for sig in INT TERM KILL; do
    kill -0 -- "-$ROUND_PGID" 2>/dev/null || break
    kill "-$sig" -- "-$ROUND_PGID" 2>/dev/null || true
    for _ in $(seq 1 40); do kill -0 -- "-$ROUND_PGID" 2>/dev/null || break; sleep 0.25; done
  done
  ROUND_PGID=""
  for _ in $(seq 1 40); do port_listening "$PORT" || return 0; sleep 0.25; done
}
trap stop_round EXIT

failed=0; capsule_rounds=0; broken=0
t0=$(date +%s)
if [ "$MODE" = warm ]; then
  say "warm: $K pairs through ws://127.0.0.1:$FLEET_PORT, one connection (log $OUT/warm.out)"
  ROSBRIDGE_URL="ws://127.0.0.1:$FLEET_PORT" timeout -k 5 $((60 + 40 * K)) node "$PAIRS" "$K" \
    --json "$OUT/warm.json" >"$OUT/warm.out" 2>&1
  failed="$(sed -n 's/^PAIRS: \([0-9]*\) of .*/\1/p' "$OUT/warm.out")"
  [ -n "$failed" ] || { say "no PAIRS line: $(tail -3 "$OUT/warm.out" | tr '\n' ' ')"; failed=$K; broken=1; }
else
  say "fresh: $K rounds, each its own rosbridge on :$PORT from $WHICH (logs $OUT/round_<n>.*)"
  for i in $(seq 1 "$K"); do
    log="$OUT/round_$i.rosbridge.log"
    setsid ros2 launch rosbridge_server rosbridge_websocket_launch.xml "port:=$PORT" address:=127.0.0.1 \
      namespace:=i1_live >"$log" 2>&1 &
    ROUND_PGID=$!
    up=0
    for _ in $(seq 1 80); do port_listening "$PORT" && { up=1; break; }; sleep 0.25; done
    if [ "$up" -ne 1 ]; then
      say "round $i: the rosbridge did not listen on :$PORT within 20 s: $(tail -2 "$log" | tr '\n' ' ')"
      broken=1; failed=$((failed + 1)); stop_round; break
    fi
    ROSBRIDGE_URL="ws://127.0.0.1:$PORT" timeout -k 5 120 node "$PAIRS" 1 \
      --json "$OUT/round_$i.json" >"$OUT/round_$i.out" 2>&1
    rc=$?
    stop_round
    cap="$(grep -c "is not an instance of 'capsule'" "$log")"
    [ "$cap" -gt 0 ] && capsule_rounds=$((capsule_rounds + 1))
    if [ "$rc" -ne 0 ]; then
      failed=$((failed + 1))
      say "round $i: FAILED (pairs.mjs rc $rc, capsule TypeErrors in the rosbridge log: $cap)"
      grep -m2 "send_action_goal" "$log" | cut -c1-240 | sed 's/^/        /'
    fi
    if [ $((i % 20)) -eq 0 ]; then say "round $i: $failed failed so far ($(( $(date +%s) - t0 )) s)"; fi
  done
fi
secs=$(( $(date +%s) - t0 ))

{
  echo "mode $MODE  rosbridge_library $WHICH${want:+ ($want)}  K $K  robots $CAM + $LIDAR  elapsed ${secs} s"
  [ "$MODE" = fresh ] && echo "rounds whose rosbridge log has the capsule TypeError: $capsule_rounds"
  echo "failed pairs: $failed of $K"
} | tee "$OUT/summary.txt"
if [ "$broken" -ne 0 ]; then echo "LIVE $LABEL: FAIL (the run broke off; see $OUT)"; exit 1; fi
if [ "$failed" -ne 0 ]; then echo "LIVE $LABEL: $failed of $K pairs failed"; exit 1; fi
echo "LIVE $LABEL: 0 of $K pairs failed"
