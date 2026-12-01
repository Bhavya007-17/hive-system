#!/usr/bin/env bash
# One command down (Phase I2): stops what scripts/hive_up.sh started in this bring-up (var/hive_up/current.env),
# and nothing else.
#
#   scripts/hive_down.sh
#
# 1. Hive: Ctrl+C into tmux session "hive" (the launcher's own shutdown), then waits up to 30 s for :5173 :8787
#    :8788 :8790 to close (a second Ctrl+C, then the session is closed, said loudly).
# 2. The tracked car's peer localizer (src/agent track_down.sh), then the nav stacks (nav_down.sh: tracked, then
#    observer). Their last zeros reach the cars through guards that are still up.
# 3. src/agent fleet_down.sh: every instance stopped first (estop + zero twist through its car's server), the
#    supervisor and the Hive rosbridge, the guards (each sends its zeros on exit), then the car bridges (desktop) or
#    the emulators (laptop).
# 4. src/agent/arena/arena.<profile>.yaml back to its snapshot from before the bring-up (the places and routes
#    hive_up taught are kept in var/hive_up/<run>/arena.<profile>.taught.yaml).
# 5. Leftovers: every process of the chain still alive is printed with its pid. Nothing is killed that this
#    bring-up did not start (what was up before hive_up is said, and left up).
# The power switch is the only stop once a guard is gone: an ESP holds its last command.
# Last line: HIVE: DOWN (exit 0), or HIVE: DOWN INCOMPLETE (exit 1) with each reason.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -eq 0 ] || { echo "usage: scripts/hive_down.sh" >&2; exit 2; }
AGENT="$HS_ROOT/src/agent"
AS="$AGENT/scripts"
STATE_DIR="$HS_ROOT/var/hive_up"
STATE="$STATE_DIR/current.env"
HIVE_PORTS=(5173 8787 8788 8790)
PROBLEMS=()
say() { echo "[hive_down] $*"; }
problem() { say "PROBLEM: $*"; PROBLEMS+=("$*"); }
port_open() { ss -ltnH "( sport = :$1 )" 2>/dev/null | grep -q .; }
ports_open() { local p o=""; for p in "${HIVE_PORTS[@]}"; do port_open "$p" && o+=" :$p"; done; echo "$o"; }
run() { echo "    \$ $*"; "$@" 2>&1 | sed -u 's/^/      /'; return "${PIPESTATUS[0]}"; }

# Desktop: a hive_up still waiting for the operator in tmux session hive_up is ended first (it was ours).
if tmux has-session -t hive_up 2>/dev/null; then
  say "tmux session hive_up (a desktop hive_up) is open: Ctrl+C, then closed"
  tmux send-keys -t hive_up C-c 2>/dev/null; sleep 2
  tmux kill-session -t hive_up 2>/dev/null || true
fi

if [ ! -f "$STATE" ]; then
  say "no bring-up (no var/hive_up/current.env): hive_up started nothing that is still recorded, so nothing is stopped"
else
  # shellcheck source=/dev/null
  source "$STATE"
  PROFILE="${STATE_PROFILE-}"
  CONFIG="${HIVE_UP_CONFIG:-$HS_ROOT/config/hive_up.$PROFILE.env}"
  # shellcheck source=/dev/null
  [ -f "$CONFIG" ] && source "$CONFIG"
  say "bring-up ${RUN_DIR#"$HS_ROOT"/} (profile $PROFILE, started ${STATE_STARTED-?})"

  # ---------------------------------------------------------------------------------------------- 1. Hive
  if [ "${STARTED_hive-}" = 1 ]; then
    if tmux has-session -t hive 2>/dev/null; then
      say "Hive: Ctrl+C into tmux session hive"
      tmux send-keys -t hive C-c
      for _ in $(seq 1 30); do [ -z "$(ports_open)" ] && ! tmux has-session -t hive 2>/dev/null && break; sleep 1; done
      if [ -n "$(ports_open)" ] || tmux has-session -t hive 2>/dev/null; then
        say "Hive: still up after 30 s ($(ports_open)): a second Ctrl+C"
        tmux send-keys -t hive C-c 2>/dev/null
        for _ in $(seq 1 15); do [ -z "$(ports_open)" ] && break; sleep 1; done
        tmux has-session -t hive 2>/dev/null && { say "Hive: closing tmux session hive"; tmux kill-session -t hive; sleep 2; }
      fi
      o="$(ports_open)"
      [ -z "$o" ] && say "Hive: down (ports closed; log ${HIVE_LOG-})" || problem "Hive ports still open:$o"
    else
      say "Hive: tmux session hive is already gone$( [ -n "$(ports_open)" ] && echo ", but$(ports_open) are open (not this bring-up's session: left up)")"
    fi
  else
    say "Hive: not started by this bring-up$(tmux has-session -t hive 2>/dev/null && echo ' (tmux session hive is up: left up)')"
  fi

  # ---------------------------------------------------------------------------------- 2. tracker, nav stacks
  if [ "${STARTED_track-}" = 1 ]; then
    say "the peer localizer of ${TRACKED-?}"
    run bash "$AS/track_down.sh" "$TRACKED" </dev/null || problem "track_down.sh $TRACKED failed"
  fi
  for r in "${TRACKED-}" "${OBSERVER-}"; do
    [ -n "$r" ] || continue
    v="STARTED_nav_$r"
    if [ "${!v-}" = 1 ]; then
      say "the nav stack of $r"
      run bash "$AS/nav_down.sh" "$r" </dev/null || problem "nav_down.sh $r failed"
    fi
  done

  # ----------------------------------------------------------------------------------------------- 3. fleet
  if [ "${STARTED_fleet-}" = 1 ]; then
    say "the fleet: src/agent/scripts/fleet_down.sh"
    out="$(cd "$AGENT" && bash "$AS/fleet_down.sh" </dev/null 2>&1)"; rc=$?
    echo "$out" | sed 's/^/      /'
    [ "$rc" -eq 0 ] && [ "$(echo "$out" | tail -1)" = "FLEET: DOWN" ] || problem "fleet_down.sh did not say FLEET: DOWN"
  else
    say "the fleet: not started by this bring-up$(port_open 9090 && echo ' (:9090 is up: left up; src/agent/scripts/fleet_down.sh takes it down)')"
  fi

  # ----------------------------------------------------------------------------------------------- 4. arena
  if [ -n "${ARENA_FILE-}" ] && [ -f "${ARENA_SNAPSHOT-}" ]; then
    now="$(sha256sum "$ARENA_FILE" 2>/dev/null | cut -d' ' -f1)"
    if [ "$now" = "$ARENA_SHA0" ]; then
      say "arena: ${ARENA_FILE#"$HS_ROOT"/} unchanged since the bring-up started"
    else
      taught="$RUN_DIR/$(basename "$ARENA_FILE" .yaml).taught.yaml"
      cp -p "$ARENA_FILE" "$taught" && cp "$ARENA_SNAPSHOT" "$ARENA_FILE"
      if [ "$(sha256sum "$ARENA_FILE" | cut -d' ' -f1)" = "$ARENA_SHA0" ]; then
        say "arena: ${ARENA_FILE#"$HS_ROOT"/} restored to its snapshot; what this bring-up taught is in ${taught#"$HS_ROOT"/}"
      else
        problem "arena: ${ARENA_FILE#"$HS_ROOT"/} could not be restored from ${ARENA_SNAPSHOT#"$HS_ROOT"/}"
      fi
    fi
    dirty="$(git -C "$AGENT" status --porcelain 2>/dev/null)"
    [ -z "$dirty" ] && say "src/agent: working tree clean" || say "src/agent: working tree not clean (not hive_up's to change): $(echo "$dirty" | tr '\n' ';')"
  fi
  mv "$STATE" "$RUN_DIR/state.env" 2>/dev/null || rm -f "$STATE"
  say "state: var/hive_up/current.env closed (kept as ${RUN_DIR#"$HS_ROOT"/}/state.env)"
fi

# ------------------------------------------------------------------------------------------------ 5. leftovers
PAT='hive_agent|hive-agent|nav2|slam_toolbox|rosbridge|emulator|car_stack|car_bridge|cmd_guard|peer_local|track_up|nav_up|fleet_up|supervisor|controller_server|bt_navigator|map_saver|vite|hive_exec|bridge/server\.mjs|npm run hive|hive_run\.sh|scripts/hive\.mjs'
# (a tmux server's args are the command that first started it: not a process of the chain)
left="$(ps -eo pid=,pgid=,args= | grep -E "$PAT" | grep -vE -- 'grep -E|^ *[0-9]+ +[0-9]+ +tmux ' | cut -c1-200)"
o="$(ports_open)"; port_open 9090 && o+=" :9090"
if [ -n "$left" ] || [ -n "$o" ]; then
  say "LEFTOVERS (printed, not killed):"
  [ -n "$o" ] && echo "    ports still listening:$o"
  [ -n "$left" ] && echo "$left" | sed 's/^/    pid pgid args: /'
  PROBLEMS+=("leftovers of the chain are alive (above)")
else
  say "no process of the chain is left (ps), and :5173 :8787 :8788 :8790 :9090 are closed"
fi

if [ "${#PROBLEMS[@]}" -eq 0 ]; then echo "HIVE: DOWN"; exit 0; fi
for p in "${PROBLEMS[@]}"; do echo "    - $p"; done
echo "HIVE: DOWN INCOMPLETE"
exit 1
