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
