#!/usr/bin/env bash
# Hive against the hive-agent fleet, in the foreground: the command scripts/hive_up.sh's hive stage runs in tmux
# session "hive" (Phase I2). Ctrl+C in that session stops it (scripts/hive_down.sh sends it).
#
#   scripts/hive_run.sh <hive_domain> <log_file>
#
# From src/hive: npm run hive -- --agents --no-open (car backend :8787, bridge :8790, Executive :8788, Vite :5173;
# no fake fleet: the bridge and Executive use the fleet's rosbridge on :9090). Environment: src/agent's
# ros_local_env.sh (Cyclone on the loopback; the Hive domain is local to this machine on both profiles), the
# workspace's install/setup.bash, node from nvm, ROS_DOMAIN_ID=<hive_domain>, HIVE_AGENT_ROOT=src/agent,
# HIVE_CORE_DIR (default ~/.hive-bridge/core, built by scripts/setup.sh), HIVE_DEFAULT_PLANNER (default baseline;
# the operator may pick another planner per mission in the UI). The output goes to the terminal and the log file.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -eq 2 ] || { echo "usage: hive_run.sh <hive_domain> <log_file>" >&2; exit 2; }
DOMAIN=$1 LOG=$2
case "$DOMAIN" in ''|*[!0-9]*) echo "hive_run.sh: the Hive domain must be a number, got '$DOMAIN'" >&2; exit 2 ;; esac
mkdir -p "$(dirname "$LOG")"

# shellcheck source=/dev/null
source "$HS_ROOT/src/agent/scripts/ros_local_env.sh"
set +u
# shellcheck source=/dev/null
source "$HS_ROOT/install/setup.bash"
command -v node >/dev/null 2>&1 || { [ -s "$HOME/.nvm/nvm.sh" ] && source "$HOME/.nvm/nvm.sh" >/dev/null; }
set -u
command -v npm >/dev/null 2>&1 || { echo "hive_run.sh: no npm (nvm)" | tee -a "$LOG"; exit 1; }

export ROS_DOMAIN_ID="$DOMAIN"
export HIVE_AGENT_ROOT="$HS_ROOT/src/agent"
export HIVE_CORE_DIR="${HIVE_CORE_DIR:-$HOME/.hive-bridge/core}"
export HIVE_DEFAULT_PLANNER="${HIVE_DEFAULT_PLANNER:-baseline}"
cd "$HS_ROOT/src/hive" || exit 1
{
  echo "[hive_run] $(date -u +%FT%TZ) src/hive $(git rev-parse --short HEAD) ROS_DOMAIN_ID=$ROS_DOMAIN_ID"
  echo "[hive_run] HIVE_AGENT_ROOT=$HIVE_AGENT_ROOT HIVE_CORE_DIR=$HIVE_CORE_DIR HIVE_DEFAULT_PLANNER=$HIVE_DEFAULT_PLANNER"
  echo "[hive_run] \$ npm run hive -- --agents --no-open"
} | tee -a "$LOG"
# exec keeps one foreground job in the pane, so the Ctrl+C reaches npm and the launcher's own shutdown; tee -i
# ignores that SIGINT and keeps logging the shutdown until npm closes the pipe.
exec > >(tee -ia "$LOG") 2>&1
exec npm run hive -- --agents --no-open
