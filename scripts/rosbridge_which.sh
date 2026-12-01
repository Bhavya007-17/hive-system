#!/usr/bin/env bash
# Which rosbridge_library the rosbridge listening on a port runs (Phase I1, step 2).
#
#   scripts/rosbridge_which.sh [PORT]     default 9090
#
# Finds the process listening on 127.0.0.1:PORT (ss -ltnp), then resolves rosbridge_library with that process's own
# interpreter and PYTHONPATH (from /proc/<pid>/environ), as the process did when it started.
# Ends "ROSBRIDGE :<port>: overlay <path>" (exit 0), "... stock <path>" or "... other <path>" (exit 1), or
# "ROSBRIDGE :<port>: none (<why>)" (exit 1).
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
PORT="${1:-9090}"
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "usage: scripts/rosbridge_which.sh [PORT]" >&2; exit 2; }
none() { echo "ROSBRIDGE :$PORT: none ($*)"; exit 1; }

pid="$(ss -Hltnp "sport = :$PORT" 2>/dev/null | grep -o 'pid=[0-9]*' | head -1 | cut -d= -f2)"
[ -n "$pid" ] || none "no listener visible to $(id -un)"
cmd="$(tr '\0' ' ' <"/proc/$pid/cmdline")"
exe="$(readlink "/proc/$pid/exe")"
pp="$(tr '\0' '\n' <"/proc/$pid/environ" | sed -n 's/^PYTHONPATH=//p')"
echo "pid $pid: $cmd"
echo "exe $exe"
echo "PYTHONPATH ${pp:-<unset>}" | cut -c1-400
lib="$(env -i PYTHONPATH="$pp" "$exe" -c 'import os, rosbridge_library as m; print(os.path.dirname(m.__file__))' 2>&1)" \
  || none "rosbridge_library does not import with that interpreter and path: $lib"
case "$lib" in
  "$HS_ROOT/install/rosbridge_library/"*) echo "ROSBRIDGE :$PORT: overlay $lib"; exit 0 ;;
  /opt/ros/*) echo "ROSBRIDGE :$PORT: stock $lib"; exit 1 ;;
  *) echo "ROSBRIDGE :$PORT: other $lib"; exit 1 ;;
esac
