#!/usr/bin/env node
// One conformance_hold round trip through Hive's AgenticROS bridge (src/hive/bridge/server.mjs, ws :8790), the way
// the Executive submits: hello, then submit one envelope and wait for its terminal event (Phase I2, hive_up.sh's
// READY check). conformance_hold moves nothing: the instance holds for --seconds and answers. No reset is sent: the
// envelope carries the run the fleet is in now (--run, from src/agent's fleet_probe.py describe), so the
// Executive's run and map record are left as they are.
//
//   node scripts/bridge_conformance.mjs --robot <robot_id> --run <run_id> [--seconds 0.5] [--timeout-ms 30000]
//
// Env: HIVE_CORE_DIR (default ~/.hive-bridge/core: the ws module comes from the bridge core, as the bridge's own),
// HIVE_BRIDGE_URL (default ws://127.0.0.1:8790). Every wait has a timeout (on the WSL laptop a closed localhost port
// is dropped, not refused). Last line "BRIDGE ROUND TRIP: OK <ms> ms" or "BRIDGE ROUND TRIP: FAIL <why>";
// exit 0, 1, or 2 for usage.
import { createRequire } from "node:module";
import { homedir } from "node:os";
import { join } from "node:path";

const argv = process.argv.slice(2);
const arg = (name, dflt) => { const i = argv.indexOf(name); return i >= 0 && i + 1 < argv.length ? argv[i + 1] : dflt; };
const robot = arg("--robot");
const runId = arg("--run");
const seconds = Number(arg("--seconds", "0.5"));
const timeoutMs = Number(arg("--timeout-ms", "30000"));
if (!robot || !runId || !(seconds > 0) || !(timeoutMs > 0)) {
  console.error("usage: bridge_conformance.mjs --robot <robot_id> --run <run_id> [--seconds S] [--timeout-ms MS]");
  process.exit(2);
}
const coreDir = process.env.HIVE_CORE_DIR || join(homedir(), ".hive-bridge", "core");
const bridgeUrl = process.env.HIVE_BRIDGE_URL || "ws://127.0.0.1:8790";
const TERMINAL = ["rejected", "succeeded", "failed", "canceled", "uncertain"];

function finish(ok, text) {
  console.log(`BRIDGE ROUND TRIP: ${ok ? "OK" : "FAIL"} ${text}`);
  process.exit(ok ? 0 : 1);
}

let WebSocket;
try {
  WebSocket = createRequire(join(coreDir, "package.json"))("ws");
} catch (e) {
  finish(false, `no ws module in the bridge core ${coreDir}: ${e.message}`);
}

const started = Date.now();
const attempt = `hive-up-ready-${started}`;
const envelope = {
  schema_version: "hive.task-envelope.v1", run_id: runId, mission_id: "hive-up-ready", revision: 1, task_id: "t1",
  attempt_id: attempt, robot_id: robot, skill: "conformance_hold", params: { mode: "succeed", seconds },
  timeout_s: Math.ceil(seconds + 10),
};
const timer = setTimeout(() => finish(false, `no terminal event within ${timeoutMs} ms`), timeoutMs);
const ws = new WebSocket(bridgeUrl);
const events = [];
let reqSeq = 0;
const send = (op, payload) => ws.send(JSON.stringify({ op, req_id: `u${++reqSeq}`, ...payload }));

ws.on("error", (e) => { clearTimeout(timer); finish(false, `bridge ${bridgeUrl}: ${e.message}`); });
ws.on("open", () => send("hello", {}));
ws.on("message", (raw) => {
  let msg;
  try { msg = JSON.parse(raw.toString()); } catch { return; }
  if (msg.op === "reply" && msg.req_id === "u1") {
    if (!msg.ok) { clearTimeout(timer); finish(false, `hello refused: ${msg.error}`); }
    console.log(`bridge ${bridgeUrl}: ${JSON.stringify(msg.result)}`);
    send("submit", { envelope });
    console.log(`submitted ${attempt}: ${robot} conformance_hold succeed ${seconds} s, run ${runId}`);
  } else if (msg.op === "reply" && msg.req_id === "u2") {
    const r = msg.result || {};
    if (!msg.ok || !r.accepted_for_delivery) { clearTimeout(timer); finish(false, `not delivered: ${msg.error || r.detail}`); }
  } else if (msg.op === "event" && msg.event?.attempt_id === attempt) {
    events.push(msg.event.status);
    if (TERMINAL.includes(msg.event.status)) {
      clearTimeout(timer);
      const ms = Date.now() - started;
      const detail = `events ${events.join(">")}, ros_status ${msg.transport?.ros_status ?? "?"}`;
      if (msg.event.status === "succeeded") finish(true, `${ms} ms (${detail})`);
      finish(false, `${msg.event.status} ${JSON.stringify(msg.event.error ?? null)} after ${ms} ms (${detail})`);
    }
  }
});
