#!/usr/bin/env bash
# Falsification of scripts/hive_up.sh, hive_down.sh, hive_up_lib.py and bridge_conformance.mjs without a fleet
# (Phase I2): every refusal hive_up makes before it starts anything, and each verdict of hive_up_lib on inputs made
# to be wrong, each before its good twin. The live cases (READY, :9090 taken, the tracker down, the missions, the
# leftovers) are tests/i2_laptop_e2e.sh.
#
#   tests/hive_up_cases.sh
#
# Nothing is started: no case reaches hive_up's first stage. Refused while a bring-up is recorded
# (var/hive_up/current.env), since a resumable state would let a case run stages. Scratch files live in mktemp -d.
# Ends "HIVE_UP CASES: OK <n>/<n>" (exit 0) or "HIVE_UP CASES: FAIL <k>/<n>" (exit 1).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
UP="$ROOT/scripts/hive_up.sh"
DOWN="$ROOT/scripts/hive_down.sh"
LIB="$ROOT/scripts/hive_up_lib.py"
PY="$ROOT/src/agent/.venv/bin/python"
ARENA="$ROOT/src/agent/arena/arena.laptop.yaml"
[ -f "$ROOT/var/hive_up/current.env" ] && { echo "a bring-up is recorded (var/hive_up/current.env): scripts/hive_down.sh first"; echo "HIVE_UP CASES: FAIL (not run)"; exit 1; }
command -v node >/dev/null 2>&1 || { [ -s "$HOME/.nvm/nvm.sh" ] && source "$HOME/.nvm/nvm.sh" >/dev/null; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

n=0; passed=0
# expect LABEL RC REGEX cmd...: the command exits RC and its output matches REGEX (extended).
expect() {
  local label="$1" want="$2" reason="$3" out rc; shift 3
  n=$((n + 1))
  out="$("$@" 2>&1)"; rc=$?
  if [ "$rc" -eq "$want" ] && echo "$out" | grep -Eq -- "$reason"; then
    passed=$((passed + 1)); echo "pass  $label (exit $rc)"
    echo "$out" | grep -E -- "$reason" | head -1 | cut -c1-200 | sed 's/^/      /'
  else
    echo "FAIL  $label: wanted exit $want and /$reason/, got exit $rc:"; echo "$out" | tail -8 | sed 's/^/      /'
  fi
}
# up LABEL RC REGEX [ENV=VALUE...] -- [ARGS...]: hive_up in a clean environment plus ENV, ending HIVE: NOT READY.
up() {
  local label="$1" want="$2" reason="$3"; shift 3
  local envs=() args=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
  [ $# -gt 0 ] && shift
  args=("$@")
  expect "$label" "$want" "$reason" env -u HIVE_FLEET -u HIVE_UP_CONFIG -u HIVE_UP_IN_TMUX "${envs[@]}" bash "$UP" "${args[@]}"
}
# cfg NAME KEY=VALUE...: the laptop config with KEY replaced, as $TMP/NAME.env
cfg() {
  local f="$TMP/$1.env" kv; shift
  cp "$ROOT/config/hive_up.laptop.env" "$f"
  for kv in "$@"; do
    grep -v "^${kv%%=*}=" "$f" >"$f.t"; echo "$kv" >>"$f.t"; mv "$f.t" "$f"
  done
  echo "$f"
}

echo "== hive_up refusals (nothing is started)"
up "HIVE_FLEET unset" 2 "REFUSED: HIVE_FLEET is not set" --
up "HIVE_FLEET not a profile" 2 "HIVE_FLEET=lab is not a profile" HIVE_FLEET=lab --
up "unknown --from stage" 2 "unknown stage 'mapp'" HIVE_FLEET=laptop -- --from mapp
up "unknown argument" 2 "unknown argument '--force'" HIVE_FLEET=laptop -- --force
up "desktop without arena.desktop.yaml" 1 "arena.desktop.yaml does not exist" HIVE_FLEET=desktop HIVE_UP_IN_TMUX=1 --
up "a TODO placeholder in the config" 1 "OBS_START_LOC is a placeholder" HIVE_FLEET=laptop HIVE_UP_CONFIG="$(cfg todo OBS_START_LOC=TODO_zone)" --
up "a config value missing" 1 "sets no ROUTE" HIVE_FLEET=laptop HIVE_UP_CONFIG="$(cfg noroute ROUTE=)" --
up "a role not among the robots" 1 "gripper_01 \(a role\) is not in ROBOTS" HIVE_FLEET=laptop HIVE_UP_CONFIG="$(cfg roles 'ROBOTS="camera_01 lidar_01"')" --
up "a location the arena does not have" 1 "not a zone or route of the arena: nowhere_zone" HIVE_FLEET=laptop HIVE_UP_CONFIG="$(cfg loc OBS_START_LOC=nowhere_zone)" --
up "a place the arena does not have" 1 "not a zone or route of the arena: dock_9" HIVE_FLEET=laptop HIVE_UP_CONFIG="$(cfg place 'TRACK_PLACES="dock_9:1,1,0"')" --
up "a robot without a start mark" 1 "start_poses.ghost_01 is missing" HIVE_FLEET=laptop \
  HIVE_UP_CONFIG="$(cfg ghost 'ROBOTS="camera_01 lidar_01 ghost_01"' TRACKED=ghost_01)" --
if systemctl is-active --quiet systemd-timesyncd 2>/dev/null; then
  up "laptop with systemd-timesyncd active" 1 "systemd-timesyncd is active" HIVE_FLEET=laptop --
  echo "note  systemd-timesyncd is active: the --from case without a bring-up is not reachable (the timesyncd refusal comes first)"
else
  echo "note  systemd-timesyncd is inactive here: its refusal is the live run's case (tests/i2_laptop_e2e.sh)"
  up "--from with no bring-up to resume" 1 "there is no bring-up to resume" HIVE_FLEET=laptop -- --from camera
fi
[ -f "$ROOT/var/hive_up/current.env" ] && echo "FAIL  a refusal case left var/hive_up/current.env" && n=$((n + 1))
expect "hive_down takes no argument" 2 "usage: scripts/hive_down.sh" bash "$DOWN" now

echo "== hive_up_lib verdicts"
J() { printf '%s' "$2" >"$TMP/$1"; echo "$TMP/$1"; }
expect "start-pose of a robot without a mark" 1 "start_poses.ghost_01 is missing" "$PY" "$LIB" start-pose "$ARENA" ghost_01
expect "start-pose of gripper_01 (the laptop mark)" 0 "^0.55,0.55,0$" "$PY" "$LIB" start-pose "$ARENA" gripper_01
expect "names: one unknown" 1 "not a zone or route of the arena: nope" "$PY" "$LIB" names "$ARENA" dropoff_zone nope
expect "names: zones and a route" 0 "zones and routes known" "$PY" "$LIB" names "$ARENA" dropoff_zone pickup_zone pickup_corridor
MAPOK='{"available":true,"known_fraction":0.505,"provenance":{"source":"map_area","robot_id":"lidar_01","attempt_id":"a1","coverage":0.5,"evidence":"emulated"}}'
expect "map: known_fraction 0.02 off coverage" 1 "differs from coverage 0.5000 by more than 0.01" \
  "$PY" "$LIB" map "$(J m1 "${MAPOK/0.505/0.52}")" laptop lidar_01
expect "map: simulated evidence" 1 "evidence 'simulated', not emulated" "$PY" "$LIB" map "$(J m2 "${MAPOK/emulated/simulated}")" laptop lidar_01
expect "map: another robot's record" 1 "robot 'lidar_01', not lidar_02" "$PY" "$LIB" map "$(J m3 "$MAPOK")" laptop lidar_02
expect "map: no record" 1 "available false" "$PY" "$LIB" map "$(J m4 '{"available":false}')" laptop lidar_01
expect "map: on the desktop, emulated is wrong" 1 "not real \(profile desktop\)" "$PY" "$LIB" map "$(J m5 "$MAPOK")" desktop lidar_01
expect "map: the record, 0.005 off" 0 "map record: source map_area" "$PY" "$LIB" map "$(J m6 "$MAPOK")" laptop lidar_01
health_json() {  # READY BRIDGE_USED BRIDGE_CONNECTED FLEET_KIND
  printf '{"ok":true,"ready":%s,"missing":%s,"gateway":{"kind":"hive_agent","connected":true,"fleet":{"kind":"%s","evidence":"emulated"}},"bridge":{"used":%s,"connected":%s}}' \
    "$1" "$([ "$1" = true ] && echo '[]' || echo '["planner"]')" "$4" "$2" "$3"
}
HOK="$(health_json true true true hive_agent)"
expect "health: not ready" 1 "FAIL exec health ready: missing \['planner'\]" "$PY" "$LIB" health "$(J h1 "$(health_json false true true hive_agent)")" laptop
expect "health: bridge not used" 1 "FAIL bridge connected" "$PY" "$LIB" health "$(J h2 "$(health_json true false true hive_agent)")" laptop
expect "health: bridge down" 1 "FAIL bridge connected" "$PY" "$LIB" health "$(J h3 "$(health_json true true false hive_agent)")" laptop
expect "health: the fake fleet (not hive_agent)" 1 "FAIL fleet evidence: gateway.fleet evidence simulated" \
  "$PY" "$LIB" health "$(J h4 "$(health_json true true true fake_fleet)")" laptop
expect "health: emulated on the desktop" 1 "FAIL fleet evidence: gateway.fleet evidence emulated, profile desktop wants real" \
  "$PY" "$LIB" health "$(J h5 "$HOK")" desktop
expect "health: all of it" 0 "PASS fleet evidence: gateway.fleet evidence emulated" "$PY" "$LIB" health "$(J h6 "$HOK")" laptop
SOK='{"robots":{"camera_01":{"available":true},"lidar_01":{"available":true},"gripper_01":{"available":true}}}'
expect "status: one unavailable, its reason" 1 "FAIL gripper_01: unavailable: estop_latched" \
  "$PY" "$LIB" status "$(J s1 '{"robots":{"camera_01":{"available":true},"lidar_01":{"available":true},"gripper_01":{"available":false,"health":"estop_latched"}}}')" camera_01 lidar_01 gripper_01
expect "status: one missing" 1 "FAIL gripper_01: not in fleet_control status" \
  "$PY" "$LIB" status "$(J s2 '{"robots":{"camera_01":{"available":true},"lidar_01":{"available":true}}}')" camera_01 lidar_01 gripper_01
expect "status: every robot available" 0 "PASS gripper_01: available" "$PY" "$LIB" status "$(J s3 "$SOK")" camera_01 lidar_01 gripper_01
mkdir -p "$TMP/root/runs/teach"; : >"$TMP/root/runs/teach/f.png"; : >"$TMP/root/runs/teach/a.png"
cat >"$TMP/a_nofloor.yaml" <<'EOF'
teach:
  areas:
    work_area: {camera_01: {profile: laptop, image: {path: runs/teach/a.png}, taught_at: t1}}
EOF
cat >"$TMP/a_other.yaml" <<'EOF'
teach:
  floors: {camera_01: {profile: desktop, image: {path: runs/teach/f.png}, taught_at: t0}}
  areas:
    work_area: {camera_01: {profile: laptop, image: {path: runs/teach/a.png}, taught_at: t1}}
EOF
cat >"$TMP/a_ok.yaml" <<'EOF'
teach:
  floors: {camera_01: {profile: laptop, image: {path: runs/teach/f.png}, taught_at: t0}}
  areas:
    work_area: {camera_01: {profile: laptop, image: {path: runs/teach/a.png}, taught_at: t1}}
EOF
expect "camera-teach: no floor" 1 "MISSING teach.floors.camera_01" "$PY" "$LIB" camera-teach "$TMP/a_nofloor.yaml" "$TMP/root" camera_01 laptop work_area
expect "camera-teach: an area not taught" 1 "MISSING teach.areas.pickup_zone.camera_01" "$PY" "$LIB" camera-teach "$TMP/a_ok.yaml" "$TMP/root" camera_01 laptop work_area pickup_zone
expect "camera-teach: the floor of another profile" 1 "BAD     teach.floors.camera_01 \(taught t0\): profile 'desktop', not laptop" \
  "$PY" "$LIB" camera-teach "$TMP/a_other.yaml" "$TMP/root" camera_01 laptop work_area
expect "camera-teach: an image gone" 1 "its image 'runs/teach/f.png' is not in" "$PY" "$LIB" camera-teach "$TMP/a_ok.yaml" "$TMP/nowhere" camera_01 laptop work_area
expect "camera-teach: floor and area" 0 "ok      teach.areas.work_area.camera_01 \(taught t1\)" "$PY" "$LIB" camera-teach "$TMP/a_ok.yaml" "$TMP/root" camera_01 laptop work_area
expect "camera-teach of the laptop arena as committed (no floor teach)" 1 "MISSING teach.floors.camera_01" \
  "$PY" "$LIB" camera-teach "$ARENA" "$ROOT/src/agent" camera_01 laptop pickup_zone work_area
# watch-pose fixtures (tests/fixtures/watch_pose): saved observer maps of the laptop arena, each with the
# observer_place.py document ranked on it. i2: the I2 run whose best pose (2.5, 1.7) refused teach route 299/300
# (post_1's edge inside the band); a11_edge_near: an A11 map whose best is clear at its own spot only;
# a10_sparse: an A10 map with gaps in its walls (no pose clear).
WP="$ROOT/tests/fixtures/watch_pose"
AG="$ROOT/src/agent"
"$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); d["best"]["pose"]=[0.5,1.6]; print(json.dumps(d))' "$WP/i2/place.json" >"$TMP/wp_moved.json"
expect "watch-pose: no best pose" 1 "observer_place found no best pose" "$PY" "$LIB" watch-pose "$AG" "$(J p1 '{"best":null}')" "$WP/i2/observer_map"
expect "watch-pose: not an observer_place document" 2 "not an observer_place document" \
  "$PY" "$LIB" watch-pose "$AG" "$(J p2 '{"best":{"zone":"lidar_post","pose":[0.4,1.5,0]}}')" "$WP/i2/observer_map"
expect "watch-pose: a map that is not the one ranked" 1 "is not the map observer_place ranked" \
  "$PY" "$LIB" watch-pose "$AG" "$WP/i2/place.json" "$WP/a11_edge_near/observer_map"
expect "watch-pose: a best pose its own ranking does not put first" 1 "is not observer_place's best, work_area \(0.5, 1.6\)" \
  "$PY" "$LIB" watch-pose "$AG" "$TMP/wp_moved.json" "$WP/i2/observer_map"
expect "watch-pose: no pose clear of edges (a10_sparse)" 1 "none of the 157 poses that see both ends" \
  "$PY" "$LIB" watch-pose "$AG" "$WP/a10_sparse/place.json" "$WP/a10_sparse/observer_map"
expect "watch-pose: the I2 best (2.5, 1.7) skipped for post_1's edge" 0 "^skipped work_area \(2.5, 1.7\), rank 1 of 37" \
  "$PY" "$LIB" watch-pose "$AG" "$WP/i2/place.json" "$WP/i2/observer_map"
expect "watch-pose: the I2 map's clear pose (last line)" 0 "^work_area 2.4 1.4$" \
  "$PY" "$LIB" watch-pose "$AG" "$WP/i2/place.json" "$WP/i2/observer_map"
expect "watch-pose: clear at its own spot only, said so (a11_edge_near)" 0 "clear at its own spot only .*teach route may refuse" \
  "$PY" "$LIB" watch-pose "$AG" "$WP/a11_edge_near/place.json" "$WP/a11_edge_near/observer_map"
expect "watch-pose: a11_edge_near's pose (last line)" 0 "^work_area 2.4 1.6$" \
  "$PY" "$LIB" watch-pose "$AG" "$WP/a11_edge_near/place.json" "$WP/a11_edge_near/observer_map"
expect "caps: an unknown car" 1 "ghost_01" "$PY" "$LIB" caps "$ROOT/src/agent" ghost_01 laptop
expect "caps: lidar_01 on the laptop" 0 "^[0-9.]+$" "$PY" "$LIB" caps "$ROOT/src/agent" lidar_01 laptop
expect "hive_up_lib: a profile that is not one" 2 "is not laptop or desktop" "$PY" "$LIB" health "$(J h7 "$HOK")" lab

echo "== bridge_conformance.mjs"
expect "no arguments" 2 "usage: bridge_conformance.mjs" node "$ROOT/scripts/bridge_conformance.mjs"
expect "no bridge on the port" 1 "BRIDGE ROUND TRIP: FAIL" \
  env HIVE_BRIDGE_URL=ws://127.0.0.1:8799 node "$ROOT/scripts/bridge_conformance.mjs" --robot camera_01 --run r1 --timeout-ms 4000

if [ "$passed" -eq "$n" ]; then echo "HIVE_UP CASES: OK $passed/$n"; exit 0; fi
echo "HIVE_UP CASES: FAIL $((n - passed))/$n"; exit 1
