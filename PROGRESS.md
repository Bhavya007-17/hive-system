# Progress

One row per phase. A gate cell holds the date, the commit the self-check ran on and the result of each item. A phase
is closed only when every item of its gate passed.

| Phase | LAPTOP gate (date, commit) | DESKTOP gate (date, commit) |
|---|---|---|
| I1 hive-system: the workspace repo | 2026-11-30, PASS a-f, on `4b4ebba` (the gate's docs edits committed as `3663834`, the pushed head; submodules clean: agent `40151e1`, Hive `b46e325`, Synapse `6f7b784`, rosbridge 2.7.1 `94ac3a3`), profile laptop; raw output in the laptop's ignored `var/runs/i1/`. a PASS: 11 of 11 `pins_check` bad cases FAIL, then `PINS: OK`, `BOOTSTRAP: OK` (`a_pins.txt`). c PASS: stress red on stock three times (27 and 19 of 160 first-use goals failed with the capsule TypeError, once a hang) and 160 of 160 on the overlay each time; `ROSBRIDGE BUILD: OK` + stamp; :9090 runs the overlay, `send_action_goals_in_new_thread` True; live, 200 fresh rounds: stock 60 of 200 pairs failed (capsule TypeError), overlay 0 of 200 (`c_build_stress.txt`, `stress*.log`, `c_live.txt`). d PASS, the CLI on Cyclone: without `env_fake_fleet.sh` `HIVE BASELINE: PASS` 8/8 (the fake fleet discovers itself anyway on this laptop today), with it PASS 8/8 (`d_fake_fleet.txt`). e PASS: `--check` lists everything present but `gh` (MISSING, its install line printed, nothing installed); the full run skipped every build step and ended `SETUP: OK`, witness unchanged (`e_setup.txt`). b PASS: `git clone --recursive` of the pushed repo (`3663834`) into a scratch directory gives the four submodules at their pins, each clean; `pins_check.sh` there: `PINS: OK`, `PINS: FAIL` with src/hive one commit back, `PINS: OK` again (`b_fresh_clone.txt`). f PASS: src/hive at `b46e325`, porcelain empty, no commit and no push from it; `main` pushed to Bhavya007-17/hive-system (private), no submodule pushed (`f_hive_untouched.txt`, `f_push.txt`). | pending (g: `SETUP: OK` on the desktop, S1; h: Phase D) |
| I2 the bring-up | 2026-12-01, **NOT PASSED: blocked by a hive-agent STOP at the watch stage**, branch `i2-bring-up` (submodules agent `40151e1`, Hive `b46e325`), profile laptop, emulated cars; raw output in the ignored `var/i2_e2e/`. a: the bad case `:9090 already taken` PASS in 3 of 3 runs (NOT READY at fleet, with the pid holding it); READY never reached, so the tracker-down bad case did not run. Three bring-ups stopped NOT READY at watch (`20261201T035129Z`, `040141Z`, `040739Z`): twice `teach route lidar_01 pickup_corridor` refused at observer_place's best pose (work_area (2.6, 1.7) and (2.5, 1.7): `baseline is not stable`, beams 330 and 342), once observer_place found no pose that sees both route ends (KNOWN_FLAKES row 28's class). b: not run (needs READY). c: after each failed bring-up `HIVE: DOWN`; then ps shows nothing of the chain, :5173 :8787 :8788 :8790 :9090 closed, no tmux server (`selfcheck_e/`); not yet after a READY one. d: `docs/RUNBOOK.md` written. e: `PINS: OK`; src/agent `40151e1` clean before and after the runs and the suite; `ISOLATION: PASS`; full suite  (both need node on PATH; with nvm sourced their files give 29 passed: 4542, as at A12). Offline: `tests/hive_up_cases.sh` `HIVE_UP CASES: OK 45/45`; bash -n and `shellcheck -x -S warning` clean | Phase D (f-i), not started |
| I3 | not started | not started |

## Open items

- hive-agent (its own phase; blocks I2's laptop gate): the watch stage cannot be made reliable from here. On 2 of
  I2's 3 maps `scripts/observer_place.py` ranks a work_area pose at x >= 2.5 best; there `operator_tools.py route-window`'s
  near distance (the nearest route point - 0.3 m) falls below post_1 (0.61 m), whose edge reads hit or miss scan to
  scan, so `teach route` refuses (replayed 299 of 300 at each of the two poses; 10 of 300 at A11's gated pose,
  `var/i2_e2e/watch_replay/`). KNOWN_FLAKES row 28 saw such a refusal at (2.50, 2.70) without naming its cause;
  no entry names this class, and a retry is a new map hoping for an
  x = 2.4 pose. Candidates: observer_place drops poses whose window band holds an occupied map cell; or
  route-window starts the band past static returns; or teach tolerates an edge beam. Row 28 (the route ends on
  red_block_1, so no pose sees both ends) is the other watch-stage failure seen (run `20261201T040141Z`). After the
  fix and its pin: `tests/i2_laptop_e2e.sh` again (gate a-c).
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
