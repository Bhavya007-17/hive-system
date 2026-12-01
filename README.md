# hive-system

The HIVE workspace, `~/hive_ws`, as a repo. It pins the code it runs as git submodules and holds the glue between
them: the pins check, the rosbridge overlay, the fake fleet's loopback, the machine setup and the network notes.
hive-agent and Hive each stay in their own repo; what stands between them and the real cars (one reproducible
workspace for the desktop, the rosbridge race at the seam, the bring-up) lives here.

| Path | Repo | What |
|---|---|---|
| `src/agent` | [Bhavya007-17/hive-agent](https://github.com/Bhavya007-17/hive-agent) | the instance agent, its colcon packages and `scripts/pins.sh` (`HIVE_COMMIT`, `SYNAPSE_COMMIT`) |
| `src/hive` | [eshaqam23/hive](https://github.com/eshaqam23/hive) | the Hive app, Executive and bridge (never changed from here) |
| `ext/synapse` | [Corebrum/corebrum-synapse](https://github.com/Corebrum/corebrum-synapse) | Synapse, the source of Hive's bridge core |
| `ext/rosbridge_suite` | [RobotWebTools/rosbridge_suite](https://github.com/RobotWebTools/rosbridge_suite) | tag 2.7.1, the source of the rosbridge overlay |
| `scripts/` | this repo | `pins_check.sh`, `rosbridge_pins.sh`, `rosbridge_build.sh`, `rosbridge_which.sh`, `env_fake_fleet.sh`, `setup.sh`; `hive_up.sh` and `hive_down.sh` (one command up, one down), `hive_run.sh`, `hive_up_lib.py`, `bridge_conformance.mjs` |
| `config/` | this repo | `hive_up.<profile>.env`: the operator's data `hive_up.sh` reads (robots, roles, start locations, places) |
| `patches/rosbridge/` | this repo | `action-client-on-executor.patch`, pinned by sha256 in `scripts/rosbridge_pins.sh` |
| `tests/` | this repo | `pins_check_cases.sh`; `rosbridge/`: the stress test and the live pairs of the rosbridge race; `hive_up_cases.sh` + `fixtures/watch_pose/` (saved observer maps); `i2_laptop_e2e.sh` + `i2_browser.py`, the I2 laptop end to end |
| `docs/NETWORK.md` | this repo | domains, DDS ports, peers and firewall rules for the real cars |
| `docs/RUNBOOK.md` | this repo | the desktop's runbook: start marks, stages and prompts, missions, approvals, stops, failure codes |
| `docs/DESKTOP.md` | this repo | the lab desktop: the machine, its stamps, each suite's count there, Hive alone in its browser (S2) |

## Set up a machine

Ubuntu 24.04 (native, or WSL2 with mirrored networking), in the Linux filesystem:

```bash
git clone --recursive https://github.com/Bhavya007-17/hive-system.git ~/hive_ws
cd ~/hive_ws
scripts/setup.sh --check     # present / MISSING, with the install command for each; installs nothing
#   install what is missing (it prints the sudo apt / nvm / npm lines), then:
scripts/setup.sh             # ends SETUP: OK
```

`setup.sh` runs nine steps in order and skips a step that is already done: `src/agent/.venv`, the knowledge cache and
index, `build_ws.sh all`, the rosbridge overlay, agenticros, Hive's bridge core (Synapse at `SYNAPSE_COMMIT` + the
v2 patch), `~/.venvs/hive-exec`, `npm ci` in `src/hive`, then `scripts/pins_check.sh` and hive-agent's
`scripts/bootstrap_ws.sh --verify-only`. It never runs sudo and never touches a key: `src/agent/.env` and
`~/.hive/providers.yaml` are the operator's, written by hand on each machine.

Check the pins at any time:

```bash
scripts/pins_check.sh            # PINS: OK | PINS: FAIL
scripts/rosbridge_build.sh --check
scripts/rosbridge_which.sh 9090  # which rosbridge_library the rosbridge on :9090 runs (overlay | stock)
```

## The rosbridge overlay

rosbridge 2.7.1 creates each action client on the goal's own thread, and two first goals sent at once can fail with
`Object of type 'NoneType' is not an instance of 'capsule'` (the patch header has the cause). `scripts/rosbridge_build.sh`
builds `rosbridge_library` with `patches/rosbridge/action-client-on-executor.patch` into `install/`, from an export of
`ext/rosbridge_suite` (the submodule is never patched). hive-agent's `fleet_up.sh` and `car_bridges_up.sh` source
`install/setup.bash` before they start a rosbridge, so they run the overlay with no change of their own. Tests:

```bash
tests/rosbridge/stress.sh stock                  # red: the race on /opt/ros's rosbridge_library
tests/rosbridge/stress.sh overlay                # green
tests/rosbridge/live_pairs.sh fresh stock 200    # against a running src/agent/scripts/fleet_up.sh --conformance
tests/rosbridge/live_pairs.sh fresh overlay 200
```

## Hive's fake fleet

The pinned Hive (`HIVE_COMMIT`, b46e325) does not pin its fake fleet's Cyclone DDS to loopback, and under WSL mirrored
networking the fake fleet then never discovers itself. Source `scripts/env_fake_fleet.sh` first, in the shell that
starts it (it exports `CYCLONEDDS_URI` only, and says so when Hive's pin no longer needs it).

`hive_baseline.sh` checks the fake fleet with the ros2 CLI in the caller's RMW, while `run_fake_fleet.sh` always runs
Cyclone. A shell without `RMW_IMPLEMENTATION` (a non-interactive one, or a machine whose `~/.bashrc` lacks it) gets Fast
DDS, which sees the Cyclone fleet only some of the time, so export it first:

```bash
export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp               # the fake fleet's RMW
source scripts/env_fake_fleet.sh
src/agent/scripts/hive_baseline.sh                         # HIVE BASELINE: PASS
cd src/hive && HIVE_ROS_WS=~/hive_ws npm run hive          # Hive's own run; its fake fleet defaults to ~/hive_ros_ws
```

## One command up, one down

```bash
HIVE_FLEET=laptop scripts/hive_up.sh    # fleet, observer, hive, map, watch, tracked, camera, ready
scripts/hive_down.sh                    # what that bring-up started, and nothing else
```

`hive_up.sh` ends `HIVE: READY` only when every ready check passed, else `HIVE: NOT READY` with each reason;
`--from STAGE` runs a stage again. On the laptop it refuses while `systemd-timesyncd` runs. `HIVE_FLEET=desktop`
runs in tmux session `hive_up` and waits for the operator: `docs/RUNBOOK.md`.

## Order

1. **I1** (laptop): this repo.
2. **S1-S4** (desktop, the bring-up): S1 is `git clone --recursive` + `scripts/setup.sh` on the desktop until
   `SETUP: OK`; S2-S4 follow, in order, each with its own prompt.
3. **Phase D**: the real cars (`docs/NETWORK.md` first).

`PROGRESS.md` holds one row per phase with a LAPTOP and a DESKTOP gate.

## Viewing the desktop from the laptop

```bash
ssh -N -L 5173:127.0.0.1:5173 -L 8787:127.0.0.1:8787 -L 8788:127.0.0.1:8788 hive-desk
```

Then open http://127.0.0.1:5173 on the laptop. `hive-desk` is the desktop's entry in `~/.ssh/config`.

## The pin rule

A submodule pointer moves only after the gate of the code it points at passed. `main` is the last tested set:
every commit on it is a set of pointers that passed together. See `CLAUDE.md` for the rules of this repo.
