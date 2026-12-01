#!/usr/bin/env bash
# One command up (Phase I2): the whole HIVE chain for the profile, and "HIVE: READY" only when it is live.
# scripts/hive_down.sh takes it down. docs/RUNBOOK.md is the desktop's runbook.
#
#   HIVE_FLEET=laptop|desktop scripts/hive_up.sh [--from STAGE]
#
# The profile is HIVE_FLEET (required; src/agent/.env is the operator's and is never read here). The operator's
# data (robots, roles, locations, the places the tracked car is taught) is config/hive_up.<profile>.env
# (HIVE_UP_CONFIG names another file). Stages, in order; each prints what it did and checks what is already up
# instead of starting it twice:
#   fleet    src/agent fleet_up.sh --conformance --robot <each robot>: laptop emulators or desktop car bridges,
#            guards, the Hive rosbridge on :9090, the supervisor, the instances.
#   observer the observer on its start mark (desktop: the operator confirms it), nav_up, teach place at its
#            start location.
#   hive     Hive (src/hive) in tmux session "hive" (scripts/hive_run.sh: npm run hive -- --agents --no-open,
#            logs in ~/hive-logs/); waits for :5173 :8787 :8788 :8790 and /api/exec/health ready.
#   map      "map the arena" through the Executive, so the Map tab holds the map record (laptop: src/agent
#            exec_e2e.py; desktop: the operator types it in the browser and approves, which is the go). Here,
#            because while the tracker runs its observer lease refuses the observer's map_area. Then the
#            observer's map is saved for observer_place.
#   watch    observer_place on that map; operator_tools goto its best pose; teach place there; the observer's
#            own navigate_to there; route-window, then teach route (desktop: the operator confirms the route
#            is empty).
#   tracked  the tracked car on its start mark (desktop: the operator confirms it); track_up --at its start
#            location --initial its start_poses mark; nav_up; operator_tools confirm; teach place at its start
#            location; then operator_tools goto + teach place for each configured place; then operator_tools goto
#            back to its start mark (the scene the route was taught on).
#   camera   the camera's floor teach and areas exist for this profile (checked, never taught here; missing is
#            NOT READY, with the teach commands to run).
#   ready    one /<id>/execute_skill server per robot; fleet_control status: every robot available; the tracked
#            car's localization ok; the bridge connected; one conformance_hold round trip through Hive's
#            bridge; /api/exec/health ready; gateway.fleet evidence of the profile (laptop emulated, desktop
#            real). The last line is "HIVE: READY" only when every check passed, else "HIVE: NOT READY".
#
# A plain re-run skips the stages done in this bring-up (var/hive_up/current.env), after checking that what they
# started is still alive; --from STAGE runs that stage and every later one again. A car that left its start mark
# is never re-taught there: --from fleet/observer after the watch stage, and on the laptop --from tracked after
# the tracked car moved, are refused (hive_down.sh, then hive_up.sh). The desktop's motion waits for the operator:
# operator_tools prints its own MOTION REQUEST, hive_up prints one for the observer's navigate_to, and each takes
# the literal line "go"; the whole desktop run is in tmux session "hive_up" so answers can be relayed
# (tmux send-keys -t hive_up go Enter). hive_up never reads emulator truth and never starts emulators on the
# desktop profile. Exit status: 0 READY, 1 NOT READY, 2 usage.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

AGENT="$HS_ROOT/src/agent"
HIVE="$HS_ROOT/src/hive"
AS="$AGENT/scripts"
PY="$AGENT/.venv/bin/python"
LIB="$HS_ROOT/scripts/hive_up_lib.py"
STATE_DIR="$HS_ROOT/var/hive_up"
STATE="$STATE_DIR/current.env"
STAGES=(fleet observer hive map watch tracked camera ready)
HIVE_PORTS=(5173 8787 8788 8790)
EXEC="http://127.0.0.1:8788"
STAGE=preflight
REASONS=()

say() { echo "[hive_up] $*"; }
ssay() { echo "[hive_up] $STAGE: $*"; }
not_ready() { say "NOT READY: $STAGE: $*"; echo "HIVE: NOT READY"; exit 1; }
usage_fail() { say "REFUSED: $*"; say "usage: HIVE_FLEET=laptop|desktop scripts/hive_up.sh [--from STAGE]"; echo "HIVE: NOT READY"; exit 2; }
stage_index() { local i; for i in "${!STAGES[@]}"; do [ "${STAGES[$i]}" = "$1" ] && { echo "$i"; return 0; }; done; return 1; }

# ------------------------------------------------------------------------------------------------ arguments
FROM=""
ARGS=("$@")
while [ $# -gt 0 ]; do
  case "$1" in
    --from) [ $# -ge 2 ] || usage_fail "--from needs a stage (${STAGES[*]})"; FROM=$2; shift 2 ;;
    --from=*) FROM=${1#--from=}; shift ;;
    -h|--help) sed -n '2,/^set -uo/{/^set -uo/d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
    *) usage_fail "unknown argument '$1'" ;;
  esac
done
[ -z "$FROM" ] || stage_index "$FROM" >/dev/null || usage_fail "unknown stage '$FROM' (stages: ${STAGES[*]})"

PROFILE="${HIVE_FLEET-}"
case "$PROFILE" in
  laptop|desktop) ;;
  "") usage_fail "HIVE_FLEET is not set: HIVE_FLEET=laptop or HIVE_FLEET=desktop (src/agent/.env is never read here)" ;;
  *) usage_fail "HIVE_FLEET=$PROFILE is not a profile (laptop or desktop)" ;;
esac
export HIVE_FLEET="$PROFILE" HIVE_AGENT_ROOT="$AGENT"

# ------------------------------------------------------------------------------- desktop: run inside tmux
# The operator's answers (on the mark, the corridor empty, go) are typed in tmux session hive_up, or relayed into it.
if [ "$PROFILE" = desktop ] && [ -z "${HIVE_UP_IN_TMUX-}" ]; then
  command -v tmux >/dev/null 2>&1 || usage_fail "the desktop profile runs in tmux, and there is no tmux"
  tmux has-session -t hive_up 2>/dev/null && usage_fail "tmux session hive_up already exists: tmux attach -t hive_up"
  mkdir -p "$STATE_DIR"
  LOGT="$STATE_DIR/hive_up_tmux.log"; RCF="$STATE_DIR/hive_up_tmux.rc"; rm -f "$RCF"
  envs=(-e HIVE_UP_IN_TMUX=1 -e HIVE_FLEET=desktop)
  for v in HIVE_UP_CONFIG HIVE_DEFAULT_PLANNER HIVE_CORE_DIR; do [ -n "${!v-}" ] && envs+=(-e "$v=${!v}"); done
  printf -v cmdline '%q ' bash "$0" "${ARGS[@]}"
  tmux new-session -d -s hive_up -x 200 -y 50 "${envs[@]}" \
    "set -o pipefail; $cmdline 2>&1 | tee $(printf '%q' "$LOGT"); echo \${PIPESTATUS[0]} >$(printf '%q' "$RCF"); echo '[hive_up] finished: press Enter to close'; read -r _"
  say "running in tmux session hive_up (log $LOGT): tmux attach -t hive_up; relay an answer with: tmux send-keys -t hive_up '<answer>' Enter"
  if [ -t 0 ] && [ -t 1 ]; then tmux attach -t hive_up; fi
  while [ ! -f "$RCF" ]; do tmux has-session -t hive_up 2>/dev/null || break; sleep 2; done
  tail -3 "$LOGT"
  rc="$(cat "$RCF" 2>/dev/null || echo 1)"; exit "$rc"
fi

# ------------------------------------------------------------------------------------------------ preflight
ARENA="$AGENT/arena/arena.$PROFILE.yaml"
CONFIG="${HIVE_UP_CONFIG:-$HS_ROOT/config/hive_up.$PROFILE.env}"
[ -f "$ARENA" ] || not_ready "src/agent/arena/arena.$PROFILE.yaml does not exist: hive-agent's own phase writes it (its zones, routes, start_poses, the camera's teach); hive-system makes no file of src/agent"
[ -f "$CONFIG" ] || not_ready "no config $CONFIG"
# shellcheck source=/dev/null
source "$CONFIG"
for v in ROBOTS CAMERA OBSERVER TRACKED OBS_START_LOC OBS_PARK_YAW TRACK_START_LOC ROUTE TRACK_PLACES CAMERA_AREAS \
         MAP_TIMEOUT_S NAV_TIMEOUT_S HIVE_UP_TIMEOUT_S; do
  [ -n "${!v-}" ] || not_ready "$CONFIG sets no $v"
  case "${!v}" in *TODO*) not_ready "$CONFIG: $v is a placeholder ('${!v}'): fill it in from the profile's arena first" ;; esac
done
read -r -a ROBOT_LIST <<<"$ROBOTS"
for r in "$CAMERA" "$OBSERVER" "$TRACKED"; do
  [[ " $ROBOTS " == *" $r "* ]] || not_ready "$CONFIG: $r (a role) is not in ROBOTS ($ROBOTS)"
done
PLACE_NAMES=(); for p in $TRACK_PLACES; do PLACE_NAMES+=("${p%%:*}"); done
[ -x "$PY" ] || not_ready "no $PY (src/agent's venv: scripts/setup.sh)"
for t in tmux curl ss git; do command -v "$t" >/dev/null 2>&1 || not_ready "no $t on PATH"; done
out="$("$PY" "$LIB" names "$ARENA" "$OBS_START_LOC" "$TRACK_START_LOC" "$ROUTE" "${PLACE_NAMES[@]}" $CAMERA_AREAS 2>&1)" \
  || not_ready "$CONFIG names what arena.$PROFILE.yaml does not have: $(echo "$out" | tr '\n' ';')"
TRK_INIT="$("$PY" "$LIB" start-pose "$ARENA" "$TRACKED" 2>&1)" || not_ready "arena.$PROFILE.yaml: $TRK_INIT"
OBS_MARK="$("$PY" "$LIB" start-pose "$ARENA" "$OBSERVER" 2>&1)" || not_ready "arena.$PROFILE.yaml: $OBS_MARK"
if [ "$PROFILE" = laptop ] && systemctl is-active --quiet systemd-timesyncd 2>/dev/null; then
  not_ready "systemd-timesyncd is active: its clock steps break the pose-age gates (src/agent KNOWN_FLAKES 2026-11-28); stop it first: sudo systemctl stop systemd-timesyncd"
fi

cd "$AGENT" || not_ready "no $AGENT"
# shellcheck source=/dev/null
source "$AS/ros_local_env.sh"
set +u
# shellcheck source=/dev/null
source "$HS_ROOT/install/setup.bash"
command -v node >/dev/null 2>&1 || { [ -s "$HOME/.nvm/nvm.sh" ] && source "$HOME/.nvm/nvm.sh" >/dev/null; }
set -u
command -v node >/dev/null 2>&1 || not_ready "no node (nvm)"
plan="$("$PY" "$AS/fleet_probe.py" plan --robots "${ROBOT_LIST[@]}" 2>&1)" || not_ready "fleet_probe.py plan: $plan"
eval "$plan"
[ "${FLEET_PROFILE-}" = "$PROFILE" ] || not_ready "fleet_probe.py plan says profile ${FLEET_PROFILE-?}, HIVE_FLEET is $PROFILE"
HIVE_DOMAIN="$HIVE_DOMAIN_ID"
envfor() { bash "$AS/ros_env.sh" "$1" 2>"$STATE_DIR/.ros_env.err"; }
mkdir -p "$STATE_DIR"
mapfile -t OBS_ENV < <(envfor "$OBSERVER")
grep -q '^ROS_DOMAIN_ID=' <(printf '%s\n' "${OBS_ENV[@]}") || not_ready "ros_env.sh $OBSERVER: $(tail -1 "$STATE_DIR/.ros_env.err")"
mapfile -t TRK_ENV < <(envfor "$TRACKED")
grep -q '^ROS_DOMAIN_ID=' <(printf '%s\n' "${TRK_ENV[@]}") || not_ready "ros_env.sh $TRACKED: $(tail -1 "$STATE_DIR/.ros_env.err")"
onobs() { env "${OBS_ENV[@]}" "$@"; }
ontrk() { env "${TRK_ENV[@]}" "$@"; }
hp() { ROS_DOMAIN_ID=$HIVE_DOMAIN "$PY" "$AS/fleet_probe.py" "$@"; }

# --------------------------------------------------------------------------------------------------- state
state_set() {  # KEY VALUE: the state file rewritten whole with KEY=VALUE (then renamed over), and $KEY set
  local tmp="$STATE.tmp.$$"
  { [ -f "$STATE" ] && grep -v "^$1=" "$STATE"; printf '%s=%q\n' "$1" "$2"; } >"$tmp" && mv "$tmp" "$STATE"
  printf -v "$1" '%s' "$2"
}
state_unset() { local tmp="$STATE.tmp.$$"; grep -v "^$1=" "$STATE" >"$tmp"; mv "$tmp" "$STATE"; unset "$1"; }

if [ -f "$STATE" ]; then
  # shellcheck source=/dev/null
  source "$STATE"
  [ "${STATE_PROFILE-}" = "$PROFILE" ] || not_ready "var/hive_up/current.env is a ${STATE_PROFILE-?} bring-up: scripts/hive_down.sh first"
  say "resuming the bring-up in ${RUN_DIR#"$HS_ROOT"/} (started ${STATE_STARTED-?})"
else
  [ -z "$FROM" ] || not_ready "--from $FROM: there is no bring-up to resume (no var/hive_up/current.env): run scripts/hive_up.sh"
  say "pins: scripts/pins_check.sh"
  pins="$(bash "$HS_ROOT/scripts/pins_check.sh" 2>&1)"
  echo "$pins" | grep -E '^(bad|PINS)' | sed 's/^/    /'
  [ "$(echo "$pins" | tail -1)" = "PINS: OK" ] || not_ready "pins_check.sh does not say PINS: OK"
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  RUN_DIR="$STATE_DIR/$ts"; mkdir -p "$RUN_DIR" || not_ready "cannot make $RUN_DIR"
  cp -p "$ARENA" "$RUN_DIR/arena.$PROFILE.yaml.orig" || not_ready "cannot snapshot $ARENA"
  : >"$STATE"
  state_set STATE_PROFILE "$PROFILE"
  state_set STATE_STARTED "$(date -u +%FT%TZ)"
  state_set RUN_DIR "$RUN_DIR"
  state_set ARENA_FILE "$ARENA"
  state_set ARENA_SNAPSHOT "$RUN_DIR/arena.$PROFILE.yaml.orig"
  state_set ARENA_SHA0 "$(sha256sum "$ARENA" | cut -d' ' -f1)"
  say "new bring-up: ${RUN_DIR#"$HS_ROOT"/} (state var/hive_up/current.env; arena snapshot for hive_down)"
fi
say "profile $PROFILE  hive domain $HIVE_DOMAIN  robots $ROBOTS  camera $CAMERA observer $OBSERVER tracked $TRACKED"
say "config ${CONFIG#"$HS_ROOT"/}  arena src/agent/arena/arena.$PROFILE.yaml  agent $(git -C "$AGENT" rev-parse --short HEAD)  hive $(git -C "$HIVE" rev-parse --short HEAD)"
trap 'echo; say "interrupted in stage $STAGE: what it started stays up (scripts/hive_down.sh takes it down; scripts/hive_up.sh resumes)"; echo "HIVE: NOT READY"; exit 1' INT TERM

# ------------------------------------------------------------------------------------------------- helpers
step() {  # name cmd...: echo it, run it (stdin stays the terminal: prompts work), its output live and in RUN_DIR/<name>.log
  local name=$1; shift
  echo "    \$ $*"
  "$@" 2>&1 | tee -a "$RUN_DIR/$name.log" | sed -u -e 's/^/      /' -e 's/^\(.\{240\}\).*/\1/'
  return "${PIPESTATUS[0]}"
}
teach() { step "teach" "$AS/hive-agent" teach "$@" </dev/null; }
port_open() { ss -ltnH "( sport = :$1 )" 2>/dev/null | grep -q .; }
port_who() {  # port: "pid N: args" of each listener this user may see
  local p
  for p in $(ss -ltnpH "( sport = :$1 )" 2>/dev/null | grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u); do
    echo "pid $p: $(ps -o args= -p "$p" 2>/dev/null | cut -c1-100)"
  done
}
pgid_live() { local v; [ -f "$1" ] || return 1; v="$(sed -n "s/^$2=//p" "$1" | tail -1 | tr -d "\"'")"; [ -n "$v" ] && kill -0 -- "-$v" 2>/dev/null; }
nav_live() { pgid_live "$AGENT/runs/nav/$1.env" NAV_PGID; }
track_live() { pgid_live "$AGENT/runs/track/$1.env" TRACK_PGID; }
fleet_live() { port_open 9090 && hp servers "${ROBOT_LIST[@]}" --expect 1 >/dev/null 2>&1; }
hive_health() { curl -s --max-time 4 "$EXEC/api/exec/health" -o "$1" 2>/dev/null && [ -s "$1" ]; }
hive_live() {
  local p; for p in "${HIVE_PORTS[@]}"; do port_open "$p" || return 1; done
  hive_health "$RUN_DIR/.health.json" && "$PY" -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("ready") else 1)' "$RUN_DIR/.health.json"
}
operator_yes() {  # question: desktop only; the literal line "yes", else NOT READY (nothing moves)
  [ "$PROFILE" = desktop ] || return 0
  echo "OPERATOR: $1"
  echo "OPERATOR: type yes and Enter when it is so; anything else stops hive_up here (nothing moves)"
  local line=""; IFS= read -r line || true
  [ "$line" = yes ] || not_ready "the operator did not confirm: $1"
}
motion_request() {  # car what max_speed max_duration: desktop only (hive-agent rule 9), the literal line "go"
  [ "$PROFILE" = desktop ] || return 0
  echo "MOTION REQUEST: $1 $2 $3 $4"
  echo "type go and Enter to send it; anything else, or end of input, aborts with nothing sent"
  local line=""; IFS= read -r line || true
  [ "$line" = go ] || not_ready "no 'go' for the MOTION REQUEST ($1 $2): nothing was sent"
}
lease_free() {  # what: the tracker's observer lease refuses the observer's map_area and navigate_to
  if track_live "$TRACKED"; then
    not_ready "the peer localizer of $TRACKED is up, and its observer lease refuses $OBSERVER's $1: take the tracked stage down first (src/agent/scripts/nav_down.sh $TRACKED; src/agent/scripts/track_down.sh $TRACKED), then --from $STAGE"
  fi
}

# --------------------------------------------------------------------------------------------------- stages
stage_fleet() {
  if fleet_live; then
    ssay "already up (one /<id>/execute_skill server per robot in domain $HIVE_DOMAIN, :9090 listening): not started again"
    [ "${STARTED_fleet-}" = 1 ] || ssay "it was up before this bring-up: hive_down.sh leaves it up (src/agent/scripts/fleet_down.sh takes it down)"
    return 0
  fi
  if port_open 9090; then
    not_ready ":9090 is already taken, and not by this fleet (no execute_skill server per robot): $(port_who 9090 | tr '\n' ';') stop it (or scripts/hive_down.sh), then scripts/hive_up.sh"
  fi
  local args=(--conformance) r
  for r in "${ROBOT_LIST[@]}"; do args+=(--robot "$r"); done
  state_set STARTED_fleet 1
  step fleet_up bash "$AS/fleet_up.sh" "${args[@]}" </dev/null || not_ready "fleet_up.sh failed (${RUN_DIR#"$HS_ROOT"/}/fleet_up.log)"
  fleet_live || not_ready "fleet_up.sh ended, but not one execute_skill server per robot or no :9090"
  ssay "up: ${ROBOTS} ($([ "$PROFILE" = laptop ] && echo "emulated cars" || echo "car bridges to the real cars")), guards, rosbridge :9090, supervisor, instances (conformance_hold served)"
}

stage_observer() {
  [ "${OBS_MOVED-}" = 1 ] && not_ready "$OBSERVER left its start mark in the watch stage, and its start location is taught only on the mark: scripts/hive_down.sh, then scripts/hive_up.sh"
  lease_free "navigate_to"
  operator_yes "$OBSERVER stands on its start mark x,y,yaw $OBS_MARK (arena.$PROFILE.yaml start_poses.$OBSERVER), in $OBS_START_LOC, its lidar clear"
  [ "$PROFILE" = laptop ] && ssay "$OBSERVER: the emulator started it on start_poses.$OBSERVER ($OBS_MARK); it has not moved in this bring-up"
  if nav_live "$OBSERVER"; then
    ssay "$OBSERVER's nav stack is already up (src/agent/runs/nav/$OBSERVER.env): not started again"
  else
    state_set "STARTED_nav_$OBSERVER" 1
    step nav_up_observer onobs bash "$AS/nav_up.sh" "$OBSERVER" </dev/null || not_ready "nav_up.sh $OBSERVER failed"
  fi
  step wait_loc onobs "$PY" "$AS/operator_tools.py" wait-loc --ok true --timeout 30 </dev/null \
    || not_ready "$OBSERVER's localization is not ok within 30 s"
  teach place "$OBSERVER" "$OBS_START_LOC" || not_ready "teach place $OBSERVER $OBS_START_LOC failed"
  ssay "$OBSERVER: nav stack up, localized, place $OBS_START_LOC taught on its start mark"
}

stage_hive() {
  if tmux has-session -t hive 2>/dev/null && hive_live; then
    ssay "already up (tmux session hive; :5173 :8787 :8788 :8790; /api/exec/health ready): not started again"
    return 0
  fi
  local p taken=""
  if ! tmux has-session -t hive 2>/dev/null; then
    for p in "${HIVE_PORTS[@]}"; do port_open "$p" && taken+=" :$p ($(port_who "$p" | tr '\n' ' '))"; done
    [ -z "$taken" ] || not_ready "Hive ports are taken outside tmux session hive:$taken: stop that Hive first"
    local log envs=(-e "HIVE_FLEET=$PROFILE") v
    log="$HOME/hive-logs/hive_$(date -u +%Y%m%dT%H%M%SZ).log"
    mkdir -p "$HOME/hive-logs"
    for v in HIVE_DEFAULT_PLANNER HIVE_CORE_DIR; do [ -n "${!v-}" ] && envs+=(-e "$v=${!v}"); done
    state_set STARTED_hive 1
    state_set HIVE_LOG "$log"
    echo "    \$ tmux new-session -d -s hive scripts/hive_run.sh $HIVE_DOMAIN $log"
    tmux new-session -d -s hive -x 200 -y 50 "${envs[@]}" "bash $(printf '%q' "$HS_ROOT/scripts/hive_run.sh") $HIVE_DOMAIN $(printf '%q' "$log")" \
      || not_ready "tmux could not start session hive"
  else
    ssay "tmux session hive exists but Hive is not ready yet: waiting for it"
  fi
  local i ok=0
  for ((i = 1; i <= HIVE_UP_TIMEOUT_S; i++)); do
    if hive_live; then ok=1; break; fi
    tmux has-session -t hive 2>/dev/null || break
    sleep 1
  done
  if [ "$ok" -ne 1 ]; then
    tail -5 "${HIVE_LOG:-/dev/null}" 2>/dev/null | sed 's/^/      /' | cut -c1-240
    not_ready "Hive is not ready after ${i} s (ports, or /api/exec/health: $(cat "$RUN_DIR/.health.json" 2>/dev/null | head -c 300)); log ${HIVE_LOG-}"
  fi
  ssay "up after ${i} s in tmux session hive (log ${HIVE_LOG-}): $(grep -E '^\[hive\]' "${HIVE_LOG:-/dev/null}" 2>/dev/null | tail -1 | cut -c1-160)"
}

map_check() {  # the map record behind the Map tab, saved to RUN_DIR/map.json
  curl -s --max-time 10 "$EXEC/api/exec/map" -o "$RUN_DIR/map.json" || return 1
  "$PY" "$LIB" map "$RUN_DIR/map.json" "$PROFILE" "$OBSERVER"
}

stage_map() {
  lease_free "map_area"
  if [ "$PROFILE" = laptop ]; then
    ssay "\"map the arena\" through the Executive (src/agent exec_e2e.py, Baseline planner, its stages approved)"
    step map_e2e env ROS_DOMAIN_ID="$HIVE_DOMAIN" timeout $((MAP_TIMEOUT_S + 120)) "$PY" "$AS/exec_e2e.py" \
      --command "map the arena" --planner baseline --approve-stages --timeout "$MAP_TIMEOUT_S" --out "$RUN_DIR/map_e2e.json" </dev/null \
      || not_ready "exec_e2e.py \"map the arena\" failed (${RUN_DIR#"$HS_ROOT"/}/map_e2e.log)"
  else
    echo "OPERATOR: open the Hive UI (http://127.0.0.1:5173 here; from the laptop, README's ssh -L line), click New run,"
    echo "OPERATOR: type: map the arena   then read the plan and Approve it (your click is the go). hive_up waits up to ${MAP_TIMEOUT_S} s for the Map tab's record."
    local i
    for ((i = 0; i < MAP_TIMEOUT_S; i += 5)); do map_check >/dev/null 2>&1 && break; sleep 5; done
  fi
  local out; out="$(map_check 2>&1)" || not_ready "the Map tab's record: $(echo "$out" | tr '\n' ';')"
  echo "$out" | sed 's/^/      /'
  step map_save onobs timeout 40 ros2 run nav2_map_server map_saver_cli -f "$RUN_DIR/observer_map" --ros-args -p save_map_timeout:=10.0 </dev/null
  [ -s "$RUN_DIR/observer_map.yaml" ] || not_ready "$OBSERVER's map was not saved to ${RUN_DIR#"$HS_ROOT"/}/observer_map"
  ssay "the Map tab holds $OBSERVER's map_area record; its map saved for observer_place"
}

stage_watch() {
  lease_free "navigate_to"
  [ -s "$RUN_DIR/observer_map.yaml" ] || not_ready "no observer map in ${RUN_DIR#"$HS_ROOT"/}: --from map"
  step observer_place "$PY" "$AS/observer_place.py" "$TRACKED" --observer "$OBSERVER" --map "$RUN_DIR/observer_map" \
    --route "$ROUTE" --at "$TRACK_START_LOC" --initial "$TRK_INIT" --json "$RUN_DIR/place.json" </dev/null \
    || not_ready "observer_place.py found no pose for $OBSERVER to watch $ROUTE and $TRACKED from: $(tail -1 "$RUN_DIR/observer_place.log" | cut -c1-160) (on this map; scripts/hive_down.sh, then scripts/hive_up.sh maps again)"
  # observer_place ranks by what the observer sees of the route; watch-pose takes the first pose of that ranking
  # whose route window holds no depth edge in its distance band on this map (a thin object's edge there reads hit
  # or miss scan to scan, and teach route refuses whatever the noise: DECISIONS, I2). Its pose is its last line.
  step watch_pose "$PY" "$LIB" watch-pose "$AGENT" "$RUN_DIR/place.json" "$RUN_DIR/observer_map" </dev/null \
    || not_ready "no watch pose for $OBSERVER on this map: $(tail -1 "$RUN_DIR/watch_pose.log" | cut -c1-200) (scripts/hive_down.sh, then scripts/hive_up.sh maps again)"
  local zone x y; read -r zone x y < <(tail -1 "$RUN_DIR/watch_pose.log")
  [ -n "$y" ] || not_ready "watch-pose's last line is not 'zone x y': $(tail -1 "$RUN_DIR/watch_pose.log")"
  ssay "the watch pose: $zone x $x y $y yaw $OBS_PARK_YAW"
  state_set OBS_MOVED 1
  step park_goto onobs "$PY" "$AS/operator_tools.py" goto "$x" "$y" "$OBS_PARK_YAW" --car "$OBSERVER" --out "$RUN_DIR/park_goto.json" \
    || not_ready "operator_tools goto $x $y for $OBSERVER failed"
  teach place "$OBSERVER" "$zone" || not_ready "teach place $OBSERVER $zone failed"
  sleep 3   # slam_toolbox's map save stalls the pose about 1 s (as A11)
  step wait_loc onobs "$PY" "$AS/operator_tools.py" wait-loc --ok true --timeout 8 </dev/null || not_ready "$OBSERVER's localization not ok after the place teach"
  local vmax; vmax="$("$PY" "$LIB" caps "$AGENT" "$OBSERVER" "$PROFILE")" || not_ready "caps of $OBSERVER: $vmax"
  motion_request "$OBSERVER" "navigate_to $zone" "${vmax} m/s" "${NAV_TIMEOUT_S} s"
  step navigate_to env ROS_DOMAIN_ID="$HIVE_DOMAIN" "$PY" "$AS/skill_goal.py" "$OBSERVER" navigate_to \
    "{\"location_id\": \"$zone\", \"route_id\": null}" --out "$RUN_DIR/navigate_to_$zone.json" --timeout "$NAV_TIMEOUT_S" </dev/null \
    || not_ready "$OBSERVER's own navigate_to $zone did not succeed (${RUN_DIR#"$HS_ROOT"/}/navigate_to_$zone.json)"
  step route_window onobs "$PY" "$AS/operator_tools.py" route-window --route "$ROUTE" </dev/null || not_ready "route-window $ROUTE failed"
  local rw; rw="$(tail -1 "$RUN_DIR/route_window.log")"
  local -a RW; read -r -a RW <<<"$rw"
  [ "${#RW[@]}" -eq 6 ] || not_ready "route-window's last line is not --bearing F T --distance MIN MAX: '$rw'"
  operator_yes "the route $ROUTE is empty (nothing on it but the floor): its empty baseline is taught from the scans now"
  # Not retried here. At a pose clear of edges a refusal is scan noise (src/agent KNOWN_FLAKES, the teach route
  # noise row), and --from watch teaches again; a second refusal at the same pose is not noise: a new map.
  teach route "$OBSERVER" "$ROUTE" "${RW[@]}" || not_ready "teach route $OBSERVER $ROUTE refused at the watch pose ($zone $x $y): $(grep '^teach: ' "$RUN_DIR/teach.log" | tail -1 | cut -c8-200). Nothing may move in the window. At a pose clear of edges a refusal is scan noise (src/agent KNOWN_FLAKES): scripts/hive_up.sh --from watch teaches again; refused again there: scripts/hive_down.sh, then scripts/hive_up.sh (a new map)"
  ssay "$OBSERVER parked in $zone, place taught, its own navigate_to ok, route $ROUTE taught (${RW[*]})"
}

stage_tracked() {
  if [ "${TRK_MOVED-}" = 1 ]; then
    if [ "$PROFILE" = laptop ]; then
      not_ready "$TRACKED left its start mark in this bring-up and the laptop has no hand to carry it back: scripts/hive_down.sh, then scripts/hive_up.sh"
    fi
    track_live "$TRACKED" && not_ready "$TRACKED's tracker is up: take the tracked stage down first (src/agent/scripts/nav_down.sh $TRACKED; src/agent/scripts/track_down.sh $TRACKED)"
  fi
  operator_yes "$TRACKED stands on its start mark x,y,yaw $TRK_INIT (arena.$PROFILE.yaml start_poses.$TRACKED), in $TRACK_START_LOC, in $OBSERVER's view"
  [ "$PROFILE" = laptop ] && ssay "$TRACKED: the emulator started it on start_poses.$TRACKED ($TRK_INIT); it has not moved in this bring-up"
  if track_live "$TRACKED"; then
    ssay "$TRACKED's peer localizer is already up (src/agent/runs/track/$TRACKED.env): not started again"
  else
    state_set STARTED_track 1
    step track_up bash "$AS/track_up.sh" "$TRACKED" --observer "$OBSERVER" --at "$TRACK_START_LOC" --initial "$TRK_INIT" </dev/null \
      || not_ready "track_up.sh $TRACKED failed"
    sleep 3
  fi
  if nav_live "$TRACKED"; then
    ssay "$TRACKED's nav stack is already up: not started again"
  else
    state_set "STARTED_nav_$TRACKED" 1
    step nav_up_tracked ontrk bash "$AS/nav_up.sh" "$TRACKED" </dev/null || not_ready "nav_up.sh $TRACKED failed"
  fi
  state_set TRK_MOVED 1
  step confirm ontrk "$PY" "$AS/operator_tools.py" confirm --car "$TRACKED" --out "$RUN_DIR/confirm.json" \
    || not_ready "operator_tools confirm $TRACKED failed (the tracker did not see the confirm drive)"
  teach place "$TRACKED" "$TRACK_START_LOC" || not_ready "teach place $TRACKED $TRACK_START_LOC failed"
  local p loc xyz px py pyaw
  for p in $TRACK_PLACES; do
    loc=${p%%:*}; xyz=${p#*:}; IFS=, read -r px py pyaw <<<"$xyz"
    step "goto_$loc" ontrk "$PY" "$AS/operator_tools.py" goto "$px" "$py" "$pyaw" --car "$TRACKED" --out "$RUN_DIR/goto_$loc.json" \
      || not_ready "operator_tools goto $loc for $TRACKED failed"
    state_set TRK_AT "$loc"
    step wait_loc ontrk "$PY" "$AS/operator_tools.py" wait-loc --ok true --timeout 8 </dev/null || not_ready "$TRACKED's localization not ok at $loc"
    teach place "$TRACKED" "$loc" || not_ready "teach place $TRACKED $loc failed"
  done
  # back to its start mark: the watch stage taught the route's baseline with the car there, and a car resting at a
  # place by the route (work_area's pose is at the window's end) reads the corridor blocked (DECISIONS, I2)
  IFS=, read -r px py pyaw <<<"$TRK_INIT"
  step "goto_$TRACK_START_LOC" ontrk "$PY" "$AS/operator_tools.py" goto "$px" "$py" "$pyaw" --car "$TRACKED" \
    --out "$RUN_DIR/goto_$TRACK_START_LOC.json" || not_ready "operator_tools goto $TRACK_START_LOC (its start mark) for $TRACKED failed"
  state_set TRK_AT "$TRACK_START_LOC"
  step wait_loc ontrk "$PY" "$AS/operator_tools.py" wait-loc --ok true --timeout 8 </dev/null \
    || not_ready "$TRACKED's localization not ok back on its start mark"
  ssay "$TRACKED tracked by $OBSERVER, nav stack up, confirm drive seen, places taught: $TRACK_START_LOC ${PLACE_NAMES[*]}; back on its start mark ($TRK_INIT) in $TRACK_START_LOC"
}

CAMERA_OK=1
stage_camera() {
  operator_yes "$CAMERA stands on its post as it stood when its floor and areas were taught (a moved camera needs them taught again)"
  local out rc
  out="$("$PY" "$LIB" camera-teach "$ARENA" "$AGENT" "$CAMERA" "$PROFILE" $CAMERA_AREAS 2>&1)"; rc=$?
  echo "$out" | sed 's/^/      /'
  if [ "$rc" -ne 0 ]; then
    CAMERA_OK=0
    REASONS+=("camera: $CAMERA's teach is missing or bad for this profile (above)")
    ssay "NOT READY: checked, never taught here. As the operator, from src/agent (HIVE_FLEET=$PROFILE, node on PATH: source ~/.nvm/nvm.sh):"
    if ! echo "$out" | grep -q "^ok      teach.floors.$CAMERA "; then
      echo "      marks on the floor at known arena x,y in the camera's view, then:"
      echo "      scripts/hive-agent teach floor $CAMERA --snapshot-only"
      echo "      scripts/hive-agent teach floor $CAMERA --snapshot <the PNG it wrote> --marks \"x,y x,y ...\"   (left to right as it lists them)"
    fi
    local a
    for a in $CAMERA_AREAS; do
      echo "$out" | grep -q "^ok      teach.areas.$a.$CAMERA " && continue
      echo "      scripts/hive-agent teach area $CAMERA $a --snapshot-only"
      echo "      scripts/hive-agent teach area $CAMERA $a --snapshot <the PNG it wrote> --polygon \"u,v u,v u,v ...\""
    done
    echo "      then: HIVE_FLEET=$PROFILE scripts/hive_up.sh --from camera"
    return 0
  fi
  ssay "$CAMERA's floor and areas ($CAMERA_AREAS) are taught for profile $PROFILE"
}

READY_OK=1
check() {  # name status detail
  if [ "$2" -eq 0 ]; then echo "    PASS $1: $3"; else echo "    FAIL $1: $3"; READY_OK=0; REASONS+=("$1: $3"); fi
}
stage_ready() {
  local out rc
  out="$(hp servers "${ROBOT_LIST[@]}" --expect 1 2>&1)"; rc=$?
  check "one execute_skill server per robot" "$rc" "$(echo "$out" | tr '\n' ';' | cut -c1-200)"
  hp status >"$RUN_DIR/ready_status.json" 2>"$RUN_DIR/ready_status.err"
  out="$("$PY" "$LIB" status "$RUN_DIR/ready_status.json" "${ROBOT_LIST[@]}" 2>&1)"; rc=$?
  echo "$out" | sed 's/^/      /'
  check "fleet_control status: every robot available" "$rc" "$(echo "$out" | grep -c '^PASS') of ${#ROBOT_LIST[@]} available$( [ "$rc" -eq 0 ] || echo "; $(echo "$out" | grep -v '^PASS' | tr '\n' ';')")"
  if track_live "$TRACKED"; then
    out="$(ontrk "$PY" "$AS/operator_tools.py" wait-loc --ok true --timeout 5 </dev/null 2>&1)"; rc=$?
    check "$TRACKED localization ok" "$rc" "$(echo "$out" | tail -1 | cut -c1-200)"
  else
    check "$TRACKED localization ok" 1 "its peer localizer is down (no live src/agent/runs/track/$TRACKED.env): --from tracked"
  fi
  if hive_health "$RUN_DIR/ready_health.json"; then
    out="$("$PY" "$LIB" health "$RUN_DIR/ready_health.json" "$PROFILE" 2>&1)"
  else
    out="FAIL exec health ready: no answer from $EXEC/api/exec/health
FAIL bridge connected: no answer from the Executive
FAIL fleet evidence: no answer from the Executive"
  fi
  local health_out=$out
  health_check() {  # display-name lib-name: one hive_up_lib health line as a check
    local line; line="$(grep -m1 -E "^(PASS|FAIL) $2:" <<<"$health_out")"
    [[ $line == PASS* ]]; check "$1" $? "${line#*: }"
  }
  health_check "the bridge connected" "bridge connected"
  local run out2
  run="$(hp describe "$CAMERA" 2>/dev/null | "$PY" -c 'import json,sys; print((json.load(sys.stdin).get("run") or {}).get("run_id") or "")' 2>/dev/null)"
  if [ -n "$run" ]; then
    out2="$(node "$HS_ROOT/scripts/bridge_conformance.mjs" --robot "$CAMERA" --run "$run" --seconds 0.5 --timeout-ms 30000 2>&1)"; rc=$?
    echo "$out2" >"$RUN_DIR/ready_bridge.log"
    check "conformance_hold round trip through Hive's bridge" "$rc" "$(echo "$out2" | tail -1 | cut -c1-200)"
  else
    check "conformance_hold round trip through Hive's bridge" 1 "no current run of $CAMERA (fleet_probe.py describe)"
  fi
  health_check "/api/exec/health ready" "exec health ready"
  health_check "gateway.fleet evidence" "fleet evidence"
}

# --------------------------------------------------------------------------------------------- the run
skip_check() {  # stage: is what a done stage started still alive (a plain re-run skips it only then)
  case "$1" in
    fleet) fleet_live || not_ready "the fleet is gone (no execute_skill server per robot or no :9090): scripts/hive_down.sh, then scripts/hive_up.sh" ;;
    observer) nav_live "$OBSERVER" || not_ready "$OBSERVER's nav stack is gone: scripts/hive_down.sh, then scripts/hive_up.sh" ;;
    hive) hive_live || not_ready "Hive is not up or not ready (tmux session hive): scripts/hive_up.sh --from hive" ;;
    tracked) { track_live "$TRACKED" && nav_live "$TRACKED"; } || say "tracked: $TRACKED's tracker or nav stack is down (the ready stage says so)" ;;
  esac
}
FROM_I=0
if [ -n "$FROM" ]; then
  FROM_I="$(stage_index "$FROM")"
  for ((i = FROM_I; i < ${#STAGES[@]}; i++)); do state_unset "DONE_${STAGES[$i]}"; done
  say "--from $FROM: stages ${STAGES[*]:$FROM_I} run again"
fi
for STAGE in "${STAGES[@]}"; do
  done_var="DONE_$STAGE"
  if [ "${!done_var-}" = 1 ]; then
    skip_check "$STAGE"
    say "== $STAGE: done in this bring-up, skipped"
    continue
  fi
  say "== $STAGE"
  "stage_$STAGE"
  case "$STAGE" in camera|ready) ;; *) state_set "$done_var" 1 ;; esac
done

if [ "$READY_OK" -eq 1 ] && [ "$CAMERA_OK" -eq 1 ]; then
  say "evidence: ${RUN_DIR#"$HS_ROOT"/}  Hive log: ${HIVE_LOG-}  UI: http://127.0.0.1:5173"
  echo "HIVE: READY"
  exit 0
fi
say "NOT READY, because:"
for r in "${REASONS[@]}"; do echo "    - $r"; done
echo "HIVE: NOT READY"
exit 1
