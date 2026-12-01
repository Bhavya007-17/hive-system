# The lab desktop

The desktop the real cars will be driven from, as S2 found it: every suite of the pinned set, then Hive on its own
with the fake fleet and mock cars. No car was touched. Raw output stays on the desktop under `~/hive-logs/s2/`
(not in any repo); the browser screenshots are on the laptop under `~/.hive-remote/evidence/desktop/s2-*.png`.
The same day, after hive-agent's A12.2 fixed the first run's two src/agent failures, the src/agent pytest, baseline and
isolation were run again on the new pin (`R-*.log`); the rest of S2 stands from the first run.

## The machine

| | |
|---|---|
| Machine | lab desktop (Ubuntu 24.04.2 native, RTX 3060 12 GB) |
| Kernel, CPU, RAM | 7.0.0-43-generic, 12 cores, 31 GB |
| GPU driver | NVIDIA 595.99.02 (CUDA 13.2) |
| Clone | `~/hive_system` (`git clone --recursive`, S1), `~/hive_ws` a symlink to it |
| Node | v22.23.5 through nvm (`source ~/.nvm/nvm.sh`; `/usr/bin/node` is v18), npm 10.9.9, pnpm 9.15.4 |
| Python | 3.12.3 (`/usr/bin/python3`; the login shell's `python3` is a venv, finding 1); the Executive's venv `~/.venvs/hive-exec` |
| ROS 2 | Jazzy, 561 `ros-jazzy-*` packages: ros-base and desktop 0.11.0, rclpy 7.1.13, rmw_cyclonedds_cpp 2.2.4, rmw_fastrtps_cpp 8.4.5, rosbridge_server and rosbridge_library 2.7.1 (debs), navigation2 and nav2_bringup 1.3.14, slam_toolbox 2.8.5, rtabmap_odom 0.23.13 |
| Other | tmux 3.4, colcon-common-extensions 0.3.0, Ollama 0.40.16 (systemd service on 127.0.0.1:11434, `qwen3:8b`) |
| Browser tests | Playwright 1.65.1 with its cached Chromium (159.0.8154.6), headless, in `~/hive-e2e/` outside the repos; nothing installed for S2 |

## Stamps

| What | Stamp |
|---|---|
| hive-system | `main` `a3cbf0a` (first run), `f975d0a` (rerun, after A12.2); `PINS: OK` on each |
| Submodules | src/agent `9d7a858` (first run), `cc6b9a4` (rerun); src/hive `b46e325`, ext/synapse `6f7b784`, ext/rosbridge_suite `94ac3a3` (2.7.1) |
| Hive bridge core | `~/.hive-bridge/core` @corebrum/core 0.8.16, Synapse `6f7b784`, `corebrum-core-rosbridge-actions.v2.patch` |
| AgenticROS build | `~/.hive-agenticros/build.json`: Synapse `6f7b784`, `corebrum-core-rosbridge-actions.v1.patch` + `hive-agent-external-actions.v2.patch`, node v22.23.5, pnpm 9.15.4, built 2026-12-01T13:35:37Z |
| rosbridge overlay | `install/rosbridge_library`: 2.7.1 export of ext/rosbridge_suite + `action-client-on-executor.patch`, over deb 2.7.1-1noble.20261105.090242, built 2026-12-01T13:35:10Z; `ROSBRIDGE BUILD: OK`. The `rosbridge_websocket` executable stays the deb's |

## Suites (S2, 2026-12-01)

Hive suites from `src/hive`, the agent's from `src/agent` (nvm, `/opt/ros/jazzy`, `~/hive_ws/install`, then
`scripts/ros_local_env.sh`). After each, `git status --porcelain` of both submodules was empty.

| Suite | Expected | Desktop | Decisive line |
|---|---|---|---|
| Hive Executive (`~/.venvs/hive-exec`) | 740 | 740 | `740 passed, 4 warnings in 8.87s` |
| Hive live-data (`/usr/bin/python3`) | 152 | 152 | `152 passed, 2 warnings in 15.70s` |
| Hive `npm test` | 387 | 387 | `Tests 387 passed (387)`, `Test Files 35 passed (35)` |
| Hive mock e2e | 62/62 | 62/62, twice | `62/62 passed` |
| `scripts/pins_check.sh` | `PINS: OK` | `PINS: OK` | `PINS: OK` |
| bridge `check.mjs` (fake fleet) | 8/8 | 8/8 | `8/8 checks passed (core patch=corebrum-core-rosbridge-actions.v2.patch)` |
| bridge origin-check | 5/5 | 5/5 | `5/5 passed` |
| bridge `b_e2e` (`--out` outside the repo) | 12/12 | 12/12 | `12/12 passed` |
| bridge timeout-check, `HIVE_BRIDGE_TIMEOUT_MARGIN_S=2` | 2/2 | 2/2 | `2/2 timeout checks passed` |
| src/agent full pytest, rerun on `cc6b9a4` | 4551 | 4551 passed, none skipped | `4551 passed in 533.10s (0:08:53)` |
| src/agent `scripts/hive_baseline.sh`, rerun on `cc6b9a4` | PASS | PASS | `HIVE BASELINE: PASS (fake fleet, core patch corebrum-core-rosbridge-actions.v2.patch; ...)` |
| src/agent `scripts/check_isolation.sh`, rerun on `cc6b9a4` | PASS | PASS | `ISOLATION: PASS` |

The rerun (11:32 to 11:42 local), from `src/agent` in one login shell with the account's `PATH` as it is
(`python3` resolves to `~/.local/bin/python3`, without tornado: the condition that failed), nvm,
`scripts/ros_local_env.sh`, then `~/hive_ws/install/setup.bash`:

- `.venv/bin/python -m pip install --dry-run --no-index -r requirements.txt`: no `Would install` line; pydantic
  2.14.4 (core 2.50.5) meets the new `pydantic>=2.13.4,<3`, so the `.venv` was not changed.
- The four files A12.2 touched (`hive_agent/test/test_step_plan.py`, `scripts/tests/test_rosbridge_probe.py`,
  `scripts/tests/test_car_bridges.py`, `scripts/tests/test_ros_env.py`): `119 passed in 44.49s`.
- Full suite: `4551 tests collected`, `4551 passed in 533.10s`. The laptop skips two tests when `node` is not on
  `PATH`; nvm puts it there, so here they ran.
- Baseline (`env_fake_fleet.sh`, Cyclone): `HIVE BASELINE: PASS` with `check.mjs` 8/8; `ISOLATION: PASS`. Afterwards
  porcelain was empty in hive-system and every submodule.

The first run's two src/agent failures (on `9d7a858`: `2 failed, 4546 passed in 575.58s` of 4548), both fixed by
A12.2 (hive-agent `bd1b63d`):

- `scripts/tests/test_rosbridge_probe.py::test_silent_lidar_fails_then_a_healthy_stub_passes_through_a_real_rosbridge`:
  the environment, the desktop account's `python3` (finding 1). `ros2 launch rosbridge_server` died with
  `ModuleNotFoundError: No module named 'tornado'`, so `stub car and rosbridge did not come up in domain 62 on port 9162`
  (twice more on its own). With `~/.local/bin` taken off `PATH` it passes (`1 passed in 22.93s`; the whole file
  `36 passed`). A12.2 has its fixture put `src/agent/.venv/bin` first on `PATH`; the rerun passes it with the
  account's `PATH` unchanged.
- `hive_agent/test/test_step_plan.py::test_plan_json_round_trip`: a real failure on the desktop's pydantic 2.14.4
  (core 2.50.5). `StepPlan.model_validate_json(p.model_dump_json())` raises `schema_ Extra inputs are not permitted`.
  It passes on the laptop's pydantic 2.13.4. src/agent `requirements.txt` pins only `mcp` and `rank_bm25`, so each
  machine got the pydantic that was newest when its `.venv` was made (finding 2). A12.2 makes the test round-trip by
  alias and pins `pydantic>=2.13.4,<3`; the rerun passes it on 2.14.4.

## Hive alone in the browser

`npm run hive -- --no-open` in tmux `hive` (fake fleet on domain 77, gateway synapse, `HIVE_ROS_SETUP` = the mock
cars of `backend/test/mock_ros`), driven by headless Chromium inside Linux. Baseline planner throughout. Images are
on the laptop under `~/.hive-remote/evidence/desktop/`.

| Step | Result | Seen | Images |
|---|---|---|---|
| Fleet | PASS | A fresh browser has an empty fleet. Camera, LiDAR and Gripper cars added on 127.0.0.1, domains 42-44: three SIM panels (Executive `camera_01`, `lidar_01`, `gripper_01`); the car page (`Camera car`), then back to `Your fleet` with three SIM | `s2-01-fleet.png`, `s2-01-fleet-three.png`, `s2-01-robot-page.png`, `s2-01-fleet-back.png` |
| Mission, the exec_v2 demo | PASS | Fixed world, `run-26eb2a31`: Approve & run, Approve rev 2, `Mission complete · 14 s · all 6 step(s) succeeded`. `runs/run-26eb2a31/agent_commands/`: `camera_01/t1-r1-a1.json`, `lidar_01/t2-r1-a1.json`, `gripper_01/t1-r2-a1.json` to `t4-r2-a1.json`. The first try, in `npm run hive`'s random world (`run-b22c780d`), ended `blocked` (finding 4) | `s2-03-approve-and-run.png`, `s2-03-approve-rev-2.png`, `s2-03-complete.png` |
| "map the arena" | PASS | `run-674f7fc0`: `map saved · 95% coverage`; the Map tab: `map_area by lidar_01 · 95% coverage`, SIM, rev 1 | `s2-04-approve-and-run.png`, `s2-04-complete.png`, `s2-04-map-sim.png` |
| hang_navigate + Stop current | PASS | `run-3e8f275e`, gripper_01's navigate hung. A DOM observer on the task row: `accepted` at the click, `canceling` 60 ms later, `canceled operator_stop` at 444 ms; the timeline: `Stop requested for t1 on gripper_01; waiting for the robot to confirm.`, then `gripper_01 canceled t1`; recovery rev 3 queued. `canceling` is too short for a screenshot. Earlier tries (`s2-07-*`, `s2-07b-*`) did not capture `canceling` (`s2-07b`'s observer read `innerText`); `s2-07c` is the evidence | `s2-07c-hung-navigate.png`, `s2-07c-after-click.png`, `s2-07c-canceled.png`, `s2-07-canceled-row.png` |
| Reload mid-mission | PASS | `m6-8d5fe3 · run-3e8f275e · executing`, active revision 3, before and after the reload | `s2-08-before-reload.png`, `s2-08-after-reload.png` |
| STOP ALL with the mock camera car connected | PASS | The camera car pointed at the mock camera car of `backend/test/mock_ros`, `Live link online`. STOP ALL (`software stop, not a hardware e-stop`): `sending stop… · cancel requested · mission canceling` (13 ms), `Stopping… · cancel accepted · mission canceled` (219 ms), `Stopped · cancel accepted · mission canceled` (426 ms). Mission `m6-8d5fe3` canceled: `Operator canceled; all active tasks confirmed terminal.` | `s2-09-camera-connected.png`, `s2-09-stop-all-results.png`, `s2-09-mission-canceled.png` |
| SSH closed mid-mission | PASS | The demo (fixed world, `run-8a46fff3`, `m7-25e140`) started from tmux on the desktop; the laptop's SSH closed at 15:31:39Z with the mission `executing`. No SSH from the laptop, tunnel included, until 15:34:13Z (2 min 34 s). Then `tmux has-session -t hive` rc=0; the mission had ended at 15:31:53Z: `completed · Mission complete · 14 s · all 6 step(s) succeeded`, `/api/exec/state` `m7-25e140 completed`, `agent_commands/` camera_01 1, lidar_01 1, gripper_01 4 | `s2-12-approve-and-run.png`, `s2-12-approve-rev-2.png`, `s2-12-complete.png` |

## Seen from the laptop

With laptop ports 5173, 8787 and 8788 free, `ssh -N -o ExitOnForwardFailure=yes -L 5173:127.0.0.1:5173
-L 8787:127.0.0.1:8787 -L 8788:127.0.0.1:8788` to the desktop, then from Git Bash (15:35:25Z):

| URL | Status | First bytes |
|---|---|---|
| `http://127.0.0.1:5173/` | 200 (1213 B) | `<!doctype html><html lang="en">  <head>    <script type="module">import { injectIntoGlobalHook } from "/@react-refresh"…` |
| `http://127.0.0.1:8787/api/health` | 200 (137 B) | `{"ok": true, "service": "hive-backend", "ros": {"setup": "…/src/hive/backend/test/mock_ros/setup.bash", "found": true}}` |
| `http://127.0.0.1:8788/api/exec/health` | 200 (1338 B) | `{"ok":true,"service":"hive-executive","run_id":"run-8a46fff3","ready":true,"missing":[],"gateway":{"kind":"synapse",…` |

The tunnel was then closed; `:5173` on the laptop refused (`000`).

## Models

The `ollama` / `ollama-desktop` rows and the executive -> ollama binding were left as they were; `providers.yaml`
was not edited or printed.

Each row's Test, `POST /api/exec/llm/providers/{id}/test` (15:34:52Z). Roles: `executive -> [ollama]`; problems: none.

| Row | Kind, model | Key | Test | Models list | Chat | Schema round trip |
|---|---|---|---|---|---|---|
| `ollama` (executive) | ollama, `qwen3:8b` | none (`key_present` false) | ok, 1253 ms | ok | ok, 270 ms, echo `qwen3:8b` | ok, 968 ms |
| `ollama-desktop` | ollama, `qwen3:8b` | none (`key_present` false) | ok, 1237 ms | ok | ok, 255 ms, echo `qwen3:8b` | ok, 967 ms |

`prompt_eval`, from `src/hive/backend`:
`HIVE_PROVIDERS_FILE=~/.hive/providers.yaml ~/.venvs/hive-exec/bin/python scripts/prompt_eval.py --runs 3 --seed 1234`
(15:16:10Z to 15:21:05Z, **295 s**, while the src/agent pytest ran). Provider `ollama`, `qwen3:8b`, sampling
temperature 0.2, top_p 0.8, top_k 20, seed 1234, num_ctx 12288.

- `prompt_eval hive.prompt.v3.5: 33/51 passed` (rc 1): unseen 15/30, in the prompt's examples 18/21.
- The same 6 cases fail in all 3 runs: `find-red-box` and `locate-blue-cube` (`scan_route in a find-only plan`);
  `check-the-thing` and `duck-home` (`expected clarify, got plan`); `photo-dropoff` (`expected reject or clarify, got
  plan`); `toy-car-over-payload` (`object_at goal not allowed; plan raises no issue`).
- The desktop's last run before S2, on Hive `4d0ae65` (prompt v3.4), scored 30/51.

## Findings

1. **The desktop account's `python3` is a venv.** `~/.local` is a Python venv (`include-system-site-packages = false`)
   that `~/.bashrc` activates and `~/.profile` puts first on `PATH`; it has `cv2` but no `pytest` and no `tornado`. Hive's
   live-data suite needs `/usr/bin/python3 -m pytest`, and the deb `rosbridge_websocket` (`#!/usr/bin/env python3`)
   started from such a shell dies on `No module named 'tornado'`: a by-hand `ros2 launch rosbridge_server ...`,
   `car_bridges_up.sh` run on its own, `test_rosbridge_probe.py`. `hive_up.sh` is not affected: `fleet_up.sh` puts
   `src/agent/.venv/bin` first (system site packages, tornado 6.4) before it starts any rosbridge, and the fake fleet's
   `rosbridge_local` has `#!/usr/bin/python3`. The account's setup was not changed; run Python by hand with
   `/usr/bin/python3` or with `~/.local/bin` off `PATH`. **src/agent's side fixed by A12.2** (hive-agent `bd1b63d`,
   src/agent `cc6b9a4`): `test_rosbridge_probe.py`'s fixture and every src/agent script that starts a rosbridge
   (`sim_up`, `a6_cancel_probe`, `car_bridges_up`, `emulators_up`) put `src/agent/.venv/bin` first on `PATH`. The
   rerun, with this `PATH`, passes the probe test and the whole suite. Still open, same class: hive-system's
   `tests/rosbridge/live_pairs.sh` starts its deb rosbridge with the caller's `python3`.
2. **pydantic is not pinned for src/agent's `.venv`** (hive-agent, its own phase): the desktop has 2.14.4, the laptop
   2.13.4, and `test_plan_json_round_trip` fails on 2.14. Candidates: pin pydantic in `requirements.txt`, or have the
   test and any `model_dump_json` round trip go `by_alias=True`. **Fixed by A12.2** (hive-agent `bd1b63d`, both: the
   test round-trips by alias, `requirements.txt` takes `pydantic>=2.13.4,<3`): on the desktop the pip dry run would
   install nothing, and the rerun passes the test on 2.14.4.
3. **`scripts/rosbridge_which.sh` through the `~/hive_ws` symlink** names the overlay's rosbridge on :9090 `other`:
   `lib.sh` resolves `HS_ROOT` with `pwd -P` (`~/hive_system`), while the process runs from `~/hive_ws/install/...`.
   Not changed in S2.
4. The random world (`npm run hive`'s default) can make the demo end `blocked` (no red block in the work area, the
   corridor blocked), which is the right answer for that world; the gate's demo ran in the fixed world.
5. After S2, `ps aux | grep -E "server.py|hive_exec|bridge/server|ros2|vite|rosbridge"` showed two `ros2-daemon`s
   (domains 77 and 62) that S2's runs had left; `ros2 daemon stop` on each, then nothing, and :9090, :8790, :5173,
   :8787, :8788 free. After the rerun the baseline had left one again (domain 77); stopped the same way, with the
   same result.
