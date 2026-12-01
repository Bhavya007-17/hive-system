# shellcheck shell=bash
# shellcheck disable=SC2034  # read by scripts/lib.sh (hs_read_pin_file), not used here
# The rosbridge pins of this workspace (Phase I1). Sourced by scripts/lib.sh in an empty environment, never run.
# No value here can be overridden from the environment: changing one is a re-pin, made by a commit to this repo.
#
# ROSBRIDGE_TAG          the rosbridge_suite release ext/rosbridge_suite is checked out at; it must equal the upstream
#                        version of the installed ros-jazzy-rosbridge-library and -server debs (an apt upgrade that
#                        moves them is a STOP: re-pin, rebuild and re-test first).
# ROSBRIDGE_TAG_COMMIT   the commit that tag names upstream (also the gitlink of ext/rosbridge_suite).
# ROSBRIDGE_PATCH_SHA256 sha256 of patches/rosbridge/action-client-on-executor.patch from its first "--- a/" line on,
#                        so the explanatory header above the diff can be edited without a re-pin.
ROSBRIDGE_TAG=2.7.1
ROSBRIDGE_TAG_COMMIT=94ac3a3a92b4e603df0e26441ce0152b484c9d57
ROSBRIDGE_PATCH_SHA256=059794606a1d3c1c12323906ccc10285920fd798f2cc16234218258a447efcc1
