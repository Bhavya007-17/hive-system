# shellcheck shell=bash
# Helpers shared by this repo's scripts (Phase I1). Sourced, never run.
#
# HS_ROOT is the hive-system checkout, which is the workspace (HIVE_WS).
HS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# Pins hive-agent owns (src/agent/scripts/pins.sh: the Hive and synapse commits it is tested against) and pins this
# repo owns (scripts/rosbridge_pins.sh: the rosbridge release, its commit, the patch).
HS_AGENT_PINS=(HIVE_COMMIT SYNAPSE_COMMIT)
HS_ROSBRIDGE_PINS=(ROSBRIDGE_TAG ROSBRIDGE_TAG_COMMIT ROSBRIDGE_PATCH_SHA256)

# hs_read_pins [AGENT_PINS_FILE [ROSBRIDGE_PINS_FILE]]: set PIN_<NAME> for each of HS_AGENT_PINS from hive-agent's
# scripts/pins.sh and for each of HS_ROSBRIDGE_PINS from this repo's scripts/rosbridge_pins.sh (or the given copies).
# pins.sh lets the environment override every value, so both are sourced in an empty environment: an exported
# HIVE_COMMIT must not pass for the pin. Returns 1, with the reason on stderr, when a file is missing, does not
# source, or holds a malformed value.
hs_read_pins() {
  hs_read_pin_file "${1:-$HS_ROOT/src/agent/scripts/pins.sh}" "${HS_AGENT_PINS[@]}" \
    && hs_read_pin_file "${2:-$HS_ROOT/scripts/rosbridge_pins.sh}" "${HS_ROSBRIDGE_PINS[@]}"
}

# hs_read_pin_file FILE NAME...: set PIN_<NAME> for each NAME from FILE, sourced in an empty environment.
hs_read_pin_file() {
  local file="$1" out name value; shift
  [ -f "$file" ] || { echo "pins: no $file (is the submodule checked out?)" >&2; return 1; }
  out="$(env -i HOME="$HOME" PATH=/usr/bin:/bin bash -c '
    source "$1" >/dev/null 2>&1 || exit 1
    shift
    for n in "$@"; do printf "%s=%s\n" "$n" "${!n:-}"; done' _ "$file" "$@")" \
    || { echo "pins: $file does not source" >&2; return 1; }
  while IFS='=' read -r name value; do
    case "$name" in
      HIVE_COMMIT|SYNAPSE_COMMIT|ROSBRIDGE_TAG_COMMIT)
        [[ "$value" =~ ^[0-9a-f]{40}$ ]] || { echo "pins: $name='$value' is not a full commit" >&2; return 1; } ;;
      ROSBRIDGE_PATCH_SHA256)
        [[ "$value" =~ ^[0-9a-f]{64}$ ]] || { echo "pins: $name='$value' is not a sha256" >&2; return 1; } ;;
      ROSBRIDGE_TAG)
        [[ "$value" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "pins: $name='$value' is not a version" >&2; return 1; } ;;
    esac
    printf -v "PIN_$name" '%s' "$value"
  done <<<"$out"
}

# hs_sub_head PATH: the HEAD commit of the submodule checkout at PATH (relative to HS_ROOT). Fails when PATH is not
# a checkout of its own: an uninitialised submodule directory would otherwise answer with this repo's HEAD.
hs_sub_head() {
  local dir="$HS_ROOT/$1" top
  [ -d "$dir" ] || return 1
  top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || return 1
  [ "$(cd "$top" && pwd -P)" = "$(cd "$dir" && pwd -P)" ] || return 1
  git -C "$dir" rev-parse --verify -q HEAD
}

# hs_deb_upstream DEB: the upstream part of an installed deb's version (no epoch, no Debian revision).
hs_deb_upstream() {
  local v
  v="$(dpkg-query -W -f '${db:Status-Abbrev}|${Version}' "$1" 2>/dev/null)" || return 1
  case "$v" in ii*) ;; *) return 1 ;; esac
  v="${v#*|}"
  v="${v#*:}"
  echo "${v%-*}"
}

# hs_patch_sha FILE: sha256 of a patch from its first "--- a/" line on (ROSBRIDGE_PATCH_SHA256 hashes the same part).
hs_patch_sha() { sed -n '/^--- a\//,$p' "$1" | sha256sum | cut -d' ' -f1; }
