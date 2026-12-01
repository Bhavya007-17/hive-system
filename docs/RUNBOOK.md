# Runbook: the desktop, real cars

One command brings the chain up and says `HIVE: READY` only when it is live. One command takes it down.

```bash
cd ~/hive_ws
HIVE_FLEET=desktop scripts/hive_up.sh        # resume after a stop: --from <stage>
scripts/hive_down.sh
```

**Not yet.** The desktop profile is refused until Phase D fills it in:

- `config/hive_up.desktop.env` still has TODO placeholders.
- `src/agent/fleet.desktop.yaml` still has `placeholder: true` cars.
- `src/agent/arena/arena.desktop.yaml` does not exist yet.

Each of these is filled in by hive-agent's phase or by the operator, never by hive-system scripts. The laptop profile (`HIVE_FLEET=laptop`, emulated cars) runs the same stages without prompts and is what `tests/i2_laptop_e2e.sh` checks.

## Before you start

### The start marks

`arena.<profile>.yaml` `start_poses` is operator data: the marks the cars are put on. Each mark is an `x, y, yaw` in the arena frame.

1. Tape each mark on the floor with an arrow for the yaw.
2. Put the car on its mark before hive_up asks for it.

hive_up never moves a car to its mark. It asks you whether the car stands on it, then teaches the start place from that pose.

- `lidar_01` (the observer) starts on its mark in `lidar_post`. Its lidar must be clear.
- `gripper_01` (the tracked car) starts on its mark in `dropoff_zone`, in `lidar_01`'s view. The tracker's `--initial` pose is that mark.
- `camera_01` does not drive. It has no localization and only the `capture_image` and `inspect_area` skills. It stands on its **camera post**, looking over the work area.

Its floor teach (`teach.floors.camera_01`) and area teach (`teach.areas.<area>.camera_01`) are valid only for the camera exactly as it stood when they were taught. If the camera or its post moves, both are stale: teach them again (see the camera stage below).

### The Hive app's own car connections

The Hive app is **disconnected from every car the agents drive**. On the Fleet tab, each of those cars shows not connected. Never press Connect on one while the agents run:

- A connected Hive worker on a car's domain is a second `/cmd_vel` publisher. The cmd guard reports it, and the agents refuse every goal with `MANUAL_OVERRIDE` / `manual_override`.
- Hold-to-drive would fight the agent's own commands.

If a car shows connected, press Disconnect before hive_up. Disconnect stops the car first.

### The operator's sudo

On the WSL laptop, the guest clock is stepped by systemd-timesyncd, which breaks the pose-age gates. Before a live run:

```bash
sudo systemctl stop systemd-timesyncd
```

Start it again afterwards with `sudo systemctl start systemd-timesyncd`. The desktop runs native Linux and does not need this.

The scripts never use sudo themselves.

## The stages

hive_up prints every command it runs and what each stage did. It checks what is already up instead of starting it twice. `--from <stage>` resumes at a stage.

The state is in `var/hive_up/current.env`. Every log is in `var/hive_up/<utc>/`.

On the desktop, hive_up runs inside tmux session `hive_up`, so its prompts can be answered from any terminal (`tmux attach -t hive_up`). Each operator prompt waits for one line:

- An `OPERATOR:` question wants the literal line `yes`. Anything else stops hive_up there with `NOT READY`, and nothing moves.
- A `MOTION REQUEST: <car> <what> <max speed> <max duration>` wants the literal line `go` (hive-agent rule 9). Anything else, or end of input, sends nothing.

| Stage | What it does | Operator prompts (desktop) |
|---|---|---|
| `fleet` | `src/agent/scripts/fleet_up.sh --conformance`: car bridges, guards, rosbridge :9090, supervisor, one instance per car (conformance_hold served). If :9090 is taken by anything else: NOT READY with that pid. | none |
| `observer` | `lidar_01`'s nav stack, its localization ok, place `lidar_post` taught on its start mark | `lidar_01 stands on its start mark ...` (yes) |
| `hive` | `npm run hive -- --agents --no-open` in tmux session `hive` (log `~/hive-logs/hive_<utc>.log`), waits for :5173 :8787 :8788 :8790 and `/api/exec/health` ready | none |
| `map` | "map the arena" through the Executive (see below); the Map tab's record checked; `lidar_01`'s map saved | `OPERATOR: open the Hive UI ... type: map the arena ... Approve it` |
| `watch` | `observer_place.py` ranks the poses to watch `pickup_corridor` and `gripper_01` from; `hive_up_lib.py watch-pose` takes the first whose route window holds no depth edge in its distance band on `lidar_01`'s map (see below); `lidar_01` goes there (`operator_tools goto`); place taught; `lidar_01`'s own `navigate_to` back to that place; `route-window`; route `pickup_corridor` taught from the empty scans | `MOTION REQUEST: lidar_01 navigate_to ...` (go); `the route pickup_corridor is empty` (yes) |
| `tracked` | `track_up --at dropoff_zone --initial <start mark>`; `gripper_01`'s nav stack; `operator_tools confirm` (the confirm drive the tracker must see); place `dropoff_zone` taught; for each place the missions use, `operator_tools goto` and teach place; then `operator_tools goto` back to its start mark, where the watch stage taught the route (a car left at `work_area` stands at the route window's end and the corridor reads blocked) | `gripper_01 stands on its start mark ...` (yes); each `operator_tools` drive prints its own MOTION REQUEST (go) |
| `camera` | `teach.floors.camera_01` and `teach.areas.{pickup_zone,work_area}.camera_01` exist, are of this profile and have their images. **Checked, never taught.** A missing one is NOT READY, with the teach commands to run. | none |
| `ready` | the READY checks (below) | none |

### Why "map the arena" is inside hive_up

The map comes first because every later stage works from it:

- `observer_place` reads `lidar_01`'s saved map.
- The watch pose, the places and the route are taught in that map's frame.
- The Map tab shows it.

It runs before the tracker on purpose. While `gripper_01`'s peer localizer runs, its **observer lease** refuses `lidar_01`'s `map_area` and `navigate_to`: the observer must stand still while it tracks.

To map again, take the tracked stage down first:

```bash
src/agent/scripts/nav_down.sh gripper_01
src/agent/scripts/track_down.sh gripper_01
```

Then run `scripts/hive_up.sh --from map`. hive_up refuses `map` and `watch` with that instruction while the tracker is up.

On the laptop, a car that has left its start mark cannot be carried back. So a re-run of `observer` or `tracked` after it moved is refused: run `scripts/hive_down.sh`, then `scripts/hive_up.sh`.

### The watch pose

`teach route` keeps a beam only if its scans agree within 0.1 m. Where a thin object's edge (a post's side) lies inside the route window's distance band, its beams read the post on one scan and the wall behind it on the next, and teach refuses at that pose every time. So the watch pose is not simply observer_place's best: `watch-pose` walks observer_place's ranking and takes the first pose whose window, ray-cast on the observer's saved map from the pose and 0.06 m around it, has no such edge. Its reasons are in `var/hive_up/<run>/watch_pose.log`.

| hive_up says | do |
|---|---|
| `observer_place.py found no pose ...` or `no watch pose for lidar_01 on this map` | `scripts/hive_down.sh`, then `scripts/hive_up.sh` (a new map) |
| `watch pose: ... clear at its own spot only ... teach route may refuse there` | nothing yet; if teach refuses, as below |
| `teach route lidar_01 pickup_corridor refused at the watch pose` | check that nothing stands or moves on the route; then `scripts/hive_up.sh --from watch` once (scan noise, src/agent KNOWN_FLAKES); refused again: `scripts/hive_down.sh`, then `scripts/hive_up.sh` |

### The camera's teach (when hive_up says NOT READY at camera)

The camera stage prints the commands. From `src/agent`, in a shell with node on PATH (the snapshot goes through the camera's AgenticROS client):

```bash
source ~/.nvm/nvm.sh
scripts/hive-agent teach floor camera_01 --snapshot-only
# lay the floor marks; the snapshot lists them left to right
scripts/hive-agent teach floor camera_01 --snapshot <the PNG it wrote> --marks "x,y x,y ..."
# take the marks away
scripts/hive-agent teach area camera_01 <area> ...       # only if an area is missing
```

Then resume with `HIVE_FLEET=<profile> scripts/hive_up.sh --from camera`. The `x,y` values are the marks' arena positions, measured by you and typed in the order the snapshot lists them.

### READY

`HIVE: READY` is printed only when **all** of these PASS. Otherwise hive_up prints `NOT READY, because:` with one line per failed check, then `HIVE: NOT READY`.

- one `/<id>/execute_skill` server per robot (Hive domain 77);
- `fleet_control status`: every robot available (else each robot's reason);
- `gripper_01` localization ok. If its peer localizer is down, the reason says so, with `--from tracked`;
- the bridge connected;
- one `conformance_hold` round trip through Hive's bridge (:8790), on the fleet's current run;
- `/api/exec/health` ready;
- `gateway.fleet` evidence matches the profile (laptop `emulated`, desktop `real`).

The camera's teach is also required.

## Who approves

**The operator's click is the go.** Every plan the Executive makes waits in the Mission tab:

1. Read the plan card: TASK, WHAT, SENT TO, COMMAND TO AGENT.
2. Click **Approve & run** (rev 1) or **Approve rev N** (a later stage or a replan).

No script approves a real-car plan. On the laptop, the E2E's browser clicks the same buttons, and only for emulated cars (`gateway.fleet` evidence `emulated` is checked before it types).

A replan after a failure (a recovery revision) is yours to read. Approve it, Edit it, or Keep rev N-1.

## The missions

One mission per run:

1. Click **Start a new run** in the composer.
2. Type the mission and press Enter.
3. Read the plan and Approve it.

When it ends, the completion card has **Export run**, which downloads the run's JSON.

| Mission | Expected plan | Expected observation |
|---|---|---|
| `check the corridor` | `lidar_01 scan_route pickup_corridor` (read-only: it does not move) | `route_clear` when nothing stands in the corridor; `route_blocked` when something does (a car parked in it counts). Data it cannot trust is `SENSOR_STALE`, never "clear". |
| `take a picture of the work area` | `camera_01 capture_image work_area` | one image of the work area in the run's results. A blacked-out frame is `IMAGE_UNUSABLE`, never "an image". |
| `find the red block` | `camera_01 inspect_area` over the taught areas | `red_block_1` **seen** in `pickup_zone` |
| `pick up the red block` (= "secure the red object") | a find stage (`camera_01 inspect_area`), then `gripper_01 navigate_to pickup_zone` and one `pick_object` | the object_held goal completed: `held: true`, **held verified**, the possession record `held_by gripper_01` in the export's world |

A pick that cannot confirm the grasp ends `GRASP_UNCONFIRMED` (uncertain), or `grasp_missed`, never "held".

## What stops what

| Control | What it stops |
|---|---|
| **Stop current** (on a running task row) | that one task: the Executive cancels its goal and the agent stops its car. The mission goes on to a replan proposal (`operator_stop`). |
| **STOP ALL** (header) | cancels the Executive mission: every goal the Executive started is canceled, so the agents stop the cars they drive for it. It also stops every car the Hive app itself is connected to, which should be none (see above). It does **not** stop motion the Executive did not start, such as a hive_up `operator_tools` drive, a teach drive or a nav stack someone drove by hand. |
| `scripts/hive_down.sh` | everything hive_up started, in this order: Hive (Ctrl+C in tmux `hive`, waits for its ports); the tracker (`track_down.sh`); the nav stacks (`nav_down.sh`); `fleet_down.sh`. fleet_down stops the instances first (estop and zero twist through each car's server), then the supervisor and rosbridge, then the guards (each sends zeros as it exits), then the car bridges. It kills nothing it did not start. |
| **The power switch** on the car | the only stop once the car's guard is gone. The ESP holds its last command. |

## Failure codes

The skills' codes, from `src/agent/CLAUDE.md` and `hive_agent/skills/base.py`:

| Code | Meaning | What to do |
|---|---|---|
| `SENSOR_STALE` | no new message within the freshness bound; a truncated or repeated message; or a scan without returns in the taught region. Never reported as clear or absent. | check the car's sensor and its bridge; ask again |
| `AREA_NOT_TAUGHT` / `ROUTE_NOT_TAUGHT` | no `teach.areas.<area>.<robot>` / `teach.routes.<route>.<robot>` on this profile, or taught on another sensor topic | teach it (camera stage, or `hive_up --from watch` for the route) |
| `MANUAL_OVERRIDE` (`manual_override` at acceptance) | the cmd guard sees a foreign `/cmd_vel` publisher | disconnect the Hive app from that car; stop any teleop |
| `COMMAND_EXPIRED` | timeout_s or the skill's elapsed bound ran out before any effect; a server that did not answer | look at the car; replan |
| `SERVICE_UNAVAILABLE` | the car's AgenticROS server is down or refused the call; the instance is exiting | `fleet_control status`; hive_down, then hive_up |
| `IMAGE_UNUSABLE` | a frame without contrast (e.g. a blackout): never reported as an image or as "nothing there" | uncover or relight the camera |
| `GRASP_UNCONFIRMED` | the pick could not confirm the grasp (occluded, ambiguous, tracker lost, a blob already at the jaw) | look at the gripper; the object is not counted as held |
| `grasp_missed` | the pick confirmed it missed | replan, or put the object back in reach |
| `not_observable` | a label without a colour profile | ask for a known object |
| `bad_params`, `not_ready` | a goal with bad parameters; a skill not ready (e.g. its localization) | read the result's reason |

Goal acceptance rejections (`core/acceptance.py`):

- `stale_run`: the goal's run is not the current run. Press Start a new run.
- `bad_envelope`.
- `wrong_robot`.
- `duplicate_attempt`.
- `robot_busy`: another attempt is active.
- `unsupported_skill`.

## Where the evidence is

| What | Where |
|---|---|
| one bring-up | `var/hive_up/<utc>/`: each stage's log; `map_e2e.json` (laptop) and `map.json` (the Map tab's record); `observer_map.*`; `place.json`; `park_goto.json`, `navigate_to_*.json`, `confirm.json`, `goto_*.json`; `arena.<profile>.taught.yaml` (what this bring-up taught; the arena file itself is restored by hive_down); `state.env` |
| Hive's log | `~/hive-logs/hive_<utc>.log` |
| the agents' per-run evidence | `src/agent/runs/run-<id>/`; the nav and tracker logs in `src/agent/runs/nav/` and `src/agent/runs/track/`; the fleet's in `src/agent/runs/fleet/` |
| a mission | the completion card's **Export run** (the browser's download folder) |
| the laptop E2E | `var/i2_e2e/<utc>/`: `e2e.log`; the hive_up/hive_down outputs; `map_tab.png`; each mission's `<name>.json`, `<name>_plan_revN.png`, `<name>_done.png`, `<name>_export.json`; `c_ps.txt` |

## Viewing from the laptop

From the laptop, tunnel the desktop's UI, car backend and Executive:

```bash
ssh -N -L 5173:127.0.0.1:5173 -L 8787:127.0.0.1:8787 -L 8788:127.0.0.1:8788 hive-desk
```

Then open http://127.0.0.1:5173 on the laptop. `hive-desk` is the desktop's entry in `~/.ssh/config`.

The approve click from the laptop's browser is the same go as one on the desktop.
