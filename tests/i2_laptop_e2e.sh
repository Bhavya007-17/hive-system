#!/usr/bin/env bash
# I2 laptop end to end (self-check a-c) on emulated cars. One run:
#
#   a1  bad case: :9090 already taken (a listener of ours): hive_up says NOT READY at fleet, with the pid; hive_down
#   a2  hive_up from nothing: every stage runs; it stops NOT READY at camera (the laptop arena has no floor teach),
#       with the teach commands, and the ready checks all PASS
#   b0  the Map tab right after the map stage: EMULATED, known % (tests/i2_browser.py map), and the record judged
#   a3  the operator's floor teach (here the harness plays the operator, as A11 did: yellow marks placed in the
#       emulator at typed arena x,y, teach floor, the marks removed)
#   a4  hive_up --from camera: HIVE: READY
#   b   the four missions in the browser (Baseline, Approve clicks, Export run), each judged by hive-agent's judge:
#       "check the corridor" (a4_checks judge-route clear), "take a picture of the work area" (judge-image),
#       "find the red block" (judge-inspect seen red_block_1 at pickup_zone), "pick up the red block"
#       (a11_checks exec-pick: held, the possession record)
#   a5  bad case: the tracker down (src/agent track_down.sh): hive_up --from ready says NOT READY with that reason
#   c   hive_down: HIVE: DOWN, then an independent ps: nothing of the chain, no port of it
#
# The harness reads the emulator only to place and remove floor marks (the operator's act); hive_up and hive_down
# never do. It needs systemd-timesyncd stopped first (the operator's sudo, see docs/RUNBOOK.md) and nothing of the
# chain up. Evidence: var/i2_e2e/<utc>/. Last line: I2 LAPTOP E2E: PASS or FAIL (with each failed part).
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"

AGENT="$HS_ROOT/src/agent"
AS="$AGENT/scripts"
PY="$AGENT/.venv/bin/python"
BPY="${HIVE_CAPTURE_PY:-$HOME/.venvs/hive-capture/bin/python}"
UP="$HS_ROOT/scripts/hive_up.sh"
DOWN="$HS_ROOT/scripts/hive_down.sh"
OUT="$HS_ROOT/var/i2_e2e/$(date -u +%Y%m%dT%H%M%SZ)"
CAMERA=camera_01
OBSERVER=lidar_01
TRACKED=gripper_01
# the floor marks, left to right in camera_01's image (A11's, src/agent/scripts/a11_selfcheck.sh)
MARKS=("2.6,2.75" "3.2,2.85" "3.7,2.6" "3.8,2.25" "2.9,2.3" "3.5,2.05" "3.1,2.0")
PAT='hive_agent|hive-agent|nav2|slam_toolbox|rosbridge|emulator|car_stack|car_bridge|cmd_guard|peer_local|track_up|nav_up|fleet_up|supervisor|controller_server|bt_navigator|map_saver|vite|hive_exec|bridge/server\.mjs|npm run hive|hive_run\.sh|scripts/hive\.mjs'
export HIVE_FLEET=laptop
# the operator's laptop shell, as A11's a11_selfcheck.sh had it: ROS from ros_local_env.sh (emu_ctl.py needs rclpy),
# this workspace, node from nvm (teach floor's snapshot goes through the camera's AgenticROS client). The browser's
# own venv runs without ROS's PYTHONPATH.
# shellcheck source=/dev/null
source "$AS/ros_local_env.sh"
set +u
# shellcheck source=/dev/null
source "$HS_ROOT/install/setup.bash"
# shellcheck source=/dev/null
command -v node >/dev/null 2>&1 || { [ -s "$HOME/.nvm/nvm.sh" ] && source "$HOME/.nvm/nvm.sh" >/dev/null; }
set -u

mkdir -p "$OUT"
exec > >(tee -a "$OUT/e2e.log") 2>&1
declare -A RES
ORDER=()
say() { echo "[i2_e2e] $*"; }
result() { RES[$1]=$2; ORDER+=("$1"); say "$1: $2${3:+ ($3)}"; }
port_open() { ss -ltnH "( sport = :$1 )" 2>/dev/null | grep -q .; }
last_line() { tail -1 "$1" | tr -d '\r'; }
up() {  # tag args...: hive_up (no LLM key: the Baseline planner only), its whole output kept in OUT/<tag>_up.txt
  local tag=$1; shift
  echo "\$ HIVE_FLEET=laptop HIVE_AGENT_LLM_API_KEY= scripts/hive_up.sh $*"
  HIVE_AGENT_LLM_API_KEY='' timeout 3000 bash "$UP" "$@" </dev/null 2>&1 | tee "$OUT/${tag}_up.txt" | cut -c1-260
  return "${PIPESTATUS[0]}"
}
down() {  # tag
  echo "\$ scripts/hive_down.sh"
  timeout 600 bash "$DOWN" </dev/null 2>&1 | tee "$OUT/$1_down.txt" | cut -c1-260
  return "${PIPESTATUS[0]}"
}
emu() { (cd "$AGENT" && "$PY" "$AS/emu_ctl.py" "$@" 2>&1 | tail -1); }
teach() { (cd "$AGENT" && "$AS/hive-agent" teach "$@" </dev/null 2>&1); }
block_json() {  # id label color x y (A11's)
  echo "{\"id\": \"$1\", \"label\": \"$2\", \"color\": \"$3\", \"center\": [$4, $5], \"yaw\": 0.0, \"size_m\": 0.05, \"mass_kg\": 0.10}"
}
finish() {
  local f=0 k
  say "===== summary (evidence $OUT)"
  for k in "${ORDER[@]}"; do echo "    $k: ${RES[$k]}"; [ "${RES[$k]}" = PASS ] || f=1; done
  if [ $f -eq 0 ]; then echo "I2 LAPTOP E2E: PASS"; exit 0; fi
  echo "I2 LAPTOP E2E: FAIL"; exit 1
}
abort() {  # why: take down what is up, then the summary
  result "$1" FAIL "$2"
  say "aborting: scripts/hive_down.sh"
  down abort
  finish
}

# ------------------------------------------------------------------------------------------------ preconditions
say "evidence: $OUT"
[ -f "$HS_ROOT/var/hive_up/current.env" ] && { say "a bring-up is recorded (var/hive_up/current.env): scripts/hive_down.sh first"; exit 2; }
for p in 5173 8787 8788 8790 9090; do port_open "$p" && { say ":$p is already listening: not ours to touch"; exit 2; }; done
systemctl is-active --quiet systemd-timesyncd && { say "systemd-timesyncd is active: stop it first (the operator: sudo systemctl stop systemd-timesyncd)"; exit 2; }
[ -x "$BPY" ] || { say "no Playwright python at $BPY"; exit 2; }
say "src/agent $(git -C "$AGENT" rev-parse --short HEAD), src/hive $(git -C "$HS_ROOT/src/hive" rev-parse --short HEAD), hive-system $(git -C "$HS_ROOT" rev-parse --short HEAD)"

# ----------------------------------------------------------------------------------------- a1. bad: :9090 taken
say "===== a1 (bad case first): :9090 already taken"
python3 -m http.server 9090 --bind 127.0.0.1 >/dev/null 2>&1 &
LPID=$!
for _ in $(seq 1 20); do port_open 9090 && break; sleep 0.25; done
up a1_9090; rc=$?
kill "$LPID" 2>/dev/null; wait "$LPID" 2>/dev/null
if [ "$rc" -eq 1 ] && [ "$(last_line "$OUT/a1_9090_up.txt")" = "HIVE: NOT READY" ] \
   && grep -qE 'NOT READY: fleet: .*:9090' "$OUT/a1_9090_up.txt" && grep -qE "pid[^0-9]*$LPID|$LPID" "$OUT/a1_9090_up.txt"; then
  result a1_9090 PASS "NOT READY at fleet, the listener's pid $LPID named"
else
  result a1_9090 FAIL "exit $rc; $(grep -m1 'NOT READY' "$OUT/a1_9090_up.txt")"
fi
down a1_9090; rc=$?
[ "$rc" -eq 0 ] && [ "$(last_line "$OUT/a1_9090_down.txt")" = "HIVE: DOWN" ] || result a1_9090_down FAIL "exit $rc"

# ---------------------------------------------------------------------- a2. bring-up: NOT READY at camera only
say "===== a2: hive_up from nothing (the laptop arena has no floor teach: NOT READY at camera, the rest live)"
up a2; rc=$?
reasons="$(sed -n '/NOT READY, because:/,$p' "$OUT/a2_up.txt" | grep -E '^    - ')"
if [ "$rc" -eq 1 ] && [ "$(echo "$reasons" | grep -c .)" -eq 1 ] && echo "$reasons" | grep -q "camera: $CAMERA's teach" \
   && grep -q "scripts/hive-agent teach floor $CAMERA --snapshot-only" "$OUT/a2_up.txt" \
   && [ "$(grep -cE '^    FAIL ' "$OUT/a2_up.txt")" -eq 0 ] && [ "$(grep -cE '^    PASS ' "$OUT/a2_up.txt")" -ge 7 ]; then
  result a2_camera_missing PASS "the only reason: the camera's floor teach, with its commands; every ready check PASS"
else
  result a2_camera_missing FAIL "exit $rc; reasons: $( { echo "$reasons"; grep -m1 '^\[hive_up\] NOT READY: ' "$OUT/a2_up.txt"; } | grep . | tr '\n' ';' | cut -c1-400)"
  [ -f "$HS_ROOT/var/hive_up/current.env" ] && grep -q '^DONE_tracked=1' "$HS_ROOT/var/hive_up/current.env" \
    || abort a2_bringup "the bring-up did not get past the tracked stage"
fi
RUN_DIR="$(sed -n 's/^RUN_DIR=//p' "$HS_ROOT/var/hive_up/current.env")"
eval "RUN_DIR=$RUN_DIR"
say "bring-up evidence: $RUN_DIR"

# ------------------------------------------------------------------------------------------ b0. the Map tab
say "===== b0: the Map tab (before any New run: one mission per run, and a New run clears the map)"
echo "\$ tests/i2_browser.py map"
env -u PYTHONPATH "$BPY" "$HS_ROOT/tests/i2_browser.py" map --out "$OUT" 2>&1 | cut -c1-260; rc=${PIPESTATUS[0]}
echo "\$ scripts/hive_up_lib.py map map.json laptop $OBSERVER"
lib="$("$PY" "$HS_ROOT/scripts/hive_up_lib.py" map "$OUT/map.json" laptop "$OBSERVER" 2>&1)"; lrc=$?
echo "$lib" | sed 's/^/      /'
if [ "$rc" -eq 0 ] && [ "$lrc" -eq 0 ] && [ -s "$OUT/map_tab.png" ]; then
  result b0_map_tab PASS "$(echo "$lib" | head -1)"
else
  result b0_map_tab FAIL "browser exit $rc, record exit $lrc"
fi

# ------------------------------------------------------------------------ a3. the operator's floor teach
say "===== a3: the operator's floor teach of $CAMERA (${#MARKS[@]} yellow marks at typed arena x,y)"
for k in $(seq 1 ${#MARKS[@]}); do
  IFS=, read -r mx my <<<"${MARKS[$((k - 1))]}"
  echo "    emu place-block mark_$k ($mx, $my): $(emu place-block "$(block_json "mark_$k" mark yellow "$mx" "$my")")"
done
sleep 2
echo "\$ scripts/hive-agent teach floor $CAMERA --snapshot-only"
teach floor "$CAMERA" --snapshot-only | tee "$OUT/a3_snapshot.txt" | cut -c1-260
SNAP="$(sed -n 's/^snapshot: \([^ ]*\) (.*/\1/p' "$OUT/a3_snapshot.txt" | head -1)"
case "$SNAP" in /*) ;; ?*) SNAP="$AGENT/$SNAP" ;; esac
echo "\$ scripts/hive-agent teach floor $CAMERA --snapshot $SNAP --marks \"${MARKS[*]}\""
teach floor "$CAMERA" --snapshot "$SNAP" --marks "${MARKS[*]}" | tee "$OUT/a3_floor.txt" | cut -c1-260; frc=${PIPESTATUS[0]}
for k in $(seq 1 ${#MARKS[@]}); do echo "    emu remove-block mark_$k: $(emu remove-block "mark_$k")"; done
sleep 2
if [ -s "$SNAP" ] && grep -q "^${#MARKS[@]} marks, left to right" "$OUT/a3_snapshot.txt" && [ "$frc" -eq 0 ]; then
  result a3_floor_teach PASS "${#MARKS[@]} marks, taught; marks removed"
else
  result a3_floor_teach FAIL "snapshot '$SNAP', teach exit $frc"
fi

# ---------------------------------------------------------------------------------------------- a4. READY
say "===== a4: hive_up --from camera"
up a4_ready --from camera; rc=$?
if [ "$rc" -eq 0 ] && [ "$(last_line "$OUT/a4_ready_up.txt")" = "HIVE: READY" ] \
   && [ "$(grep -cE '^    PASS ' "$OUT/a4_ready_up.txt")" -ge 7 ] && ! grep -qE '^    FAIL ' "$OUT/a4_ready_up.txt"; then
  result a4_ready PASS "HIVE: READY, $(grep -cE '^    PASS ' "$OUT/a4_ready_up.txt") checks PASS"
else
  abort a4_ready "exit $rc; $(sed -n '/NOT READY, because:/,$p' "$OUT/a4_ready_up.txt" | tr '\n' ';' | cut -c1-300)"
fi

# ------------------------------------------------------------------------------------------ b. the missions
mission() {  # name command judge...
  local name="$1" command="$2"; shift 2
  say "===== b: \"$command\" in the browser"
  echo "\$ tests/i2_browser.py mission --name $name --command \"$command\""
  env -u PYTHONPATH "$BPY" "$HS_ROOT/tests/i2_browser.py" mission --out "$OUT" --name "$name" --command "$command" --timeout 600 2>&1 \
    | cut -c1-260; local brc=${PIPESTATUS[0]}
  echo "\$ $*"
  local jout jrc
  jout="$(cd "$AGENT" && "$PY" "$@" "$OUT/$name.json" 2>&1)"; jrc=$?
  echo "$jout" | cut -c1-260 | sed 's/^/      /'
  if [ "$brc" -eq 0 ] && [ "$jrc" -eq 0 ]; then
    result "b_$name" PASS "$(echo "$jout" | grep -m1 -E 'PASS|OK' | cut -c1-120)"
  else
    result "b_$name" FAIL "browser exit $brc, judge exit $jrc"
  fi
}
mission corridor "check the corridor" "$AS/a4_checks.py" judge-route --expect clear
mission picture "take a picture of the work area" "$AS/a4_checks.py" judge-image
mission find "find the red block" "$AS/a4_checks.py" judge-inspect --expect seen --id red_block_1 --location pickup_zone
mission pick "pick up the red block" "$AS/a11_checks.py" exec-pick --camera "$CAMERA" --car "$TRACKED" --label red_block

# ------------------------------------------------------------------------------ a5. bad: the tracker down
say "===== a5 (bad case): $TRACKED's peer localizer down, then hive_up --from ready"
echo "\$ src/agent/scripts/track_down.sh $TRACKED"
(cd "$AGENT" && bash "$AS/track_down.sh" "$TRACKED" </dev/null 2>&1 | tail -3 | sed 's/^/      /')
up a5_tracker --from ready; rc=$?
if [ "$rc" -eq 1 ] && [ "$(last_line "$OUT/a5_tracker_up.txt")" = "HIVE: NOT READY" ] \
   && grep -qE "FAIL $TRACKED localization ok: its peer localizer is down" "$OUT/a5_tracker_up.txt"; then
  result a5_tracker_down PASS "NOT READY: $TRACKED localization: its peer localizer is down"
else
  result a5_tracker_down FAIL "exit $rc; $(grep -m2 -E 'FAIL|NOT READY' "$OUT/a5_tracker_up.txt" | tr '\n' ';')"
fi

# ------------------------------------------------------------------------------------- c. down, no orphans
say "===== c: hive_down, then ps"
down c; rc=$?
sleep 3
left="$(ps -eo pid=,pgid=,args= | grep -E "$PAT" | grep -vE -- 'grep -E|^ *[0-9]+ +[0-9]+ +tmux ' | cut -c1-200)"
ports=""; for p in 5173 8787 8788 8790 9090; do port_open "$p" && ports+=" :$p"; done
sessions="$(tmux ls 2>/dev/null | grep -E '^(hive|hive_up):' || true)"
{ echo "\$ ps -eo pid=,pgid=,args= | grep -E '<the chain>'"; echo "${left:-(none)}"; echo "ports:${ports:- none}"; echo "tmux: ${sessions:-none}"; } \
  | tee "$OUT/c_ps.txt" | sed 's/^/      /'
if [ "$rc" -eq 0 ] && [ "$(last_line "$OUT/c_down.txt")" = "HIVE: DOWN" ] && [ -z "$left" ] && [ -z "$ports" ] && [ -z "$sessions" ]; then
  result c_no_orphans PASS "HIVE: DOWN; ps shows nothing of the chain; no port; no tmux session"
else
  result c_no_orphans FAIL "down exit $rc; leftovers: $(echo "$left" | wc -l) process(es), ports${ports:- none}"
fi
git -C "$AGENT" status --porcelain | head -5 | sed 's/^/    src\/agent dirty: /'
finish
