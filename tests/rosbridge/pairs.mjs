#!/usr/bin/env node
// K pairs of ExecuteSkill goals sent at once to the camera car and the lidar car (conformance_hold succeed), one pair
// at a time, through @corebrum/core's rosbridge transport: the transport Hive's bridge sends goals with, and the one
// hive-agent's scripts/check_real.mjs and Hive's bridge/check.mjs use. Phase I1, step 2, test 2; driven by
// tests/rosbridge/live_pairs.sh against `src/agent/scripts/fleet_up.sh --conformance`.
//
// Ported from hive-agent's first A12 attempt (branch a12-rosbridge-pin, f1a6fc1, scripts/check_real.mjs --pairs),
// core transport only; hive-agent's own check_real.mjs is not changed.
//
//   node tests/rosbridge/pairs.mjs K [--json out.json]
//
// Env: CHECK_ROBOTS="<camera car>,<lidar car>[,...]" (required; src/agent/scripts/a1_checks.py roles names them),
// HIVE_CORE_DIR (default ~/.hive-bridge/core), ROSBRIDGE_URL (default ws://127.0.0.1:9090). A pair fails when either
// goal does not end succeeded, or ends in nothing within PAIR_TIMEOUT_MS. Ends "PAIRS: <n> of K failed"; exit 0 only
// when none failed, 1 otherwise, 2 on a usage error.
import { readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const argv = process.argv.slice(2);
const arg = (name) => { const i = argv.indexOf(name); return i >= 0 ? argv[i + 1] : undefined; };
const k = Number(argv[0]);
if (!Number.isInteger(k) || k < 1) { console.error("usage: node tests/rosbridge/pairs.mjs K [--json out.json]"); process.exit(2); }
const [CAM, LIDAR] = (process.env.CHECK_ROBOTS || "").split(",");
if (!CAM || !LIDAR) { console.error("CHECK_ROBOTS must name the camera car and the lidar car"); process.exit(2); }

const coreDir = process.env.HIVE_CORE_DIR || join(homedir(), ".hive-bridge", "core");
const corePkg = JSON.parse(readFileSync(join(coreDir, "package.json"), "utf8"));
const core = await import(pathToFileURL(join(coreDir, "dist", "index.js")).href);
const rosbridgeUrl = process.env.ROSBRIDGE_URL || "ws://127.0.0.1:9090";
const ACTION_TYPE = "hive_interfaces/action/ExecuteSkill";
const SKILL = "conformance_hold";
const CONNECT_TIMEOUT_MS = 8000; // on the WSL laptop a closed localhost port is dropped, not refused
const PAIR_TIMEOUT_MS = 30000;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const withTimeout = (p, ms, what) => Promise.race([p, sleep(ms).then(() => { throw new Error(`${what}: no answer within ${ms} ms`); })]);

const results = [];
const record = (name, pass, observed) => {
  results.push({ name, pass, observed });
  console.log(`${pass ? "PASS" : "FAIL"}  ${name}\n      ${JSON.stringify(observed)}`);
};

let transport = null;
async function coreTransport() {
  if (transport) return transport;
  transport = await core.createTransport({ mode: "rosbridge", rosbridge: { url: rosbridgeUrl, reconnect: false } });
  await withTimeout(transport.connect(), CONNECT_TIMEOUT_MS, `rosbridge ${rosbridgeUrl}`);
  return transport;
}

let runId = "";
let seq = 0;
async function reset() {
  runId = `i1-pairs-${Date.now()}`;
  const t = await coreTransport();
  const r = await withTimeout(t.callService({
    service: "/hive/fleet_control", type: "hive_interfaces/srv/FleetControl",
    args: { command: "reset", args_json: JSON.stringify({ run_id: runId, faults: [] }) },
  }), 20000, "fleet_control reset");
  if (r.values?.ok === false) throw new Error(`fleet_control reset refused: ${JSON.stringify(r.values)}`);
}

// One goal. Resolves to {ok, r:{result, status, values}, ms} or {ok:false, error, ms}; never rejects.
function goal(robot, params) {
  const attempt = `i1-pairs-${Date.now()}-${++seq}`;
  const envelope = {
    schema_version: "hive.task-envelope.v1", run_id: runId, mission_id: "i1-pairs", revision: 1,
    task_id: `t${seq % 100}`, attempt_id: attempt, robot_id: robot, skill: SKILL, params, timeout_s: 60,
  };
  const options = {
    action: `/${robot}/execute_skill`, actionType: ACTION_TYPE,
    args: { run_id: runId, attempt_id: attempt, robot_id: robot, skill: SKILL, envelope_json: JSON.stringify(envelope) },
  };
  // A patched core keys a goal by this id (as check_real.mjs does); the stock core has no goalId option.
  if (corePkg.hive?.patch && corePkg.hive.patch !== "none") options.goalId = `hive:${attempt}`;
  const started = Date.now();
  return coreTransport().then((t) => t.sendActionGoal(options)).then(
    (r) => ({ ok: true, r, ms: Date.now() - started }),
    (e) => ({ ok: false, error: String(e?.message || e), ms: Date.now() - started }));
}

const hiveStatus = (o) => (o.ok ? o.r.values?.status : undefined);
const summary = (o) => (!o.ok ? { threw: o.error, ms: o.ms }
  : { result: o.r.result, rosStatus: o.r.status, hiveStatus: o.r.values?.status,
      error: o.r.values?.error_code || (typeof o.r.values === "string" ? o.r.values : undefined), ms: o.ms });
const bounded = (p) => Promise.race([p,
  sleep(PAIR_TIMEOUT_MS).then(() => ({ ok: false, error: `no terminal result within ${PAIR_TIMEOUT_MS} ms` }))]);

let failedPairs = 0;
let broke = false;
console.log(`pairs: ${k} pair(s) of ${SKILL} succeed goals at once to ${CAM} and ${LIDAR}, ${rosbridgeUrl}, ` +
  `@corebrum/core ${corePkg.version} patch=${corePkg.hive?.patch}`);
try {
  await reset();
  for (let i = 1; i <= k; i++) {
    const [oa, ob] = await Promise.all([bounded(goal(CAM, { mode: "succeed", seconds: 0.3 })),
                                        bounded(goal(LIDAR, { mode: "succeed", seconds: 0.3 }))]);
    const ok = hiveStatus(oa) === "succeeded" && hiveStatus(ob) === "succeeded";
    if (!ok) failedPairs++;
    record(`pair ${i}: both goals succeed`, ok, { [CAM]: summary(oa), [LIDAR]: summary(ob) });
  }
} catch (e) {
  record("the run finished without an error", false, { error: String(e?.stack || e) });
  broke = true;
}
try { await transport?.disconnect(); } catch { /* closing */ }
const out = arg("--json");
if (out) {
  writeFileSync(out, JSON.stringify({ checked_at: new Date().toISOString(), pairs: k, failed_pairs: failedPairs,
    core_version: corePkg.version, synapse_commit: corePkg.hive?.synapse_commit, patch: corePkg.hive?.patch,
    rosbridge: rosbridgeUrl, results }, null, 2));
}
if (broke) { console.log(`PAIRS: run broke off after ${results.length - 1} pair(s)`); process.exit(1); }
console.log(`PAIRS: ${failedPairs} of ${k} failed`);
process.exit(failedPairs === 0 ? 0 : 1);
