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

## The whole system on emulated cars (S3, 2026-12-01), EMULATED

Everything in this section is **EMULATED**: no real car, nothing on domains 42-45. hive-system `5c98ea4` (submodules
agent `cc6b9a4`, Hive `b46e325`, Synapse `6f7b784`), `HIVE_FLEET=laptop` on the desktop: the emulators' cars
camera_01, lidar_01 and gripper_01 on domains 91-93 (rosbridges :9091-:9093), Hive on domain 77. Baseline planner
throughout; the agent LLM (keyless Ollama `qwen3:8b`) was not called. Long steps ran in desktop tmux, the browser was
headless Chromium (Playwright) in tmux `s3browser`. Raw output is in the desktop's `~/hive-logs/s3/`. Images and run
exports are on the laptop under `~/.hive-remote/evidence/desktop/s3-*`, with a sha256 for each file in
`s3-SHA256SUMS.txt`. The 21 files' sha256 are the same on the desktop and the laptop.

### Transport

`src/agent/scripts/fleet_up.sh --conformance --robot camera_01 --robot lidar_01 --robot gripper_01` and
`node src/hive/bridge/server.mjs`, each in tmux, :9090 free first. Then `src/agent/scripts/check_real.mjs --via
bridge`:

```
PASS  success: conformance_hold completes
PASS  feedback: progress messages reach the client, "accepted" first
PASS  terminal status: rosbridge GoalStatus exposed to caller
PASS  rejection: goal rejected by server is distinguishable
PASS  abort: failed skill returns aborted with HIVE error
PASS  targeted cancel: only the addressed goal is canceled
PASS  cancel isolation: concurrent goal on another robot unaffected
PASS  concurrency: two robots execute in parallel
8/8 checks passed (mode checks, via bridge, core patch=corebrum-core-rosbridge-actions.v2.patch)
```

`--rejections`: `6/6 checks passed (mode rejections, via core, core patch=corebrum-core-rosbridge-actions.v2.patch)`
(stale run, wrong robot, unsupported skill, busy, duplicate attempt, and the hanging goal ends canceled). Bridge
stopped, `fleet_down.sh`: `FLEET: DOWN`, :9090 free, no emulator or rosbridge process.

### Bring-up and missions

| Step | Result | Seen | Images |
|---|---|---|---|
| `scripts/hive_up.sh` | PASS after a desktop camera teach | The first run ended `HIVE: NOT READY` at the camera stage (16:59:03Z): the committed teach names laptop-only images (S3 finding 1). Taught on the desktop from the emulator's world (below), then `hive_up.sh --from camera`: `HIVE: READY` (17:19:53Z, `var/hive_up/20261201T165414Z`). All 7 ready checks PASS, among them `gateway.fleet evidence: gateway.fleet evidence emulated, profile laptop wants emulated` and `conformance_hold round trip through Hive's bridge: BRIDGE ROUND TRIP: OK 524 ms`. The map stage's "map the arena" mission was `m1-62db30`, "Mapped arena: 98% coverage (lidar_01)". The Map tab shows `map_area by lidar_01 · 98% coverage`, tagged EMULATED, `98% known`, rev 1 | `s3-02-map.png` |
| Fleet panels | PASS | Camera, LiDAR and Gripper RC Car: each panel shows `EMULATED`, `idle · battery unknown` | `s3-03-fleet.png` |
| "find the red block" | PASS | `run-6df2972c`, `m2-26a61e completed`: `Mission complete · 2 s · all 1 step(s) succeeded`, `Found red_block_1 in pickup_zone.` | `s3-04-find-awaiting-approval.png`, `s3-04-find-complete.png`, `s3-04-find-export.json` |
| "pick up the red block" | PASS | `run-e3000554`, `m3-8e6ca7 completed`: Approve & run, Approve rev 2, `Mission complete · 46 s · all 4 step(s) succeeded`. The possession record is held in the Executive's world memory and appears in the run export as `world.objects[0]`: `red_block_1`, label `red_block`, `held_by gripper_01`, `source gripper_01`, `location_id pickup_zone`, evidence `obs-1` and attempt `2.t2.a1-5baa`, fresh. The timeline (seq 55) has `Possession confirmed: gripper_01 holds red_block_1.` | `s3-05-pick-awaiting-approval.png`, `s3-05-pick-complete.png`, `s3-05-pick-export.json` |
| "bring the red block to the drop-off zone" (first try at Stop current) | blocked, by design | `m4-090b81`: `Continuation proposal is not executable: No eligible robot for binding 'carrier' (camera_01: cannot reach pickup_zone; gripper_01: place location dropoff_zone not listed in the fleet report; lidar_01: cannot reach pickup_zone).` (S3 finding 3) | `s3-06a-bring-blocked.png` |
| "map the arena" (second try) | refused, by design | `m5-f3281f`, `run-733fdfa8`: `lidar_01: map_area not ready in the fleet report (observer_lease: gripper_01 holds this robot's observer lease (epoch 1): this robot tracks it and must stand still; the lease ends with scripts/track_down.sh gripper_01)` (S3 finding 4) | `s3-06b-map-refused.png` |
| Stop current on a running agent task | PASS (cancel); the recovery was refused | The block was re-placed with a new bring-up (`var/hive_up/20261201T172949Z`, `HIVE: READY` 17:34:42Z). "pick up the red block": `run-2eee6d55`, `m2-de1f21`. Stop current was clicked on T1 `navigate_to` (gripper_01) at 17:35:01.376Z. The task row showed `canceling` at 6 ms and `queued` (recovery rev 3) at 218 ms. Timeline: `Stop requested for t1 on gripper_01; waiting for the robot to confirm.`, `gripper_01 canceled t1`, `t1 canceled; new dispatch stopped, other active tasks keep running.` The agent confirmed in its instance log: `[gripper_01.hive_agent_instance]: 2.t1.a1-d017: canceled (canceled)` (17:35:01Z). Baseline's recovery rev 3 passed validation, but its approval was refused: `gripper_01 location unknown: the fleet reports none, so travel to pickup_zone has no known start.` (S3 finding 5). Rev 3 was rejected: `rejected · Operator rejected revision 3.` | `s3-06-stop-awaiting-approval.png`, `s3-06-stop-running.png`, `s3-06-stop-after-stop.png`, `s3-06-stop-recovery-awaiting-approval.png`, `s3-06c-approval-refused.png`, `s3-06d-rejected.png`, `s3-06-stop-export.json` |
| SSH closed mid-mission | tmux PASS; the mission did not finish (FAIL) | The block was re-placed with a full `hive_down` and `hive_up`: `--from tracked` after the tracked car moved is refused on the laptop profile. New bring-up `var/hive_up/20261201T173954Z`, `HIVE: READY` 17:45:13Z. "pick up the red block" (`run-30b1cede`, `m2-52c685`) started from tmux `s3drop` at 17:45:25Z. The laptop's last SSH ended at 17:45:34Z. At 17:47:48Z the laptop had no `ssh.exe` and no tunnel port listening. Reconnected at 17:47:57Z, after 2 min 23 s: `tmux has-session` rc=0 for `up`, `hive`, `s3browser` (the browser driver) and `s3drop`. While the laptop was away, T1 `navigate_to` succeeded (17:45:57Z), then T2 `pick_object` failed at 17:46:08Z: `NOT_ARRIVED - after the final approach red_block_1 is -0.012 m ahead of the jaw centre and +0.067 m across (tolerances 0.02, 0.045)` (S3 finding 6). Recovery rev 3 (`pick_object` again) passed validation, then its approval was refused: `gripper_01 would be at an unknown location but red_block_1 is observed at pickup_zone.` (S3 finding 5). `/api/exec/state` stayed `m2-52c685 awaiting_approval`, rev 3 `invalid`, until `hive_down`. Not rerun: this is not a KNOWN_FLAKES entry. The export came from `/api/exec/export` because the page has no Export run button before an outcome | `s3-07-drop-awaiting-approval.png`, `s3-07-drop-complete.png` (rev 3 and the refusal), `s3-07-drop-export.json` |

### Camera teach on the desktop

The teach was done on the desktop, from the emulator's world ground truth (as `a11_selfcheck.sh` does). Nothing was
copied from the laptop. Each of the three bring-ups ran the operator's teach commands:

- **Floor.** 7 marks laid in the emulator world at arena `2.6,2.75 3.2,2.85 3.7,2.6 3.8,2.25 2.9,2.3 3.5,2.05
  3.1,2.0`, then removed. Result: `RMS 1.59 px (perception.floor.max_reprojection_px 2.5)`.
- **Areas.** The arena's pickup_zone and work_area rectangles, projected through the taught floor homography and clipped
  to the 640x480 image (S3 finding 2):
  - pickup_zone `522,193 443,171 244,170 190,193`;
  - work_area `0,256 639,246 639,180 568,170 223,168 0,239`.

Then `hive_up.sh --from camera` gave `HIVE: READY` each time.

After each `hive_down`:

- `src/agent/arena/arena.laptop.yaml` was restored to its snapshot. Its sha256 was `efc26eba301582ec…`, the same as
  src/agent `HEAD`.
- src/agent's porcelain went from ` M arena/arena.laptop.yaml` to empty.
- The bring-up's teach was kept in `var/hive_up/<run>/arena.laptop.taught.yaml`. The teach images stay in the ignored
  `src/agent/runs/teach/laptop/camera_01/`.

So the desktop teach does not persist, and nothing was committed in src/agent.

### Timeouts

`src/agent/.venv/bin/python scripts/timeouts_check.py --profile laptop` (rc 0):

```
timeouts_check: catalog git b46e3252734c (b46e3252734c9b892b7fb4a040e640fbb18435e2) backend/hive_exec/catalog.py
profile  robot       skill           bound_s timeout_s  verdict      note
laptop   camera_01   capture_image      39.0      60.0  PASS         A4 formula, attempt_budget 1
laptop   camera_01   inspect_area       39.0      60.0  PASS         A4 formula, attempt_budget 1
laptop   lidar_01    map_area          456.0     480.0  PASS         area arena: time_budget_s 150 + the longest tail + the final save
laptop   lidar_01    navigate_to       185.0     240.0  PASS         A4 formula on a stand-in place, attempt_budget 1
laptop   lidar_01    scan_route         43.3      60.0  PASS         A4 formula, attempt_budget 1
laptop   gripper_01  navigate_to       212.0     240.0  PASS         A4 formula on a stand-in place, attempt_budget 1
laptop   gripper_01  pick_object       297.2     300.0  PASS         every plan of one attempt, each loop at its most
laptop   gripper_01  place_object       77.7     120.0  PASS         every plan of one attempt, each loop at its most
laptop   sim_amr_01  capture_image      37.7      60.0  PASS         A4 formula, attempt_budget 1
laptop   sim_amr_01  inspect_area       37.7      60.0  PASS         A4 formula, attempt_budget 1
laptop   sim_amr_01  scan_route         55.0      60.0  PASS         A4 formula, attempt_budget 1
timeouts_check: PASS (11 served skills)
```

What the agents actually ran in S3, from every src/agent attempt log of the day (`runs/*/*.jsonl`, from 16:00Z). A
duration runs from the log's first record to its outcome record. None is above 80 % of its catalog `timeout_s`:

| Robot | Skill | Runs | Max s | timeout_s | % used | Flag |
|---|---|---|---|---|---|---|
| camera_01 | inspect_area | 5 (5 succeeded) | 0.6 | 60 | 1.0 | |
| lidar_01 | scan_route | 4 (4 succeeded) | 1.0 | 60 | 1.6 | |
| lidar_01 | map_area | 3 (3 succeeded, one per bring-up) | 103.1 | 480 | 21.5 | |
| lidar_01 | navigate_to | 3 (3 succeeded, hive_up's goals) | 0.8 | 240 | 0.3 | |
| gripper_01 | navigate_to | 3 (2 succeeded, 1 canceled with no outcome record) | 23.6 | 240 | 9.8 | |
| gripper_01 | pick_object | 2 (1 succeeded, 1 NOT_ARRIVED) | 18.0 | 300 | 6.0 | |

### Stop

`scripts/hive_down.sh` (18:01:14Z to 18:01:35Z, rc 0) printed:

- `EMULATORS: DOWN`, `CAR STACK: DOWN` and `FLEET: DOWN`;
- the arena line: `restored to its snapshot; what this bring-up taught is in var/hive_up/20261201T173954Z/arena.laptop.taught.yaml`;
- `src/agent: working tree clean`;
- `no process of the chain is left (ps), and :5173 :8787 :8788 :8790 :9090 are closed`;
- `HIVE: DOWN`.

My tmux sessions were closed after it. Then (18:01:47Z):

- `ps aux | grep -E "server.py|hive_exec|bridge/server|ros2|vite|rosbridge|emulator|_ros2_daemon"` matched nothing.
- None of :9090 :8790 :5173 :8787 :8788 :9091 :9092 :9093 was listening.
- No tmux server was running.
- No `ros2 daemon` was left, so none needed stopping.

### S3 findings (EMULATED)

1. **A fresh clone on the laptop profile cannot reach READY.** The committed camera teach
   (`arena/arena.laptop.yaml`, `teach.areas.*.camera_01`) points at images such as
   `runs/teach/laptop/camera_01/pickup_zone_20261126T021531Z.png`. Those images are gitignored and exist only on the
   laptop. So `hive_up.sh` stops at the camera stage: `camera: NOT READY: checked, never taught here`.
   - The desktop passes only after an operator teach on the machine.
   - Candidates:
     - hive_up teaches from the emulator's ground truth when the profile is emulated;
     - or the teach does not depend on images that are not in the repo.
2. **The desktop teach is lost at every `hive_down`.** hive_down restores `arena.laptop.yaml` from its snapshot, which
   is right for the tracked file. So each bring-up on the desktop needs a new teach: three in S3.
   - There is no ground-truth helper for area polygons. a11_selfcheck lays floor marks; the polygons here were
     computed by hand from the arena's zone rectangles and the floor homography (`~/hive-logs/s3/zone_px.py`).
3. **Baseline's delivery cannot run on the laptop profile.** Its delivery place is dropoff_zone, which is not a place
   gripper_01's fleet report lists for `place_object`. The report lists only camera-verifiable places (pickup_zone,
   work_area). So "bring the red block to the drop-off zone" ends `blocked`.
4. **"map the arena" is refused while the tracked stage holds lidar_01** as gripper_01's observer. This follows from
   the lease; the operator runs `scripts/track_down.sh gripper_01` first.
5. **After a cancel or a failed pick, the recovery can never be approved.** After Stop current on gripper_01's
   `navigate_to`, or after a failed `pick_object`, the fleet reports gripper_01's `location_id` as null.
   - Baseline's recovery revision passes validation when it is proposed. `approve()` then refreshes the robot states,
     re-validates, and refuses (`State changed since validation; re-plan required (stale approval).`).
   - The mission then sits in `awaiting_approval` with an `invalid` revision until the operator rejects it.
   - Seen twice, in `m2-de1f21` and `m2-52c685`.
   - Inferred, not verified in code: the proposal is validated against robot states taken before the
     cancel or failure. A recovery cannot start from an unknown location.
6. **`pick_object` NOT_ARRIVED, gripper_01.** The failure was `+0.067 m across (tolerance 0.045)` after a successful
   `navigate_to` to pickup_zone (`run-30b1cede`, attempt `2.t2.a1-2ee8`).
   - It is 1 of the 2 picks in S3. The other, `run-e3000554`, started from almost the same pose and passed.
   - The failed attempt arrived at yaw 1.390 against 1.301, did not log a turn toward the block, and its yaw drifted
     from 1.29 to 1.22 over the final approach.
   - Not in hive-agent KNOWN_FLAKES.
7. `src/agent/scripts/fleet_up.sh --conformance` without `--robot` also starts sim_amr_01, which needs Gazebo. S3 used
   `--robot` for each of the three cars.

### S3 rerun on the A12.3 pin (2026-12-01), EMULATED

Everything here is **EMULATED**, as in S3. hive-system `c958ddd` (submodules agent `448f055`, Hive `b46e325`, Synapse
`6f7b784`, rosbridge `94ac3a3`), `PINS: OK` on the desktop. `HIVE_FLEET=laptop`, Baseline planner, no LLM call. Raw
output is in the desktop's `~/hive-logs/s3r/`. Images, run exports, the truth recording, the attempt logs and the
bring-up logs are on the laptop under `~/.hive-remote/evidence/desktop/s3r-*`: 35 files, each with its sha256 in
`s3r-SHA256SUMS.txt`. `sha256sum -c` gives 35 of 35 OK on both machines.

**Result: PASS on mission try 1 of 3.** No SSH was open during gripper_01's pick, and tmux survived. The mission
completed with all 4 steps succeeded.

#### Bring-ups

Three bring-ups, of the cap of 4. A failed bring-up did not use up a mission try. After each failed one,
`scripts/hive_down.sh` restored the arena (src/agent porcelain empty) and closed the ports, and the next bring-up
started from scratch.

| Bring-up | Run | Result | Seen |
|---|---|---|---|
| 1 | `var/hive_up/20261201T215010Z` | NOT READY at watch, then at tracked | The first NOT READY was at watch (21:53:18Z): `teach route lidar_01 pickup_corridor refused at the watch pose (work_area 2.5 2.5): baseline is not stable: beam 29 varies by 0.104 m between 0.89 m and 2.75 m (> margin 0.1 m)`. This is the lidar-noise refusal in src/agent KNOWN_FLAKES (the 2026-11-29 gated run 6 row: one beam's max − min over the 0.1 m margin, in 2.4-4.7 % of teaches), so it counts as a bring-up flake. The run's own script then did a camera teach out of order (fixed, below). It saw 4 of the 7 marks, so the teach ended rc 1, and the marks were removed. `hive_up.sh --from camera` then ran watch again (route taught) and tracked. At tracked, `operator_tools goto 3.4 2.05` for gripper_01 aborted with status 6 after 14.5 s, at (2.47, 1.47), with pose age 2.98 s. gripper_01's Nav2 log has `Transform data too old when converting from map to odom`: the data was at 69.889 s and the transform at 68.513 s, so the peer localizer's map -> odom was 1.38 s old against a `transform_tolerance` of 0.5 s. Then `Failed to transform end pose to global frame`, and FollowPath and NavigateToPose aborted. It was not a planning failure: the controller took a new path every ~1 s up to the abort. lidar_01, at (2.57, 2.48), was not in the path; the car was 1.0 m straight ahead of it. Why the tracked pose stopped updating is not found, because the localizer log holds only its start line. Seen once, and not a KNOWN_FLAKES row. S3's three runs of the same goto succeeded in 22.6-23.4 s, and so did bring-up 3's (22.6 s). |
| 2 | `var/hive_up/20261201T222422Z` | NOT READY at watch | `no watch pose for lidar_01 on this map: watch-pose: none of the 7 poses that see both ends of the route is clear of depth edges in the route window's band` (22:26:39Z). The outcome depends on the map. `docs/RUNBOOK.md` lists it with its remedy: `hive_down`, then `hive_up` (a new map). It counts as a bring-up flake. |
| 3 | `var/hive_up/20261201T222725Z` | READY after the desktop camera teach | The first run was NOT READY only at camera (`checked, never taught here`, S3 finding 1). The map was at 97 % (lidar_01), and the watch pose was work_area (2.4, 1.5) with the route taught. The desktop teach from the emulator's ground truth was done as in S3: floor RMS 1.59 px, pickup_zone `522,193 443,171 244,170 190,193`, work_area taught. Then `hive_up.sh --from camera` gave `HIVE: READY` at 22:32:36Z, with all 7 ready checks PASS: gateway.fleet evidence emulated, bridge round trip OK 532 ms, gripper_01 localization ok. Image: `s3r-t3-floor-marks.png`. |

The camera teach in bring-up 1 was out of order. The step script taught after any NOT READY, so it ran the teach on a
NOT READY at watch. The script now runs the teach and `--from camera` only when the NOT READY is camera's `checked,
never taught here`. Any other stage stops the script, and the next step is `hive_down` and a fresh `hive_up`
(`s3r-cycle.sh`).

#### The SSH drop (try 1)

The truth recorder was `src/agent/scripts/a10_probe.py watch --hz 2 --car gripper_01`. It is read-only: no legs, no
set-pose. It ran in tmux `s3rtruth` from 22:33:04Z to 22:39:25Z, which is the mission plus 5 minutes, and recorded
760 truth samples. Before the mission, the world truth had red_block_1 at (3.4, 2.4).

"pick up the red block" ran from the headless browser: `run-9eb41744`, `m2-2215f4`, started 22:33:30.8Z.
- The browser clicked Approve & run (843 ms), then Approve rev 2 (22:33:33.9Z). The driver ran in tmux
  `s3rbrowser` and the mission steps in tmux `s3rdrop`.
- The laptop held one SSH session that polled `/api/exec/state` until `gripper_01 accepted t2.` (pick_object,
  seq 44, 22:33:58.9Z). Then it closed that session: the last SSH ended at 22:33:59Z.
- At 22:34:23Z and at 22:36:18Z the laptop had no `ssh.exe` and no established connection.
- The laptop reconnected at 22:36:23Z, after 2 min 24 s. `tmux has-session` gave rc=0 for `up`, `hive`,
  `s3rtruth`, `s3rbrowser` and `s3rdrop`.
- The pick ran from 22:33:58.9Z to 22:34:19.4Z, all of it while no SSH was open.

The mission ended `m2-2215f4 completed`: `Mission complete · 49 s · all 4 step(s) succeeded`.
- Revision 1: inspect_area by camera_01 (0.5 s) and scan_route by lidar_01 (`clear`, 0.8 s).
- Revision 2: navigate_to pickup_zone via pickup_corridor (23.8 s), then pick_object red_block_1 (20.5 s).
- Timeline seq 45: `Possession confirmed: gripper_01 holds red_block_1.`
- The export's `world.objects[0]` is red_block_1, `held_by gripper_01`, with evidence `obs-1` and `2.t2.a1-c28e`.
- No recovery was proposed, so the Executive's recovery approval (S3 finding 5) did not come up.

Images: `s3r-m1-drop-awaiting-approval.png`, `s3r-m1-drop-complete.png`. Exports: `s3r-m1-drop-export.json` (the
UI's Export run), `s3r-m1-drop-export-api.json` and `s3r-m1-state-final.json`.

The pick attempt `2.t2.a1-c28e` ended `succeeded` (held true, pickup_zone). None of the run's 4 attempt logs has a
NOT_ARRIVED or a `not clear of the finger tips` line. The pick made three face turns (+0.130, +0.100 and −0.092 rad),
two final-approach moves, the grasp and the back-off.

The table below gives tracked vs truth at each pick read (`s3r-m1-truthcmp.txt`). The method is A12.3's truthcmp2:
jaw centre 0.17 m, half width 0.045 m, final tolerance 0.02 m. Tracked is measured against the camera's spot
(3.4035, 2.4054), and truth against the block's truth (3.4, 2.4). Each read uses the truth sample nearest in time,
with |dt| at most 0.17 s here. MOVING means the truth wheels were turning at that sample. The last column is the tracked pose's
error against truth in the car's frame (+along = ahead, +lateral = left).

| Read | across, tracked / truth (m) | reach, tracked / truth (m) | tracked − truth, along / lateral (m) |
|---|---|---|---|
| locate | +0.122 / +0.077 | +0.398 / +0.388 | −0.016 / −0.019 |
| arrival (MOVING) | +0.055 / +0.025 | +0.250 / +0.228 | −0.018 / −0.020 |
| turn 1, +0.130 rad (MOVING) | +0.042 / −0.023 | +0.251 / +0.228 | −0.019 / −0.026 |
| turn 2, +0.100 rad | −0.039 / −0.050 | +0.251 / +0.225 | −0.020 / −0.020 |
| turn 3, −0.092 rad | +0.001 / −0.022 | +0.252 / +0.228 | −0.019 / −0.027 |
| final approach 1 (MOVING) | +0.018 / −0.015 | +0.120 / +0.094 | −0.021 / −0.026 |
| final approach 2: the final check (MOVING) | +0.012 / −0.012 | +0.001 / −0.028 | −0.023 / −0.027 |
| grasp (MOVING) | +0.010 / −0.012 | −0.003 / −0.025 | −0.015 / −0.030 |
| back off 1 | +0.021 / −0.016 | +0.129 / +0.105 | −0.019 / −0.029 |
| back off 2 | +0.016 / −0.022 | +0.248 / +0.222 | −0.020 / −0.024 |

From turn 3 on, across stayed well inside the jaw on both poses (truth |across| ≤ 0.022 m).

The final check passed on the tracked pose: across +0.012, reach +0.001. On truth the reach was −0.028 m, outside the
0.02 m tolerance, so a check on truth would have refused. The emulator's grasp still held the block.

At every read, standing or moving, the tracked pose sat 0.015-0.023 m behind truth and 0.019-0.030 m to its right.
Inferred, not verified: a steady offset in lidar_01's box fit from this watch pose, not timing. The A12.3 KNOWN_FLAKES
row measures the across error only; this run's disagreement is along the heading.

#### Stop and no orphans

`scripts/hive_down.sh` ran after the try (22:39:52Z) and stopped the nav stacks of gripper_01 and lidar_01 and the
fleet. It restored the arena to its snapshot (`src/agent: working tree clean`). Then this phase's tmux sessions were
killed, and no tmux server is left.

`ps aux | grep -E "server.py|hive_exec|bridge/server|ros2|vite|rosbridge|emulator|_ros2_daemon"` (plus `driver.mjs`
and `a10_probe`) shows one process: `/usr/bin/python3 /usr/bin/x-terminal-emulator`.
- It is the desktop session's own terminal. Its parent is `systemd --user`, and it started at 20:51:27Z, before this
  phase's first bring-up. The pattern's `emulator` matches it.
- This phase did not start it and did not touch it.
- hive_down printed the same process under LEFTOVERS, so all three downs ended `HIVE: DOWN INCOMPLETE` (rc 1), on a
  clean stop.

Nothing listens on :9090, :9091-:9093, :5173, :8787, :8788, :8790, or on the browser driver's :9400.
`PINS: OK` at `c958ddd` (`s3r-final-checks.txt`).

At this phase's start, S3's headless browser driver was still running from 17:21Z: `node driver.mjs` on :9400, with
the evidence directory `~/hive-e2e/s3`. S3's orphan grep does not match it. It was stopped with its `/quit`.

#### S3 rerun findings (EMULATED)

1. **hive_down counts a desktop session terminal as a leftover.** Its leftover match takes `x-terminal-emulator` (the
   desktop session's terminal) for the chain's emulator, so a clean stop ends `HIVE: DOWN INCOMPLETE`. This is for
   hive-system.
2. **A tracked goto aborted on a stale map -> odom** (bring-up 1). The peer localizer's transform was 1.38 s old at the
   abort, and the pose was 2.98 s old at the goto's end. The cause is not found. Seen once in 5 desktop runs of
   that goto.
3. **The tracked pose is off along the heading at the block.** At the final check, the tracked pose was about 0.02 m
   behind truth, so truth's reach (−0.028 m) was outside the 0.02 m tolerance that the tracked pose passed. The
   grasp held. This is the same tracked-pose limit as hive-agent's A12.3 row, but along the heading instead of
   across. The camera-relative final approach phase covers both.

## S4: the cars trust the desktop; Hive app checklist (2026-12-02), REAL, Hive app, not the agents

Everything in this section is **REAL**: the camera car (domain 42), the LiDAR car (domain 43) and the gripper car
(domain 44), wheels off the ground, driven from the Hive app on the desktop's screen while the user was at the cars.
No agent fleet ran (`fleet_up.sh` and `hive_up.sh` were not used). Hive ran as `npm run hive -- --no-open` in tmux
`hive` on hive-system `b350524` (submodules agent `448f055`, Hive `b46e325`, Synapse `6f7b784`, rosbridge `94ac3a3`),
porcelain empty. Times are local (UTC-5). Raw output is in the desktop's `~/hive-logs/s4/`. Copies are on the laptop
under `~/.hive-remote/evidence/desktop/s4-*`: 19 files, each with a sha256 in `s4-SHA256SUMS.txt`, and
`sha256sum -c` gives 19 OK on both machines.

### Network

- Each car is a Pi with an ESP on USB, on the robot router's network.
- The desktop is on the robot network through its wired NIC `enp42s0`: static `<desktop robot-network IP>`/24,
  NetworkManager profile `hive-lan`, autoconnect yes. The campus Wi-Fi (`wlo1`) carries the laptop's SSH, so pulling
  the robot cable (item 7) leaves SSH up.
- Pings of up to 30,000 bytes (fragmented) to the camera and LiDAR cars came back, so fragmented DDS samples (images,
  scans) pass.
- The desktop's firewall: `systemctl is-active ufw` says `active`, while `/etc/ufw/ufw.conf` has `ENABLED=no`. Its
  rules were not read (no sudo). DDS from all three cars arrived.
- Hive's backend reaches each car from its own worker: Fast DDS, the car's `ROS_DOMAIN_ID`,
  `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST`, `ROS_STATIC_PEERS=<car ip>`.
- The desktop runs Ubuntu natively, so the Hyper-V rule of `docs/NETWORK.md` does not apply.
- The laptop is no longer a peer of the cars. Each car names the desktop alone (`docs/NETWORK.md` now says so).

### Trust lines

As printed for the user to run on each Pi, with placeholders for the addresses:

```bash
# the camera car (domain 42)
export ROS_DOMAIN_ID=42
export ROS_STATIC_PEERS=<desktop robot-network IP>
sudo ufw allow from <desktop robot-network IP> proto udp to any port 17900:18149

# the LiDAR car (domain 43)
export ROS_DOMAIN_ID=43
export ROS_STATIC_PEERS=<desktop robot-network IP>
sudo ufw allow from <desktop robot-network IP> proto udp to any port 18150:18399

# the gripper car (domain 44)
export ROS_DOMAIN_ID=44
export ROS_STATIC_PEERS=<desktop robot-network IP>
sudo ufw allow from <desktop robot-network IP> proto udp to any port 18400:18649
```

Then restart each car's launch so it takes the new environment. Reserve the desktop's and the three cars' addresses
on the router, because a new DHCP lease silently breaks these lines.

### Checklist

| # | Item | Result | Notes | MB/s |
|---|---|---|---|---|
| 1 | Connect | PASS x3 | The camera, LiDAR and gripper cars connected from the app; link `stop: confirmed`, the car's report `0,1,0,1` | |
| 2 | Drive 20% / 100% | PASS x3 | The camera car PASS. The LiDAR car PASS after car-side fixes: motor EMI made the hub disable its ESP's USB (`usb2-port1: disabled by hub (EMI?)`), esp_bridge `motor_commands` died on `SerialException: write failed: [Errno 5]`, and the ESP was stuck sending garbage at 9600, ignoring commands, until an RTS/EN reset. After a Pi reboot and a port fix, 20% and 100% ran clean with no EMI. The gripper car PASS | |
| 3 | Stop confirmed | PASS | After a release the link goes `pending`, then `confirmed` about 50 ms later, with the car's report back at `0,1,0,1` | |
| 4 | Sensor visible | PASS | Camera frames in the app. LiDAR scan points at about 7.3 Hz (stale at 16:43-16:47, before the LiDAR car's fixes). Gripper Open/Close (7 `control` calls about 18:00). A read-only check of the camera: `GET camera.mjpg` (it does not change the profile) got 55 frames in 4 s, 0.32 MB/s | |
| 5 | MB/s per camera quality | PASS (measured) | As the app showed. Low and medium are near the expected rates. High is well under: about 6 fps, likely the limit of the cars' Wi-Fi. No profile was refused, so there is no parameter string | low 2 (expected 1.83), medium 5 (4.58), high 5.3 (13.8) |
| 6 | No cross-talk | PASS | Two cars, then three: only the car driven moved | |
| 7 | Wi-Fi drop | FAIL (car side) | The desktop's robot-network cable was unplugged while Forward 20% was held on the camera car. The car kept spinning until the cable was back, then stopped. The link: the car's last report at 18:02:38.6; the hold released at 18:02:47.596 (report age 9.0 s); stop `unconfirmed` from 18:02:48.1; `confirmed` (`0,1,0,1`) at 18:02:52.155 after the replug, about 13.5 s without a link. Cause: the ESP firmware has no `cmd_vel` timeout and keeps the last command (finding 4). Hive behaved: it sent the stop at the release and resent it until the car confirmed. The app has no stale-link stop of its own, but nothing could reach the car in that window anyway | |
| 8 | Ctrl+C mid-drive | PASS | Ctrl+C at 18:04:32 (`ctrlc.log`) with the camera car driving forward since 18:04:30.994. hive.log: `shutting down: stopping` the LiDAR car `(domain 43)` at 18:04:33.003; the camera car's worker `stopped` at 18:04:33.019; then the fleet `finished cleanly` and `[hive] stopped`. The wheels stopped. Only one car is named (finding 9). `ps-after-ctrlc.txt`: nothing left | |
| 9 | Second operator | PASS, note | A zero-velocity `ros2 topic pub --rate 5` on the camera car's `/cmd_vel`, twice (`secondop.log`, `secondop2.log`). The backend's link had `other_publishers: 1` while it ran (17:51:55-17:52:54, 17:59:45-18:01:13), but the app showed `Someone else is also driving this car` only after a drive release or a stop (finding 10) | |
| 10 | Disconnect all | PASS, note | The stack was restarted at 18:06:43 (`startup: sent the robot a stop` for each car), and the open page connected all three again at 18:06:46 (by design). About 18:07:35 the page was reloaded: it showed every car disconnected while the backend kept its three workers, each a `/cmd_vel` publisher on its car (finding 8). They were released at 18:12:40 with the app's own Disconnect call (`POST /api/robots/disconnect` per car): `stopped: true` x3, then no worker, and each link stream ended `worker_gone` | |

### Log audit

hive.log (both stack runs), hive-ts.log (the same with timestamps, from 16:48:39) and links.log (the link stream of
the camera and LiDAR cars, 16:48:39 to 18:17):

- No traceback, no `failed:` line, no worker that exited by itself, and no deadman stop in all of hive.log.
- Each `stream: unwatch ... The ROS 2 worker for this robot is not running` (24 lines) comes about 0.5 s before a
  `POST /api/robots/disconnect 200`: disconnects, not crashes.
- Workers were disconnected and connected again often while the cars were fixed: the LiDAR car 9 times (16:53 to
  17:36), the camera car 6 (17:03 to 17:55), the gripper car once (17:57).
- `POST /api/robots/connect 502` in bursts while a car's side was down, as the app retries about every 5 s:
  17:03:31-17:04:58, 17:05:05-17:32 (about 322, the LiDAR Pi's reboot), 17:32:12-17:38 (about 70), and 17:38-17:44
  (dozens, including the camera car's replug about 17:42:47-17:44:19).
- `POST /api/robots/drive 502` twice at 16:57:35 and twice at 17:32:22, both while the LiDAR car's side was down
  (inferred from the timing; at 17:32:22 its connect got 502 too). No motion followed.
- The LiDAR car had two `/cmd_vel` subscribers at 16:56:41-16:56:51 (`driving forward (2 listening on /cmd_vel)`,
  5 lines), and one afterwards. Probably a second `motor_commands` during the fixes; not checked on the Pi.
- The link reported `other_publishers: 1` on the LiDAR car in 10 short windows from 16:53:36 to 17:34:16, during
  its fixes. Their source is not in the desktop's logs.
- `unconfirmed` stops while an ESP was not reporting: the LiDAR car 16:51:42-16:53:34 and, on and off,
  17:02:39-17:04:22 and 17:10:00-17:10:07 and 17:34:06-17:34:13; the camera car 17:03:15-17:03:23 (its stuck ESP)
  and 17:44:15-17:44:33 (after its replug); and item 7.
- `GET /api/robots/stream 502` (137, 16:59:17 to 18:17:26): the S4 link monitor asking for a car whose worker was
  gone. The stream does not start a worker.

### Stop and no orphans

- The S4 link monitor stopped 2 s after its flag file was removed, and its tmux session closed with it.
- Final stop: `tmux send-keys -t '=hive:' C-c` at 18:18:34 (`-t '=hive'` alone is refused by `send-keys`: `can't
  find pane: =hive`). The session ended within 2 s: `stopping: the car backend first`, the fleet `finished cleanly`,
  `[hive] stopped`. No car was named, because no worker was left.
- `ps-final.txt`: no tmux server; no `server.py`, robot worker, `fake_fleet`, rosbridge, rosapi, vite, esbuild,
  uvicorn, `hive_exec`, `hive.mjs` or `ros2` daemon. One process matched the pattern `npm `: `npm exec
  @playwright/mcp@latest`, started about 12:30, before S4 and not by it, left alone. Nothing listens on :8787,
  :8788, :8790, :9090 or :5173.
- The cars' own ROS (camera, LiDAR and gripper) still runs on the Pis; stopping it is the user's call.

### S4 findings (REAL)

The cars (their own code, not hive-system):

1. **LiDAR motor EMI drops the ESP's USB.** The hub disabled the port (`disabled by hub (EMI?)`), and esp_bridge
   `motor_commands` then died on `write failed: [Errno 5]`. After a Pi reboot and a port fix, 20% and 100% ran clean.
2. **An ESP can get stuck sending garbage** at 9600 and ignoring commands; seen on the LiDAR and camera ESPs. An EN
   reset fixed it. The cause is not confirmed.
3. **esp_bridge `motor_commands` decodes serial lines as strict UTF-8**, so garbage crashes it. The LiDAR Pi has a
   local, uncommitted one-line patch (`readline` decode with `errors='replace'`); the gripper Pi is unpatched.
4. **The ESP firmware has no `cmd_vel` timeout.** It keeps the last command when the link drops (item 7 FAIL). The fix
   belongs on the car: a firmware timeout, or a bridge that sends zero when `/cmd_vel` goes quiet.
5. **`/dev/ttyUSB0` is hardcoded.** Use the `/dev/serial/by-id/` path and reconnect.
6. **The LiDAR's and the ESP's port names swap after a LiDAR Pi reboot**, another reason for finding 5.
7. **The camera Pi rebooted by itself once.** The cause is unknown.

Hive (`src/hive`, its own phase; not changed here):

8. **A page reload leaves the backend's workers connected.** `loadFleet` (`src/App.jsx`, about line 113) marks every
   robot offline without a disconnect. The app then shows the cars disconnected while each worker is still a
   `/cmd_vel` publisher on its car, which trips hive-agent's second-publisher guard (`docs/NETWORK.md`, One driver per
   car).
9. **The Ctrl+C log names only one car.** Inferred, not verified: `hive.mjs` signals the backend right after the
   user's Ctrl+C has reached it. The second signal re-enters `shutdown()` while `WORKERS` is already empty, and its
   `sys.exit(0)` ends the first pass while that pass waits on the first worker. The other workers then stop their
   cars through the designed fallback, their stdin closing when the backend exits (the camera car's `stopped`, 16 ms
   later). The cars stopped; only the log is short.
10. **The second-operator warning shows late.** The backend's link reports `other_publishers: 1` at once, but the page
    refreshes the link only in `followLink` after a stop, so the warning appears after a drive release or a stop.

This phase's own scripts (outside the repos):

11. **The S4 watcher's restart never fired.** `rewatch.sh` and `start.sh` checked the stack with `tmux has-session -t
    hive`, which also matches the watcher's own session `hivewatch` by prefix. The stack was restarted by hand. Name
    the session exactly: `-t '=hive'`, and `-t '=hive:'` for `send-keys`.
