#!/usr/bin/env bash
# Set up this machine for the HIVE workspace from a `git clone --recursive` of hive-system (Phase I1, step 4).
#
#   scripts/setup.sh --check   what is present and what is missing, with an install command for each; installs nothing
#   scripts/setup.sh           the check, then the steps below in order; a step that is already done is skipped
#
# It never runs sudo or apt: the --check lines carry the commands for the operator. It never writes, reads or copies
# a key: src/agent/.env and ~/.hive/providers.yaml are the operator's.
#
#   step                                                     skipped when
#   1 src/agent/.venv (--system-site-packages)               pip install --dry-run --no-index -r requirements.txt
#     + src/agent/requirements.txt                             would install nothing
#   2 knowledge/fetch.py + scripts/hive-agent index --all,   scripts/index_check.py passes (every robot of every
#     for each fleet.<profile>.yaml                            profile has an index fresh against the pins)
#   3 src/agent/scripts/build_ws.sh all                      build/<pkg>/colcon_build.rc is 0 and newer than every
#                                                              git-tracked file of the package, for all five packages
#   4 scripts/rosbridge_build.sh (the rosbridge overlay)     scripts/rosbridge_build.sh --check passes
#   5 src/agent/agenticros/build.sh                          its --verify-only passes
#   6 HIVE_CORE_PATCH=1 src/hive/bridge/scripts/build-core.sh the core's stamp names SYNAPSE_COMMIT and
#                                                              corebrum-core-rosbridge-actions.v2.patch
#   7 ~/.venvs/hive-exec + src/hive/backend/requirements.txt as step 1
#   8 npm ci in src/hive                                     node_modules/.package-lock.json is newer than
#                                                              package.json and package-lock.json
#   9 scripts/pins_check.sh, then src/agent/scripts/bootstrap_ws.sh --verify-only (always run)
#
# --check ends "SETUP CHECK: OK" (exit 0) or "SETUP CHECK: MISSING <n>" (exit 1). A full run stops at the first
# failed step and ends "SETUP: OK" (exit 0) or "SETUP: FAIL" (exit 1).
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
ROOT="$HS_ROOT"
AGENT="$ROOT/src/agent"
HIVE="$ROOT/src/hive"
AGENT_VENV="$AGENT/.venv"
EXEC_VENV="$HOME/.venvs/hive-exec"
CORE="${HIVE_BRIDGE_HOME:-$HOME/.hive-bridge}/core"
CORE_PATCH=corebrum-core-rosbridge-actions.v2.patch
WS_PKGS=(hive_interfaces hive_fake_robots hive_agent hive_car_stack hive_car_emulator)
ROS_APT="the ROS 2 apt source first: https://docs.ros.org/en/jazzy/Installation/Ubuntu-Install-Debs.html"
DEBS=(ros-jazzy-rosbridge-suite ros-jazzy-rmw-cyclonedds-cpp ros-jazzy-navigation2 ros-jazzy-nav2-bringup
      ros-jazzy-slam-toolbox ros-jazzy-rtabmap-odom python3-colcon-common-extensions build-essential python3.12-venv
      python3-opencv python3-numpy patch git tmux)
NODE_MIN=20.19.0

CHECK_ONLY=0
case "${1:-}" in
  --check) CHECK_ONLY=1 ;;
  "") ;;
  *) echo "usage: scripts/setup.sh [--check]" >&2; exit 2 ;;
esac

# The hive-agent scripts default HIVE_WS to ~/hive_ws; this checkout is the workspace wherever it was cloned.
export HIVE_WS="$ROOT"
unset VIRTUAL_ENV
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# shellcheck disable=SC1091
[ -s "$NVM_DIR/nvm.sh" ] && { set +u; source "$NVM_DIR/nvm.sh" >/dev/null 2>&1; set -u; }

# ---- check ------------------------------------------------------------------------------------------------------
missing=0
tools_missing=0   # of those, the operator's tools that no step below uses (gh)
present() { printf 'present  %s\n' "$1"; }
lack() { printf 'MISSING  %s\n         install: %s\n' "$1" "$2"; missing=$((missing + 1)); }
deb_ok() { [ "$(dpkg-query -W -f '${db:Status-Abbrev}' "$1" 2>/dev/null)" = "ii " ]; }
version_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }

run_check() {
  local os deb node p
  os="$( . /etc/os-release && echo "$ID $VERSION_ID" )"
  if [ "$os" = "ubuntu 24.04" ]; then present "Ubuntu 24.04"
  else lack "Ubuntu 24.04 (this is $os)" "use Ubuntu 24.04 (Windows: wsl --install -d Ubuntu-24.04)"; fi
  case "$(readlink -m "$ROOT")" in
    /mnt/*|*[Oo]ne[Dd]rive*) lack "workspace in the Linux filesystem ($ROOT)" "clone into ~ (e.g. ~/hive_ws), not /mnt or OneDrive" ;;
    *) present "workspace in the Linux filesystem ($ROOT)" ;;
  esac
  for p in src/agent src/hive ext/synapse ext/rosbridge_suite; do
    if hs_sub_head "$p" >/dev/null; then present "submodule $p"
    else lack "submodule $p" "git -C $ROOT submodule update --init $p"; fi
  done
  if [ -f /opt/ros/jazzy/setup.bash ] && deb_ok ros-jazzy-ros-base; then present "ROS 2 Jazzy (ros-jazzy-ros-base)"
  else lack "ROS 2 Jazzy" "$ROS_APT, then sudo apt install ros-jazzy-ros-base"; fi
  for deb in "${DEBS[@]}"; do
    if deb_ok "$deb"; then present "$deb $(dpkg-query -W -f '${Version}' "$deb")"
    else
      case "$deb" in
        ros-*) lack "$deb" "sudo apt install $deb (needs $ROS_APT)" ;;
        *) lack "$deb" "sudo apt install $deb" ;;
      esac
    fi
  done
  node="$(node -v 2>/dev/null)"; node="${node#v}"
  if [ -n "$node" ] && version_ge "$node" "$NODE_MIN"; then present "node $node (>= $NODE_MIN)"
  else lack "node >= $NODE_MIN${node:+ (found $node)}" "nvm install 22 (nvm: https://github.com/nvm-sh/nvm)"; fi
  if command -v npm >/dev/null 2>&1; then present "npm $(npm -v)"
  else lack "npm" "comes with node: nvm install 22"; fi
  if command -v pnpm >/dev/null 2>&1; then present "pnpm $(pnpm -v)"
  else lack "pnpm" "npm install -g pnpm@9.15.4 (Synapse's packageManager)"; fi
  # Any gh on PATH counts (Ubuntu's deb, GitHub's apt repo, a release binary).
  if command -v gh >/dev/null 2>&1; then present "gh $(gh --version | head -1 | cut -d' ' -f3)"
  else lack "gh (the operator's, for pushes and pull requests; no setup step uses it)" "sudo apt install gh"
    tools_missing=$((tools_missing + 1)); fi
}

if [ "$CHECK_ONLY" -eq 1 ]; then
  run_check
  if [ "$missing" -eq 0 ]; then echo "SETUP CHECK: OK"; exit 0; fi
  echo "SETUP CHECK: MISSING $missing"; exit 1
fi

# ---- steps ------------------------------------------------------------------------------------------------------
fail() { echo "FAIL  $*"; echo "SETUP: FAIL"; exit 1; }
skip() { echo "skip  $*"; }
run() { echo "run   $*"; }

echo "== check"
run_check
needed=$((missing - tools_missing))
[ "$needed" -eq 0 ] || fail "$needed prerequisite(s) missing: install them (scripts/setup.sh --check), then rerun"
if [ "$tools_missing" -eq 0 ]; then echo "ok    every prerequisite is present"
else echo "ok    every prerequisite of the steps is present ($tools_missing operator tool(s) missing, listed above)"; fi
hs_read_pins || fail "cannot read the pins"

# pip_satisfied PYTHON REQUIREMENTS: installing REQUIREMENTS into PYTHON's environment would change nothing.
pip_satisfied() {
  local out
  out="$("$1" -m pip install --dry-run --no-index -r "$2" 2>&1)" || return 1
  ! grep -q '^Would install' <<<"$out"
}

echo "== 1 src/agent/.venv"
if [ -x "$AGENT_VENV/bin/python" ] && ! grep -qx 'include-system-site-packages = true' "$AGENT_VENV/pyvenv.cfg"; then
  fail "$AGENT_VENV exists without --system-site-packages: move it away, then rerun"
fi
if [ -x "$AGENT_VENV/bin/python" ] && pip_satisfied "$AGENT_VENV/bin/python" "$AGENT/requirements.txt"; then
  skip "src/agent/.venv satisfies src/agent/requirements.txt"
else
  run "python3 -m venv --system-site-packages src/agent/.venv; pip install -r src/agent/requirements.txt"
  [ -x "$AGENT_VENV/bin/python" ] || python3 -m venv --system-site-packages "$AGENT_VENV" || fail "venv"
  "$AGENT_VENV/bin/python" -m pip install -r "$AGENT/requirements.txt" || fail "pip install (src/agent)"
fi

echo "== 2 knowledge cache and index"
if "$AGENT_VENV/bin/python" "$AGENT/scripts/index_check.py" --root "$AGENT" >/dev/null 2>&1; then
  skip "every knowledge index is fresh against the fleet pins (scripts/index_check.py)"
else
  for f in "$AGENT"/fleet.*.yaml; do
    prof="$(basename "$f" .yaml)"; prof="${prof#fleet.}"
    run "knowledge/fetch.py --profile $prof; scripts/hive-agent index --all --profile $prof"
    "$AGENT_VENV/bin/python" "$AGENT/knowledge/fetch.py" --root "$AGENT" --profile "$prof" || fail "fetch ($prof)"
    "$AGENT/scripts/hive-agent" --root "$AGENT" index --all --profile "$prof" || fail "index ($prof)"
  done
  "$AGENT_VENV/bin/python" "$AGENT/scripts/index_check.py" --root "$AGENT" || fail "index_check after indexing"
fi

echo "== 3 colcon workspace (build_ws.sh all)"
ws_built() {
  local list name path rc newer
  list="$(cd "$ROOT" && colcon list --base-paths src/hive/ros src/agent --packages-select "${WS_PKGS[@]}" 2>/dev/null)"
  [ "$(grep -c . <<<"$list")" -eq "${#WS_PKGS[@]}" ] || { echo "  colcon list did not find all of ${WS_PKGS[*]}"; return 1; }
  while read -r name path _; do
    rc="$ROOT/build/$name/colcon_build.rc"
    [ "$(cat "$rc" 2>/dev/null)" = 0 ] || { echo "  $name: no successful build"; return 1; }
    [ -f "$ROOT/install/$name/share/$name/package.xml" ] || { echo "  $name: not installed"; return 1; }
    newer="$(cd "$ROOT/$path" && git ls-files -z . | xargs -0 -r find -maxdepth 0 -newer "$rc" 2>/dev/null | head -1)"
    [ -z "$newer" ] || { echo "  $name: $path/${newer#./} is newer than its last build"; return 1; }
  done <<<"$list"
}
if ws_built; then
  skip "${WS_PKGS[*]} built after their last source change"
else
  run "src/agent/scripts/build_ws.sh all"
  bash "$AGENT/scripts/build_ws.sh" all || fail "build_ws.sh all"
fi

echo "== 4 rosbridge overlay"
if bash "$ROOT/scripts/rosbridge_build.sh" --check >/dev/null 2>&1; then
  skip "the installed overlay matches the pins (scripts/rosbridge_build.sh --check)"
else
  run "scripts/rosbridge_build.sh"
  bash "$ROOT/scripts/rosbridge_build.sh" || fail "rosbridge overlay"
fi

echo "== 5 agenticros"
if bash "$AGENT/agenticros/build.sh" --verify-only 2>&1 | tail -1 | grep -qx 'AGENTICROS BUILD: OK'; then
  skip "agenticros build verified (agenticros/build.sh --verify-only)"
else
  run "src/agent/agenticros/build.sh"
  bash "$AGENT/agenticros/build.sh" || fail "agenticros build"
fi

echo "== 6 Hive bridge core"
core_ok() {
  [ -f "$CORE/dist/transport/rosbridge/actions.js" ] || return 1
  python3 - "$CORE/package.json" "$PIN_SYNAPSE_COMMIT" "$CORE_PATCH" <<'PY'
import json, sys
path, commit, patch = sys.argv[1:]
try:
    hive = json.load(open(path, encoding="utf-8")).get("hive") or {}
except (OSError, ValueError):
    sys.exit(1)
sys.exit(0 if hive.get("synapse_commit") == commit and hive.get("patch") == patch else 1)
PY
}
if core_ok; then
  skip "$CORE is stamped Synapse ${PIN_SYNAPSE_COMMIT:0:7} + $CORE_PATCH"
else
  run "HIVE_CORE_PATCH=1 src/hive/bridge/scripts/build-core.sh"
  (cd "$HIVE" && env -u SYNAPSE_COMMIT HIVE_CORE_PATCH=1 bash bridge/scripts/build-core.sh) || fail "build-core.sh"
  core_ok || fail "the core's stamp does not name Synapse $PIN_SYNAPSE_COMMIT and $CORE_PATCH"
fi

echo "== 7 ~/.venvs/hive-exec"
if [ -x "$EXEC_VENV/bin/python" ] && pip_satisfied "$EXEC_VENV/bin/python" "$HIVE/backend/requirements.txt"; then
  skip "$EXEC_VENV satisfies src/hive/backend/requirements.txt"
else
  run "python3 -m venv ~/.venvs/hive-exec; pip install -r src/hive/backend/requirements.txt"
  [ -x "$EXEC_VENV/bin/python" ] || python3 -m venv "$EXEC_VENV" || fail "venv"
  "$EXEC_VENV/bin/python" -m pip install -r "$HIVE/backend/requirements.txt" || fail "pip install (hive-exec)"
fi

echo "== 8 npm ci (src/hive)"
hidden="$HIVE/node_modules/.package-lock.json"
if [ -f "$hidden" ] && [ "$hidden" -nt "$HIVE/package-lock.json" ] && [ "$hidden" -nt "$HIVE/package.json" ]; then
  skip "src/hive/node_modules was installed after the last package.json / package-lock.json change"
else
  run "npm ci (src/hive)"
  (cd "$HIVE" && npm ci) || fail "npm ci"
fi

echo "== 9 pins and bootstrap"
bash "$ROOT/scripts/pins_check.sh" || fail "pins_check.sh"
bash "$AGENT/scripts/bootstrap_ws.sh" --verify-only || fail "bootstrap_ws.sh --verify-only"
echo "SETUP: OK"
