# hive-system: rules for agents

This repo IS the HIVE workspace `~/hive_ws`. It pins the code it runs as submodules and holds the glue between them.
Read `README.md` for what it is, `PROGRESS.md` for where the phases stand and `DECISIONS.md` before changing a script.

## Map

| Path | What | Changed here? |
|---|---|---|
| `src/agent` | hive-agent (Bhavya007-17/hive-agent): agent, colcon packages, `scripts/pins.sh` (`HIVE_COMMIT`, `SYNAPSE_COMMIT`, `HIVE_DOMAIN_ID`) | never: only in hive-agent's own phases, under its own CLAUDE.md |
| `src/hive` | Hive (eshaqam23/hive) | never: not changed, committed to or pushed from anywhere in this series |
| `ext/synapse` | Synapse (Corebrum/corebrum-synapse) at `SYNAPSE_COMMIT` | never |
| `ext/rosbridge_suite` | rosbridge_suite at tag `ROSBRIDGE_TAG` = the installed debs' version | never |
| `patches/rosbridge/action-client-on-executor.patch` | this repo's rosbridge patch; sha256 of the diff = `ROSBRIDGE_PATCH_SHA256` | the diff only with a new `ROSBRIDGE_PATCH_SHA256`; the header above it freely |
| `scripts/rosbridge_pins.sh` | `ROSBRIDGE_TAG`, `ROSBRIDGE_TAG_COMMIT`, `ROSBRIDGE_PATCH_SHA256`, read in an empty environment | a re-pin: its own commit, rebuilt and re-tested |
| `scripts/lib.sh` | helpers: read both pin files in an empty environment, a submodule's HEAD, a deb's upstream version, the patch sha | |
| `scripts/pins_check.sh` | every pin; `PINS: OK\|FAIL` | |
| `scripts/rosbridge_build.sh` | the rosbridge overlay into `install/` from an export of `ext/rosbridge_suite`; `ROSBRIDGE BUILD: OK\|FAIL` | |
| `scripts/rosbridge_which.sh` | which `rosbridge_library` the rosbridge on a port runs | |
| `scripts/env_fake_fleet.sh` | sourced before Hive's fake fleet starts: `CYCLONEDDS_URI` on loopback (Hive 959223b's value) | delete it when `HIVE_COMMIT` contains 959223b |
| `scripts/setup.sh` | a machine from a recursive clone; `SETUP: OK\|FAIL`, `--check` installs nothing | |
| `scripts/hive_up.sh` | one command up (I2): stages fleet, observer, hive, map, watch, tracked, camera, ready; `HIVE: READY\|NOT READY`; `--from STAGE`; state in `var/hive_up/current.env` | |
| `scripts/hive_down.sh` | one command down: what the bring-up started, in order; leftovers printed, never killed; `HIVE: DOWN\|DOWN INCOMPLETE` | |
| `scripts/hive_run.sh` | Hive in tmux session `hive` (`npm run hive -- --agents --no-open`, `HIVE_DEFAULT_PLANNER` baseline) | |
| `scripts/hive_up_lib.py` | hive_up's arena reader (start_poses, zones, routes, teach only), caps, and `watch-pose` (observer_place's ranking with hive-agent's own functions, read only, plus the band-edge rule) | the band-edge rule moves to hive-agent's observer_place when its phase fixes it |
| `tests/fixtures/watch_pose/` | saved laptop observer maps, each with its observer_place document, for `watch-pose`'s cases | |
| `scripts/bridge_conformance.mjs` | one conformance_hold round trip through Hive's bridge; `BRIDGE ROUND TRIP: OK\|FAIL` | |
| `config/hive_up.<profile>.env` | the operator's data for hive_up | the operator's |
| `tests/pins_check_cases.sh` | the bad cases of `pins_check.sh`, in a scratch clone | |
| `tests/rosbridge/` | `stress.sh` + `test_stress_action_clients.py` (stock red, overlay green); `live_pairs.sh` + `pairs.mjs` (K goal pairs against the conformance fleet) | |
| `tests/hive_up_cases.sh` | hive_up and hive_down's refusals and lib cases, offline; `HIVE_UP CASES: OK n/n` | |
| `tests/i2_laptop_e2e.sh`, `tests/i2_browser.py` | the I2 laptop end to end (emulated cars, headless browser) | |
| `docs/NETWORK.md` | domains, DDS ports, peers, firewall rules for the real cars | |
| `docs/RUNBOOK.md` | the desktop's runbook | |
| `build/ install/ log/` | colcon, ignored | |
| `var/` | the overlay's source export and build base, test runs (`var/runs/`), ignored | |
| `dev/` | A8's Hive clone: left alone and ignored | never |
| `fixtures/` | data hive-agent phases wrote into the workspace, ignored | |

## Rules

- **Never** commit inside a submodule, modify a submodule's working tree, push to hive-agent or Hive, or put a key in
  this repo. `src/agent/.env` and `~/.hive/providers.yaml` are the operator's: no script reads, writes or copies them.
- Each submodule stays clean at its pinned commit. `scripts/pins_check.sh` refuses a dirty one. The rosbridge patch is
  applied to an export under `var/`, never inside `ext/rosbridge_suite`.
- **The pin rule.** A submodule pointer moves only after the gate of the code it points at passed. `main` is the last
  tested set. A pointer move is its own commit, and `scripts/pins_check.sh` passes on it.
- Ask before sudo or apt, and before creating or pushing a GitHub repo. `setup.sh` never runs either: `--check`
  prints the install commands.
- Falsification first: every check refuses a bad case before it passes a real one. Raw output at the gate.
- One `DECISIONS.md` line per non-obvious choice. One `PROGRESS.md` row per phase, LAPTOP and DESKTOP gates.
- Commits: `type: description` (feat, fix, refactor, docs, test, chore, perf, ci).
- `hive_up.sh` and `hive_down.sh` never read emulator truth, never start emulators on the desktop profile, never
  print READY while a robot is unavailable, and never approve a real-car plan without a MOTION REQUEST and "go".
  Only the laptop harness (`tests/i2_*`) touches an emulator, to lay and lift the operator's floor marks.

## Laptop notes (Windows + WSL2 Ubuntu-24.04)

- Run scripts as files inside WSL (`wsl -d Ubuntu-24.04 -- bash <script>`); a file written through
  `\wsl.localhost\...` loses its exec bit: `chmod +x` inside WSL.
- git inside WSL has no credential helper for GitHub: push from Windows (Git Bash,
  `git -c safe.directory=* -C //wsl.localhost/Ubuntu-24.04/home/<user>/hive_ws push`).
- Run `git status` inside WSL: Windows git over `\wsl.localhost` reports files dirty that are not.
- Non-interactive WSL shells have no ROS and no nvm: the scripts source what they need themselves.
