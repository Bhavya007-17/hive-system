# Progress

One row per phase. A gate cell holds the date, the commit the self-check ran on and the result of each item. A phase
is closed only when every item of its gate passed.

| Phase | LAPTOP gate (date, commit) | DESKTOP gate (date, commit) |
|---|---|---|
| I1 hive-system: the workspace repo | 2026-11-30, PASS a-f, on `4b4ebba` (the gate's docs edits committed as `3663834`, the pushed head; submodules clean: agent `40151e1`, Hive `b46e325`, Synapse `6f7b784`, rosbridge 2.7.1 `94ac3a3`), profile laptop; raw output in the laptop's ignored `var/runs/i1/`. a PASS: 11 of 11 `pins_check` bad cases FAIL, then `PINS: OK`, `BOOTSTRAP: OK` (`a_pins.txt`). c PASS: stress red on stock three times (27 and 19 of 160 first-use goals failed with the capsule TypeError, once a hang) and 160 of 160 on the overlay each time; `ROSBRIDGE BUILD: OK` + stamp; :9090 runs the overlay, `send_action_goals_in_new_thread` True; live, 200 fresh rounds: stock 60 of 200 pairs failed (capsule TypeError), overlay 0 of 200 (`c_build_stress.txt`, `stress*.log`, `c_live.txt`). d PASS, the CLI on Cyclone: without `env_fake_fleet.sh` `HIVE BASELINE: PASS` 8/8 (the fake fleet discovers itself anyway on this laptop today), with it PASS 8/8 (`d_fake_fleet.txt`). e PASS: `--check` lists everything present but `gh` (MISSING, its install line printed, nothing installed); the full run skipped every build step and ended `SETUP: OK`, witness unchanged (`e_setup.txt`). b PASS: `git clone --recursive` of the pushed repo (`3663834`) into a scratch directory gives the four submodules at their pins, each clean; `pins_check.sh` there: `PINS: OK`, `PINS: FAIL` with src/hive one commit back, `PINS: OK` again (`b_fresh_clone.txt`). f PASS: src/hive at `b46e325`, porcelain empty, no commit and no push from it; `main` pushed to Bhavya007-17/hive-system (private), no submodule pushed (`f_hive_untouched.txt`, `f_push.txt`). | pending (g: `SETUP: OK` on the desktop, S1; h: Phase D) |
| I2 the bring-up | not started | not started |
| I3 | not started | not started |

## Open items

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
