# Progress

One row per phase. A gate cell holds the date, the commit the self-check ran on and the result of each item. A phase
is closed only when every item of its gate passed.

| Phase | LAPTOP gate (date, commit) | DESKTOP gate (date, commit) |
|---|---|---|
| I1 hive-system: the workspace repo | 2026-11-30, PASS a-f, on `4b4ebba` (the gate's docs edits committed as `3663834`, the pushed head; submodules clean: agent `40151e1`, Hive `b46e325`, Synapse `6f7b784`, rosbridge 2.7.1 `94ac3a3`), profile laptop; raw output in the laptop's ignored `var/runs/i1/`. a PASS: 11 of 11 `pins_check` bad cases FAIL, then `PINS: OK`, `BOOTSTRAP: OK` (`a_pins.txt`). c PASS: stress red on stock three times (27 and 19 of 160 first-use goals failed with the capsule TypeError, once a hang) and 160 of 160 on the overlay each time; `ROSBRIDGE BUILD: OK` + stamp; :9090 runs the overlay, `send_action_goals_in_new_thread` True; live, 200 fresh rounds: stock 60 of 200 pairs failed (capsule TypeError), overlay 0 of 200 (`c_build_stress.txt`, `stress*.log`, `c_live.txt`). d PASS, the CLI on Cyclone: without `env_fake_fleet.sh` `HIVE BASELINE: PASS` 8/8 (the fake fleet discovers itself anyway on this laptop today), with it PASS 8/8 (`d_fake_fleet.txt`). e PASS: `--check` lists everything present but `gh` (MISSING, its install line printed, nothing installed); the full run skipped every build step and ended `SETUP: OK`, witness unchanged (`e_setup.txt`). b PASS: `git clone --recursive` of the pushed repo (`3663834`) into a scratch directory gives the four submodules at their pins, each clean; `pins_check.sh` there: `PINS: OK`, `PINS: FAIL` with src/hive one commit back, `PINS: OK` again (`b_fresh_clone.txt`). f PASS: src/hive at `b46e325`, porcelain empty, no commit and no push from it; `main` pushed to Bhavya007-17/hive-system (private), no submodule pushed (`f_hive_untouched.txt`, `f_push.txt`). | pending (g: `SETUP: OK` on the desktop, S1; h: Phase D) |
| I2 the bring-up | 2026-12-01, PASS a-e, on `994f5a2` (the tree the gate and the self-check ran on, committed after them; these results in the next commit), submodules agent `40151e1`, Hive `b46e325`, profile laptop, emulated cars, Baseline planner, no LLM key; raw output in the ignored `var/i2_e2e/20261201T062913Z` (bring-up `var/hive_up/20261201T062923Z`), `I2 LAPTOP E2E: PASS`. a PASS: `:9090 already taken` NOT READY at fleet, the listener's pid named; the camera's missing floor teach NOT READY with its commands and every other check PASS, then the operator's floor teach (7 marks, as A11) and `HIVE: READY` with all 7 checks PASS (one execute_skill server each for camera_01, lidar_01, gripper_01; fleet_control 3 of 3 available; gripper_01 localization ok; bridge connected; conformance_hold round trip OK 529 ms; `/api/exec/health` missing []; gateway.fleet evidence emulated = profile); tracker down: NOT READY (`gripper_01 localization: its peer localizer is down`). b PASS, headless Playwright: Map tab first (map_area, known_fraction 0.9846), then corridor `ROUTE: PASS`, picture `IMAGE: PASS`, find `INSPECT: PASS`, pick `EXEC PICK: PASS` (rev 1 inspect_area + scan_route clear, rev 2 navigate_to + pick_object, possession confirmed), each with its Export run (`*_export.json`), its exec_e2e-shaped record and screenshots (`*_plan_rev*.png`, `*_done.png`, `map_tab.png`). c PASS: `HIVE: DOWN`, then ps shows nothing of the chain, :5173 :8787 :8788 :8790 :9090 closed, no tmux session. d PASS: `docs/RUNBOOK.md`. e PASS: `PINS: OK`; `ISOLATION: PASS`, `check_isolation.sh` unchanged (src/agent `40151e1`, porcelain empty; src/hive `b46e325`, porcelain empty); src/agent full suite 4542 passed (from `src/agent`: nvm, `/opt/ros/jazzy` and `~/hive_ws/install` sourced, then `scripts/ros_local_env.sh`; without the last the live-ROS tests run on Fast DDS and fail, KNOWN_FLAKES 2026-11-14); `HIVE_UP CASES: OK 52/52`; bash -n, `shellcheck -x -S warning`, py_compile clean. Earlier runs of the gate, all FAIL: `035004Z` harness bug (case label passed as an argument); `035129Z`, `040141Z`, `040739Z` stopped at watch (`teach route` refused at observer_place's best pose twice; once no pose sees both route ends, KNOWN_FLAKES row 28), hence `hive_up_lib.py watch-pose`; `055543Z`, `060340Z` floor teach failed on harness env (no node for the snapshot, no rclpy for `emu_ctl.py`, so no marks laid); `060956Z` corridor and pick read `route_blocked` with gripper_01 left at work_area, on the route window, hence the goto back to its start mark; `062225Z` camera_01 never available at fleet (open items: no KNOWN_FLAKES entry covered it; its entry, for hive-agent, was written here while the next run was already going, before its result was read). | Phase D (f-i), not started |
| I3 | not started | not started |

## Open items

- hive-agent KNOWN_FLAKES (its own phase; recorded here because src/agent is read-only in I2):
  2026-12-01, laptop, `scripts/hive_up.sh` fleet stage (src/agent `fleet_up.sh --conformance` on the emulators), I2
  gate run 4 (`var/i2_e2e/20261201T062225Z`; src/agent `runs/fleet/20261201T062240`, `runs/emulators/20261201T012242`).
  Seen: `camera_01` not available within 90 s. 0 of 28 `ros2_subscribe_once /camera/camera/color/image_raw` through
  its rosbridge :9091 got a frame (1.5 s timeout each); rosbridge logged each subscribe. `/hive/guard_state` through the
  same rosbridge, and `lidar_01` and `gripper_01` from the same world process, worked; the world log has no traceback.
  Rate: 1 of 9 fleet bring-ups that day; the other 8 (src/agent `runs/fleet/20261201T014345` to `T061011`) read
  every frame they asked for (40 to 866 each, no miss). The emulators alone right after: 50 frames in 10 s on
  domain 91. Suspected: unknown (the camera publisher never matched rosbridge's
  subscription, or the world's camera timer never ran).
- hive-agent (its own phase): the watch-pose rule belongs in `scripts/observer_place.py`. I2 works around it in
  `scripts/hive_up_lib.py watch-pose` (DECISIONS 2026-12-01): observer_place can rank first a work_area pose at
  x >= 2.5 where `operator_tools.py route-window`'s near distance falls below post_1 (0.61 m), whose edge reads hit or
  miss scan to scan, and `teach route` refuses (replayed 299 of 300 at each of two such poses, `var/i2_e2e/watch_replay/`).
  Candidates: observer_place drops poses whose window band holds a depth edge; or route-window starts the band past
  static returns; or teach tolerates an edge beam. When it lands and is pinned, `watch-pose` refuses (its first pose
  must be observer_place's `best`) until it is reduced to a check. Row 28 (the route ends on red_block_1, so no pose
  sees both ends; run `20261201T040141Z`) is still a watch-stage failure with a new map as its remedy.
- hive-agent (its own phase): a car left at a place the route window runs through reads the corridor blocked. I2's
  tracked stage drives it back to its start mark (DECISIONS 2026-12-01); a mission that parks the tracked car at
  work_area before a corridor check would read the same (seen in gate run 3, `20261201T060956Z`). Candidate:
  scan_route leaves out returns at a tracked fleet car's pose.
- hive-agent (its own phase, before S1): `scripts/bootstrap_ws.sh` tests `-d <dir>/.git` (lines 45, 58, 62, 70 at
  40151e1, the pin). In a `git clone --recursive` a submodule's `.git` is a file, so `--verify-only` reports src/hive, ext/synapse
  and src/agent as "not a git checkout" and ends `BOOTSTRAP: FAIL`, and `scripts/setup.sh` step 9 with it
  (reproduced 2026-11-30 in a scratch clone). The laptop's `~/hive_ws` keeps `.git` directories (submodules added in
  place), so it passes there. `-e` (or `git -C <dir> rev-parse --show-toplevel`) fixes it; I1 does not change
  `src/agent`.
- Hive pin past 959223b: delete `scripts/env_fake_fleet.sh` and its mentions (README, CLAUDE.md).
- hive-agent (its own phase): `scripts/hive_baseline.sh` sets the fake fleet's domain and LOCALHOST discovery but not
  its RMW, and `run_fake_fleet.sh` always runs Cyclone. From a shell without `RMW_IMPLEMENTATION` (Fast DDS) its
  readiness check saw the fleet in 2 of 8 runs on 2026-11-30, and its after-stop "0 servers" proof then passes without
  seeing anything (`var/runs/i1/fastdds_cli_*`, `d_fake_*`). It should export `RMW_IMPLEMENTATION=rmw_cyclonedds_cpp`;
  until then README says to.
- Laptop long runs: Windows Modern Standby suspends the WSL VM (a stress rerun lost 34 min on 2026-11-30, 20:05-20:39,
  Kernel-Power 506/507), so hold it off for live runs. Unplugging AC at 21:06:54 slowed fresh rounds from 4.4 to 6.4 s
  each; results unchanged.
