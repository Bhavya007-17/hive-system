#!/usr/bin/env bash
# Build the patched rosbridge_library overlay into $HIVE_WS/install from an export of the ext/rosbridge_suite
# submodule, never from the submodule's own tree (Phase I1, step 2).
#
#   scripts/rosbridge_build.sh           pins, export, apply, build, stamp, verify
#   scripts/rosbridge_build.sh --check   pins and verify only: is the installed overlay current? (setup.sh)
#
# 1 pins    ext/rosbridge_suite checked out at ROSBRIDGE_TAG_COMMIT (scripts/rosbridge_pins.sh); the installed
#           ros-jazzy-rosbridge-library and -server debs at ROSBRIDGE_TAG (any other version is refused); the patch
#           at ROSBRIDGE_PATCH_SHA256.
# 2 export  git archive of ROSBRIDGE_TAG_COMMIT (the commit, not the working tree) into var/rosbridge/src (ignored).
# 3 apply   patches/rosbridge/action-client-on-executor.patch with patch(1), no fuzz; it must change exactly
#           rosbridge_library/src/rosbridge_library/internal/actions.py.
# 4 build   colcon build --base-paths var/rosbridge/src --build-base var/rosbridge/build --packages-select
#           rosbridge_library ... --cmake-args -DBUILD_TESTING=OFF, in an empty environment with only the ROS base
#           sourced, into $HIVE_WS/install.
# 5 stamp   install/rosbridge_library/hive_overlay.json: tag, commit, patch and its sha256, the installed actions.py's
#           sha256, the deb version, the build time.
# 6 verify  the stamp matches the pins and the installed actions.py; python3 under ROS base + install/setup.bash (how
#           hive-agent's fleet_up.sh starts :9090) imports the overlay; the installed package equals the stock one
#           in /opt/ros except internal/actions.py, which is the stock one with the patch applied (git apply). After
#           a build, the installed actions.py also equals the exported, patched one.
#
# Ends "ROSBRIDGE BUILD: OK" (exit 0) or "ROSBRIDGE BUILD: FAIL" (exit 1); a usage error exits 2.
# send_action_goals_in_new_thread is not touched: it stays true (rosbridge's default).
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
ROOT="$HS_ROOT"
SUB="$ROOT/ext/rosbridge_suite"
PATCH_FILE="$ROOT/patches/rosbridge/action-client-on-executor.patch"
PATCHED="rosbridge_library/src/rosbridge_library/internal/actions.py"   # in the source tree
PATCHED_REL="internal/actions.py"                                        # in the installed package
PYREL="lib/python3.12/site-packages/rosbridge_library"
VAR="$ROOT/var/rosbridge"
EXPORT="$VAR/src"
STOCK_PREFIX=/opt/ros/jazzy
PKG_INSTALL="$ROOT/install/rosbridge_library"
STAMP="$PKG_INSTALL/hive_overlay.json"
INSTALLED_ACTIONS="$PKG_INSTALL/$PYREL/$PATCHED_REL"
DEBS=(ros-jazzy-rosbridge-library ros-jazzy-rosbridge-server)
# --packages-ignore rosbridge_test_msgs and --allow-overriding rosbridge_library: as hive-agent's build (a test
# dependency in the same tree; the overlay overrides /opt/ros on purpose). --build-base var/rosbridge/build: the
# package is ament_cmake, and a CMake cache refuses a source directory other than the one it was configured from.
COLCON_ARGS=(--base-paths var/rosbridge/src --build-base var/rosbridge/build
             --packages-select rosbridge_library --packages-ignore rosbridge_test_msgs
             --allow-overriding rosbridge_library --cmake-args -DBUILD_TESTING=OFF)

say() { echo "[rosbridge] $*"; }
die() { say "$*"; echo "ROSBRIDGE BUILD: FAIL"; exit 1; }

CHECK_ONLY=0
case "${1:-}" in
  --check) CHECK_ONLY=1 ;;
  "") ;;
  *) echo "usage: scripts/rosbridge_build.sh [--check]" >&2; exit 2 ;;
esac

step_pins() {
  local have deb v sha
  hs_read_pins || die "cannot read the pins"
  have="$(hs_sub_head ext/rosbridge_suite)" || die "ext/rosbridge_suite is not checked out (git submodule update --init)"
  [ "$have" = "$PIN_ROSBRIDGE_TAG_COMMIT" ] \
    || die "ext/rosbridge_suite at $have, pinned $PIN_ROSBRIDGE_TAG_COMMIT ($PIN_ROSBRIDGE_TAG)"
  for deb in "${DEBS[@]}"; do
    v="$(hs_deb_upstream "$deb")" || die "$deb is not installed (sudo apt install ros-jazzy-rosbridge-suite)"
    [ "$v" = "$PIN_ROSBRIDGE_TAG" ] || die "$deb is $v, the pin is $PIN_ROSBRIDGE_TAG: refused (re-pin first)"
  done
  [ -f "$PATCH_FILE" ] || die "no $PATCH_FILE"
  sha="$(hs_patch_sha "$PATCH_FILE")"
  [ "$sha" = "$PIN_ROSBRIDGE_PATCH_SHA256" ] || die "patch sha256 $sha, the pin is $PIN_ROSBRIDGE_PATCH_SHA256"
  say "1 pins: ext/rosbridge_suite $PIN_ROSBRIDGE_TAG = $have; debs $PIN_ROSBRIDGE_TAG; patch sha256 ${sha:0:16}"
}

step_export() {
  rm -rf "$EXPORT" && mkdir -p "$EXPORT" || die "cannot make $EXPORT"
  git -C "$SUB" archive --format=tar "$PIN_ROSBRIDGE_TAG_COMMIT" | tar -x -C "$EXPORT" \
    || die "git archive of $PIN_ROSBRIDGE_TAG_COMMIT failed"
  [ -f "$EXPORT/$PATCHED" ] || die "the export has no $PATCHED"
  say "2 export: $PIN_ROSBRIDGE_TAG_COMMIT -> ${EXPORT#"$ROOT"/}"
}

tree_sums() { (cd "$EXPORT" && find . -type f -print0 | sort -z | xargs -0 sha256sum); }

step_apply() {
  local before after changed
  before="$(tree_sums)"
  patch -d "$EXPORT" -p1 --forward --batch --fuzz=0 --no-backup-if-mismatch -s <"$PATCH_FILE" \
    || die "the patch does not apply cleanly to $PIN_ROSBRIDGE_TAG"
  after="$(tree_sums)"
  changed="$(diff <(echo "$before") <(echo "$after") | sed -n 's|^> [0-9a-f]*  \./||p')"
  [ "$changed" = "$PATCHED" ] || die "the patch changed [$changed], not only $PATCHED"
  say "3 apply: $changed"
}

step_build() {
  say "4 build: colcon build ${COLCON_ARGS[*]} (in $ROOT)"
  env -i HOME="$HOME" PATH=/usr/bin:/bin LANG=C.UTF-8 bash -c '
    set +u; source "$1/setup.bash" || exit 1; set -u
    cd "$2" && shift 2 && colcon build "$@"' _ "$STOCK_PREFIX" "$ROOT" "${COLCON_ARGS[@]}" \
    || die "colcon build failed (see $ROOT/log/latest_build)"
}

step_stamp() {
  local deb_version actions_sha
  deb_version="$(dpkg-query -W -f '${Version}' ros-jazzy-rosbridge-library)"
  actions_sha="$(sha256sum "$INSTALLED_ACTIONS" | cut -d' ' -f1)" || die "no installed actions.py"
  python3 - "$STAMP" "$PIN_ROSBRIDGE_TAG" "$PIN_ROSBRIDGE_TAG_COMMIT" "$(basename "$PATCH_FILE")" \
    "$(hs_patch_sha "$PATCH_FILE")" "$actions_sha" "$deb_version" <<'PY' || die "cannot write the stamp"
import datetime, json, sys
path, tag, commit, patch, patch_sha, actions_sha, deb = sys.argv[1:]
stamp = {"tag": tag, "tag_commit": commit, "patch": patch, "patch_sha256": patch_sha,
         "installed_actions_py_sha256": actions_sha, "deb_version": deb,
         "built_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
         "built_by": "hive-system scripts/rosbridge_build.sh (export of ext/rosbridge_suite)"}
with open(path, "w", encoding="utf-8") as f:
    json.dump(stamp, f, indent=2)
    f.write("\n")
PY
  say "5 stamp: ${STAMP#"$ROOT"/}"
}

step_verify() {
  local stock="$STOCK_PREFIX/$PYREL" installed="$PKG_INSTALL/$PYREL" imported diffs tmp
  [ -f "$STAMP" ] || die "no stamp $STAMP: run scripts/rosbridge_build.sh"
  [ -f "$INSTALLED_ACTIONS" ] || die "no installed $INSTALLED_ACTIONS"
  python3 - "$STAMP" "$PIN_ROSBRIDGE_TAG" "$PIN_ROSBRIDGE_TAG_COMMIT" "$PIN_ROSBRIDGE_PATCH_SHA256" \
    "$INSTALLED_ACTIONS" <<'PY' || die "the stamp does not match the pins or the installed actions.py"
import hashlib, json, sys
path, tag, commit, patch_sha, actions = sys.argv[1:]
stamp = json.load(open(path, encoding="utf-8"))
problems = []
for key, want in (("tag", tag), ("tag_commit", commit), ("patch_sha256", patch_sha)):
    if stamp.get(key) != want:
        problems.append(f"stamp {key} {stamp.get(key)}, the pin {want}")
if stamp.get("installed_actions_py_sha256") != hashlib.sha256(open(actions, "rb").read()).hexdigest():
    problems.append("the installed internal/actions.py changed since the build")
for p in problems:
    print(f"[rosbridge] {p}")
sys.exit(1 if problems else 0)
PY
  imported="$(env -i HOME="$HOME" PATH=/usr/bin:/bin LANG=C.UTF-8 bash -c '
    set +u; source "$1/setup.bash" && source "$2/install/setup.bash" || exit 1
    python3 -c "import os, rosbridge_library.internal.actions as a; print(os.path.dirname(os.path.dirname(a.__file__)))"
    ' _ "$STOCK_PREFIX" "$ROOT")" || die "rosbridge_library does not import under the overlay"
  [ "$imported" = "$installed" ] || die "python3 under the overlay imports $imported, not $installed"
  diffs="$(diff -rq --exclude=__pycache__ "$stock" "$installed")"
  [ "$diffs" = "Files $stock/$PATCHED_REL and $installed/$PATCHED_REL differ" ] \
    || die "the installed package differs from the stock one in more than $PATCHED_REL: $diffs"
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/$(dirname "$PATCHED")"
  cp "$stock/$PATCHED_REL" "$tmp/$PATCHED"
  if ! ( cd "$tmp" && git apply "$PATCH_FILE" ) 2>"$tmp/apply.err" \
     || ! cmp -s "$tmp/$PATCHED" "$installed/$PATCHED_REL"; then
    say "$(cat "$tmp/apply.err" 2>/dev/null)"
    rm -rf "$tmp"; die "the installed $PATCHED_REL is not the stock one with the patch applied"
  fi
  rm -rf "$tmp"
  say "6 verify: imports $imported; equals stock $PIN_ROSBRIDGE_TAG except $PATCHED_REL = stock + the patch"
  if [ "$CHECK_ONLY" -eq 0 ]; then
    cmp -s "$EXPORT/$PATCHED" "$INSTALLED_ACTIONS" || die "the installed actions.py is not the exported, patched one"
    say "6 verify: installed actions.py == ${EXPORT#"$ROOT"/}/$PATCHED"
  fi
  cat "$STAMP"
}

step_pins
if [ "$CHECK_ONLY" -eq 0 ]; then
  step_export
  step_apply
  step_build
  step_stamp
fi
step_verify
echo "ROSBRIDGE BUILD: OK"
