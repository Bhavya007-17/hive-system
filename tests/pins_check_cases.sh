#!/usr/bin/env bash
# Falsification of scripts/pins_check.sh (Phase I1): each bad case must end "PINS: FAIL" for the stated reason
# before the untouched workspace ends "PINS: OK".
#
#   tests/pins_check_cases.sh
#
# Everything happens in a scratch clone (mktemp -d) of this repo whose submodules are cloned from this checkout's
# own submodules (git -c protocol.file.allow=always submodule update): the real checkouts are only read.
# Ends "PINS CASES: OK <n>/<n>" (exit 0) or "PINS CASES: FAIL <k>/<n>" (exit 1).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP"' EXIT
WS="$TMP/ws"
G=(git -c protocol.file.allow=always -c advice.detachedHead=false)

"${G[@]}" clone -q "$ROOT" "$WS" || { echo "PINS CASES: FAIL (cannot clone $ROOT)"; exit 1; }
while read -r key path; do
  name="${key#submodule.}"; name="${name%.path}"
  git -C "$WS" config "submodule.$name.url" "$ROOT/$path"
done < <(git -C "$WS" config -f .gitmodules --get-regexp '^submodule\..*\.path$')
"${G[@]}" -C "$WS" submodule -q update --init || { echo "PINS CASES: FAIL (submodule update)"; exit 1; }

n=0; passed=0
# expect VERDICT REASON_REGEX LABEL [ENV=VALUE...]: run the scratch clone's pins_check.sh with the extra environment.
expect() {
  local want="$1" reason="$2" label="$3" out last; shift 3
  n=$((n + 1))
  out="$(env "$@" bash "$WS/scripts/pins_check.sh" 2>&1)"
  last="$(echo "$out" | tail -1)"
  if [ "$last" = "PINS: $want" ] && { [ -z "$reason" ] || echo "$out" | grep -Eq -- "$reason"; }; then
    passed=$((passed + 1)); echo "pass  $label -> $last"
  else
    echo "FAIL  $label: wanted PINS: $want${reason:+ with /$reason/}, got:"; echo "$out" | sed 's/^/      /'
  fi
  [ -z "$reason" ] || echo "$out" | grep -E -- "$reason" | head -2 | sed 's/^/      /'
}

hive_rec="$(git -C "$WS" ls-files -s -- src/hive | awk '{print $2}')"
hive_prev="$(git -C "$WS/src/hive" rev-parse "$hive_rec~1")"

# 1 a submodule one commit off
git -C "$WS/src/hive" checkout -q "$hive_prev"
expect FAIL "src/hive: checked out at $hive_prev, this repo records $hive_rec" "src/hive one commit off"
# 1b the same, with an exported HIVE_COMMIT naming the off commit (pins.sh is read in an empty environment)
expect FAIL "src/hive at $hive_prev, HIVE_COMMIT in .* is $hive_rec" "src/hive one off + exported HIVE_COMMIT" \
  HIVE_COMMIT="$hive_prev"
git -C "$WS/src/hive" checkout -q "$hive_rec"

# 2 a dirty src/hive (one tracked file changed; then one untracked file)
echo "# dirty" >>"$WS/src/hive/README.md"
expect FAIL "src/hive: working tree not clean" "src/hive tracked file changed"
git -C "$WS/src/hive" checkout -q -- README.md
touch "$WS/src/hive/untracked_probe.txt"
expect FAIL "src/hive: working tree not clean" "src/hive untracked file"
rm -f "$WS/src/hive/untracked_probe.txt"

# 3 a pins.sh copy naming another HIVE_COMMIT
sed -E "s/(HIVE_COMMIT:-)[0-9a-f]{40}/\1$hive_prev/" "$WS/src/agent/scripts/pins.sh" >"$TMP/pins_other_hive.sh"
grep -q "HIVE_COMMIT:-$hive_prev" "$TMP/pins_other_hive.sh" || { echo "PINS CASES: FAIL (could not make the pins copy)"; exit 1; }
expect FAIL "src/hive at $hive_rec, HIVE_COMMIT in $TMP/pins_other_hive.sh is $hive_prev" \
  "pins.sh copy naming another HIVE_COMMIT" PINS_FILE="$TMP/pins_other_hive.sh"

# 4 rosbridge_pins.sh naming another rosbridge tag than the installed debs (a re-pin without an apt upgrade);
#   then the real file with ROSBRIDGE_TAG exported (the file is read in an empty environment, the export is ignored)
sed -i 's/^ROSBRIDGE_TAG=.*/ROSBRIDGE_TAG=2.7.2/' "$WS/scripts/rosbridge_pins.sh"
expect FAIL "ros-jazzy-rosbridge-library is [0-9.]+, ROSBRIDGE_TAG is 2.7.2" "rosbridge_pins.sh naming 2.7.2"
git -C "$WS" checkout -q -- scripts/rosbridge_pins.sh
expect OK "ros-jazzy-rosbridge-library [0-9.]+ == ROSBRIDGE_TAG" "exported ROSBRIDGE_TAG=2.7.2 ignored" \
  ROSBRIDGE_TAG=2.7.2

# 4b ext/rosbridge_suite moved to another release tag (2.7.0) while the pins stay at 2.7.1
rb_rec="$(git -C "$WS" ls-files -s -- ext/rosbridge_suite | awk '{print $2}')"
rb_other="$(git -C "$WS/ext/rosbridge_suite" rev-parse -q --verify "refs/tags/2.7.0^{commit}")" \
  || { echo "PINS CASES: FAIL (no tag 2.7.0 in ext/rosbridge_suite)"; exit 1; }
git -C "$WS/ext/rosbridge_suite" checkout -q "$rb_other"
expect FAIL "ext/rosbridge_suite at $rb_other, ROSBRIDGE_TAG_COMMIT in scripts/rosbridge_pins.sh is $rb_rec" \
  "ext/rosbridge_suite at tag 2.7.0"
git -C "$WS/ext/rosbridge_suite" checkout -q "$rb_rec"

# 5 an uninitialised submodule (must not answer with the superproject's HEAD)
git -C "$WS" submodule -q deinit -f ext/synapse
expect FAIL "ext/synapse: not checked out" "ext/synapse deinitialised"
"${G[@]}" -C "$WS" submodule -q update --init ext/synapse

# 6 a changed rosbridge patch
sed -i '0,/^+[^+]/s/^+\([^+]\)/+ \1/' "$WS/patches/rosbridge/action-client-on-executor.patch"
expect FAIL "patch sha256 [0-9a-f]+, ROSBRIDGE_PATCH_SHA256 is" "rosbridge patch changed"
git -C "$WS" checkout -q -- patches/rosbridge/action-client-on-executor.patch

# 7 the untouched scratch clone
expect OK "" "untouched clone"

if [ "$passed" -eq "$n" ]; then echo "PINS CASES: OK $passed/$n"; exit 0; fi
echo "PINS CASES: FAIL $((n - passed))/$n"; exit 1
