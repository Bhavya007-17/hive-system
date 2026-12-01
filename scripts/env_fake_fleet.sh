# shellcheck shell=bash
# Source before anything that starts Hive's fake fleet: src/hive/ros/run_fake_fleet.sh directly, `npm run hive` in
# src/hive, or src/agent/scripts/hive_baseline.sh (Phase I1, step 3). Sourced, never run.
#
#   source scripts/env_fake_fleet.sh
#
# Pins CycloneDDS to the loopback interface, the value Hive's feature/executive sets in run_fake_fleet.sh since
# 959223b. The Hive pin (HIVE_COMMIT, b46e325) is older: its run_fake_fleet.sh sets ROS_DOMAIN_ID, LOCALHOST discovery
# and the Cyclone RMW but no interface, and passes CYCLONEDDS_URI through from the caller. Under WSL mirrored
# networking Cyclone then picks the mirrored host interface, from which a datagram to 127.0.0.1 is lost, so the fake
# fleet never discovers its own nodes. Hive is not changed here; this file supplies the one export.
#
# Delete this file when HIVE_COMMIT moves to a commit that contains 959223b; sourcing it then says so and changes
# nothing. Returns 1 only when src/hive is not checked out.
_eff_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
if ! git -C "$_eff_root/src/hive" rev-parse -q --verify HEAD >/dev/null 2>&1; then
  echo "env_fake_fleet: src/hive is not checked out (git submodule update --init src/hive)"
  unset _eff_root
  return 1
fi
if git -C "$_eff_root/src/hive" merge-base --is-ancestor 959223b HEAD >/dev/null 2>&1; then
  echo "env_fake_fleet: src/hive contains 959223b, which sets this itself: delete scripts/env_fake_fleet.sh" \
    "(nothing exported)"
else
  export CYCLONEDDS_URI='<CycloneDDS><Domain><General><Interfaces><NetworkInterface name="lo"/></Interfaces></General></Domain></CycloneDDS>'
  echo "env_fake_fleet: CYCLONEDDS_URI pinned to lo (Hive 959223b's value; src/hive $(git -C "$_eff_root/src/hive" rev-parse --short HEAD))"
fi
unset _eff_root
return 0
