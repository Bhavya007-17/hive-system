#!/usr/bin/env bash
# Check every pin of the workspace (Phase I1).
#
#   scripts/pins_check.sh
#
#   1 .gitmodules declares exactly src/agent, src/hive, ext/synapse and ext/rosbridge_suite, and each checkout is
#     the commit this repo records for it (the gitlink in the index, which is HEAD's unless a pointer move is
#     staged) with a clean working tree (git status --porcelain, untracked files included);
#   2 src/hive == HIVE_COMMIT and ext/synapse == SYNAPSE_COMMIT of src/agent/scripts/pins.sh, read in an empty
#     environment (pins.sh lets the environment override every value);
#   3 rosbridge (scripts/rosbridge_pins.sh, this repo's): ext/rosbridge_suite == ROSBRIDGE_TAG_COMMIT, the tag
#     ROSBRIDGE_TAG in that clone names the same commit, and ROSBRIDGE_TAG == the upstream version of the installed
#     ros-jazzy-rosbridge-library and ros-jazzy-rosbridge-server debs (any other version is refused);
#   4 patches/rosbridge/action-client-on-executor.patch hashes (from its first "--- a/" line) to
#     ROSBRIDGE_PATCH_SHA256.
#
# Ends "PINS: OK" (exit 0) or "PINS: FAIL" (exit 1). PINS_FILE reads another copy of hive-agent's pins.sh (the
# tests use it).
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
ROOT="$HS_ROOT"
PINS_FILE="${PINS_FILE:-$ROOT/src/agent/scripts/pins.sh}"
PATCH_FILE="$ROOT/patches/rosbridge/action-client-on-executor.patch"
SUBMODULES=(src/agent src/hive ext/synapse ext/rosbridge_suite)
ROSBRIDGE_DEBS=(ros-jazzy-rosbridge-library ros-jazzy-rosbridge-server)

fail=0
bad() { echo "FAIL  $*"; fail=1; }
good() { echo "ok    $*"; }
verdict() { if [ "$fail" -eq 0 ]; then echo "PINS: OK"; exit 0; else echo "PINS: FAIL"; exit 1; fi; }

# 1 recorded commit, clean tree
declared="$(git -C "$ROOT" config -f "$ROOT/.gitmodules" --get-regexp '^submodule\..*\.path$' 2>/dev/null \
  | awk '{print $2}' | sort | tr '\n' ' ')"
wanted="$(printf '%s\n' "${SUBMODULES[@]}" | sort | tr '\n' ' ')"
if [ "$declared" = "$wanted" ]; then good "submodules: ${SUBMODULES[*]}"
else bad "submodules in .gitmodules: [${declared% }], expected [${wanted% }]"; fi

for p in "${SUBMODULES[@]}"; do
  rec="$(git -C "$ROOT" ls-files -s -- "$p" | awk '$1 == "160000" {print $2}')"
  if [ -z "$rec" ]; then bad "$p: no gitlink recorded in this repo"; continue; fi
  if ! have="$(hs_sub_head "$p")"; then bad "$p: not checked out (git submodule update --init $p)"; continue; fi
  dirty="$(git -C "$ROOT/$p" status --porcelain 2>&1)"
  if [ "$have" != "$rec" ]; then bad "$p: checked out at $have, this repo records $rec"
  elif [ -n "$dirty" ]; then bad "$p: working tree not clean at $have: $(echo "$dirty" | head -5 | tr '\n' ' ')"
  else good "$p at $have = recorded, clean"; fi
done

# 2 hive-agent's pins
if ! hs_read_pins "$PINS_FILE"; then bad "cannot read the pins ($PINS_FILE, scripts/rosbridge_pins.sh)"; verdict; fi
pin_eq() {  # PATH NAME VALUE FILE
  local have
  have="$(hs_sub_head "$1")" || { bad "$1: not checked out"; return; }
  if [ "$have" = "$3" ]; then good "$1 == $2 ($3)"
  else bad "$1 at $have, $2 in $4 is $3"; fi
}
pin_eq src/hive HIVE_COMMIT "$PIN_HIVE_COMMIT" "$PINS_FILE"
pin_eq ext/synapse SYNAPSE_COMMIT "$PIN_SYNAPSE_COMMIT" "$PINS_FILE"

# 3 rosbridge: commit, tag, installed debs
pin_eq ext/rosbridge_suite ROSBRIDGE_TAG_COMMIT "$PIN_ROSBRIDGE_TAG_COMMIT" scripts/rosbridge_pins.sh
tagc="$(git -C "$ROOT/ext/rosbridge_suite" rev-parse -q --verify "refs/tags/$PIN_ROSBRIDGE_TAG^{commit}" 2>/dev/null)"
if [ "$tagc" = "$PIN_ROSBRIDGE_TAG_COMMIT" ]; then good "ext/rosbridge_suite tag $PIN_ROSBRIDGE_TAG names $tagc"
else bad "ext/rosbridge_suite tag $PIN_ROSBRIDGE_TAG names ${tagc:-nothing (tag missing)}, pinned $PIN_ROSBRIDGE_TAG_COMMIT"; fi
for deb in "${ROSBRIDGE_DEBS[@]}"; do
  if ! v="$(hs_deb_upstream "$deb")"; then bad "$deb is not installed (sudo apt install ros-jazzy-rosbridge-suite)"
  elif [ "$v" = "$PIN_ROSBRIDGE_TAG" ]; then good "$deb $v == ROSBRIDGE_TAG"
  else bad "$deb is $v, ROSBRIDGE_TAG is $PIN_ROSBRIDGE_TAG: the pin must equal the installed version"; fi
done

# 4 the patch
if [ ! -f "$PATCH_FILE" ]; then bad "no $PATCH_FILE"
else
  sha="$(hs_patch_sha "$PATCH_FILE")"
  if [ "$sha" = "$PIN_ROSBRIDGE_PATCH_SHA256" ]; then good "patch sha256 $sha == ROSBRIDGE_PATCH_SHA256"
  else bad "patch sha256 $sha, ROSBRIDGE_PATCH_SHA256 is $PIN_ROSBRIDGE_PATCH_SHA256"; fi
fi

verdict
