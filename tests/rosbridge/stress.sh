#!/usr/bin/env bash
# Run tests/rosbridge/test_stress_action_clients.py against one rosbridge_library (Phase I1, step 2, test 1).
#
#   tests/rosbridge/stress.sh stock      ROS base only (/opt/ros/jazzy): expected red, first-use goals raise the TypeError
#   tests/rosbridge/stress.sh overlay    ROS base + $HIVE_WS/install (scripts/rosbridge_build.sh): expected green
#
# Extra arguments go to unittest (e.g. TestFirstUseConcurrentGoals). The library actually imported is printed and
# checked against the choice before the result counts. System python3 (rclpy's), unittest: no pytest needed.
# Domain HIVE_STRESS_DOMAIN (default 64); HIVE_STRESS_ROUNDS (default 40). Ported from hive-agent A12's first attempt
# (a12-rosbridge-pin, f1a6fc1, rosbridge/stress.sh). Ends "STRESS <which>: PASS|FAIL".
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd -P)"
which="${1:-}"; shift || true
case "$which" in
  stock) want="/opt/ros/jazzy/lib/python3.12/site-packages/rosbridge_library" ;;
  overlay) want="$ROOT/install/rosbridge_library/lib/python3.12/site-packages/rosbridge_library" ;;
  *) echo "usage: tests/rosbridge/stress.sh stock|overlay [unittest args]" >&2; exit 2 ;;
esac
# Loopback Cyclone, LOCALHOST discovery, no inherited domain (hive-agent's, read only)
# shellcheck source=/dev/null
source "$ROOT/src/agent/scripts/ros_local_env.sh"
if [ "$which" = overlay ]; then
  [ -f "$ROOT/install/rosbridge_library/hive_overlay.json" ] \
    || { echo "STRESS: REFUSED - no overlay stamp in $ROOT/install: run scripts/rosbridge_build.sh"; exit 1; }
  set +u; source "$ROOT/install/setup.bash"; set -u
fi
lib="$(python3 -c 'import os, rosbridge_library as m; print(os.path.dirname(m.__file__))')" \
  || { echo "STRESS: REFUSED - rosbridge_library does not import"; exit 1; }
echo "rosbridge_library: $lib"
[ "$lib" = "$want" ] || { echo "STRESS: REFUSED - $which wanted $want, imported $lib"; exit 1; }
python3 "$HERE/test_stress_action_clients.py" -v "$@"
rc=$?
echo "STRESS $which: $([ $rc -eq 0 ] && echo PASS || echo "FAIL (rc $rc)")"
exit $rc
