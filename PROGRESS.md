# Progress

One row per phase. A gate cell holds the date, the commit the self-check ran on and the result of each item. A phase
is closed only when every item of its gate passed.

| Phase | LAPTOP gate (date, commit) | DESKTOP gate (date, commit) |
|---|---|---|
| I1 hive-system: the workspace repo | pending | pending (g: `SETUP: OK` on the desktop, S1; h: Phase D) |
| I2 the bring-up | not started | not started |
| I3 | not started | not started |

## Open items

- hive-agent (its own phase, before S1): `scripts/bootstrap_ws.sh` tests `-d <dir>/.git` (lines 45, 58, 62, 70 at
  2063467). In a `git clone --recursive` a submodule's `.git` is a file, so `--verify-only` reports src/hive, ext/synapse
  and src/agent as "not a git checkout" and ends `BOOTSTRAP: FAIL`, and `scripts/setup.sh` step 9 with it
  (reproduced 2026-11-30 in a scratch clone). The laptop's `~/hive_ws` keeps `.git` directories (submodules added in
  place), so it passes there. `-e` (or `git -C <dir> rev-parse --show-toplevel`) fixes it; I1 does not change
  `src/agent`.
- Hive pin past 959223b: delete `scripts/env_fake_fleet.sh` and its mentions (README, CLAUDE.md).
