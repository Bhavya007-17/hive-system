#!/usr/bin/env python3
"""i2_browser: the operator's browser for the I2 laptop end to end (Playwright, headless Chromium).

    i2_browser.py map     --out DIR                         the Map tab after hive_up: map_tab.png, map.json
    i2_browser.py mission --out DIR --name N --command C    one mission as the operator runs it: New run, the
                          [--timeout S]                     command typed, Baseline planner, each revision
                                                            approved with its button (initial and continuation
                                                            stages only), the run exported with "Export run"

A mission writes N.json in src/agent/scripts/exec_e2e.py's shape ({label, profile, planner, command, fleet,
evidence, approve_stages, approvals, export}) so hive-agent's own judges (a4_checks.py, a11_checks.py) read it,
plus N_plan_revR.png for each approved revision, N_done.png and N_export.json (the browser's download).
Only the Executive's HTTP API (state, map) and the page are read: never the emulator's truth (/api/exec/debug/truth
is not called). A recovery or edited revision is never approved here: the mission is left waiting and this exits 1.
Exit status: 0 done, 1 failed (the reason printed), 2 usage."""
import argparse
import json
import re
import sys
import time
import urllib.request
from pathlib import Path

from playwright.sync_api import TimeoutError as PwTimeout
from playwright.sync_api import sync_playwright

UI = "http://127.0.0.1:5173"
EXEC = "http://127.0.0.1:8788/api/exec"
HIVE_EXECUTIVE = Path(__file__).resolve().parents[1] / "src/hive/backend/hive_exec/executive.py"
PROFILE, PLANNER, LABEL = "laptop", "baseline", "EMULATED BASELINE"
FLEET_WAIT_S = 15.0


class Fail(Exception):
    pass


def say(text):
    print(f"[i2_browser] {text}", flush=True)


def http(method, path, payload=None, timeout=10.0):
    data = None if payload is None else json.dumps(payload).encode()
    req = urllib.request.Request(EXEC + path, data=data, method=method, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode())


def terminal_statuses():
    """TERMINAL_MISSION of the Hive the bring-up runs (src/hive's executive.py), not a copy."""
    m = re.search(r"^TERMINAL_MISSION\s*=\s*\{([^}]*)\}", HIVE_EXECUTIVE.read_text(encoding="utf-8"), re.M)
    if not m:
        raise Fail(f"no TERMINAL_MISSION in {HIVE_EXECUTIVE}")
    return set(re.findall(r'"([a-z_]+)"', m.group(1)))


def mission_of(state):
    return state.get("mission") or {}


def wait_for(pred, timeout, what, every=0.5):
    end = time.time() + timeout
    while time.time() < end:
        state = http("GET", "/state")
        if pred(state):
            return state
        time.sleep(every)
    raise Fail(f"{what}: not within {timeout:g} s")


def fleet_evidence(fleet):
    if fleet and fleet.get("kind") == "hive_agent" and fleet.get("evidence") in ("emulated", "real"):
        return fleet["evidence"]
    return "simulated"


def open_page(pw, out):
    browser = pw.chromium.launch(headless=True)
    ctx = browser.new_context(viewport={"width": 1440, "height": 1000}, accept_downloads=True)
    page = ctx.new_page()
    page.on("console", lambda m: m.type == "error" and (out / "console_errors.log").open("a").write(m.text + "\n"))
    page.goto(UI, wait_until="domcontentloaded")
    return browser, page


def header_tab(page, name):
    head = page.locator("header")
    for role in ("tab", "button", "link"):
        loc = head.get_by_role(role, name=name, exact=True)
        if loc.count():
            return loc.first
    raise Fail(f"no header tab {name!r}")


def cmd_map(args, out):
    doc = http("GET", "/map")
    (out / "map.json").write_text(json.dumps(doc, indent=1, sort_keys=True), encoding="utf-8")
    prov = doc.get("provenance") or {}
    say(f"/api/exec/map: available {doc.get('available')} known_fraction {doc.get('known_fraction')} coverage "
        f"{prov.get('coverage')} robot {prov.get('robot_id')} evidence {prov.get('evidence')}")
    with sync_playwright() as pw:
        browser, page = open_page(pw, out)
        header_tab(page, "Map").click()
        want = f"{round(doc['known_fraction'] * 100)}%" if doc.get("available") else None
        try:
            page.get_by_text("EMULATED", exact=True).first.wait_for(timeout=20000)
            if want:
                page.get_by_text(want, exact=True).first.wait_for(timeout=20000)
        except PwTimeout as exc:
            page.screenshot(path=str(out / "map_tab.png"), full_page=True)
            raise Fail(f"the Map tab shows no EMULATED tag or no known {want} (map_tab.png)") from exc
        time.sleep(1.0)
        page.screenshot(path=str(out / "map_tab.png"), full_page=True)
        say(f"Map tab: EMULATED, known {want} shown; map_tab.png")
        browser.close()
    return 0


def new_run(page, terminal):
    """The composer's "Start a new run" when the last mission ended (one mission per run), as the operator does."""
    state = http("GET", "/state")
    if not mission_of(state):
        say(f"run {state.get('run_id')}: no mission yet, no New run needed")
        return state
    status = mission_of(state).get("status")
    if status not in terminal:
        raise Fail(f"the current mission is {status}, not ended: refusing to start another over it")
    old = state.get("run_id")
    btn = page.get_by_role("button", name="Start a new run")
    btn.wait_for(timeout=20000)
    btn.click()
    state = wait_for(lambda s: s.get("run_id") != old and not mission_of(s), 20, "New run")
    say(f"New run: {old} -> {state.get('run_id')}")
    return state


def approve_button(page, revision):
    name = "Approve & run" if revision == 1 else f"Approve rev {revision}"
    btn = page.get_by_role("button", name=name, exact=True)
    btn.wait_for(timeout=30000)
    end = time.time() + 30
    while not btn.is_enabled():
        if time.time() > end:
            raise Fail(f"{name} stays disabled (its checks failed?)")
        time.sleep(0.3)
    return btn


def cmd_mission(args, out):
    terminal = terminal_statuses()
    approvals = []
    with sync_playwright() as pw:
        browser, page = open_page(pw, out)
        page.locator("#mission-input").wait_for(timeout=30000)
        state = new_run(page, terminal)
        state = wait_for(lambda s: (s.get("gateway") or {}).get("fleet"), FLEET_WAIT_S, "gateway.fleet after New run")
        evidence = fleet_evidence(state["gateway"]["fleet"])
        if evidence != "emulated":
            raise Fail(f"gateway.fleet evidence {evidence}: the laptop run is emulated")
        chip = page.get_by_label("Planner").first
        chip_text = (chip.inner_text() or chip.get_attribute("title") or "").strip()
        say(f"planner chip: {chip_text!r}")
        if "baseline" not in chip_text.lower():
            raise Fail(f"the planner chip says {chip_text!r}, not Baseline (HIVE_DEFAULT_PLANNER=baseline)")
        box = page.locator("#mission-input")
        box.wait_for(timeout=20000)
        box.fill(args.command)
        box.press("Enter")
        say(f"typed {args.command!r}, Enter")
        state = wait_for(lambda s: mission_of(s).get("status") in terminal | {"awaiting_approval"}, 120,
                         "the first plan")
        last = 0
        end = time.time() + args.timeout
        while True:
            m = mission_of(state)
            if m.get("status") in terminal:
                break
            if m.get("status") == "awaiting_approval":
                rev = m["revisions"][-1]
                if rev["revision"] > last:
                    kind = rev.get("kind")
                    if not (rev["revision"] == 1 or kind == "continuation"):
                        page.screenshot(path=str(out / f"{args.name}_unapproved_rev{rev['revision']}.png"),
                                        full_page=True)
                        raise Fail(f"rev {rev['revision']} is a {kind} revision: not approved here")
                    btn = approve_button(page, rev["revision"])
                    page.screenshot(path=str(out / f"{args.name}_plan_rev{rev['revision']}.png"), full_page=True)
                    btn.click()
                    approvals.append({"revision": rev["revision"], "kind": kind, "at": time.time(),
                                      "tasks": [f"{t.get('robot_id')} {t.get('skill')}" for t in rev.get("tasks") or []]})
                    say(f"approved rev {rev['revision']} ({kind}): {approvals[-1]['tasks']}")
                    last = rev["revision"]
            if time.time() > end:
                raise Fail(f"mission {m.get('mission_id')} still {m.get('status')} after {args.timeout:g} s")
            time.sleep(0.7)
            state = http("GET", "/state")
        m = mission_of(state)
        say(f"mission {m.get('mission_id')}: {m.get('status')} ({(m.get('outcome') or {}).get('reason')})")
        page.locator("section[data-outcome]").first.wait_for(timeout=30000)
        time.sleep(1.0)
        page.screenshot(path=str(out / f"{args.name}_done.png"), full_page=True)
        with page.expect_download(timeout=30000) as dl:
            page.get_by_role("button", name="Export run").last.click()
        path = out / f"{args.name}_export.json"
        dl.value.save_as(str(path))
        browser.close()
    export = json.loads(path.read_text(encoding="utf-8"))
    if (export.get("mission") or {}).get("mission_id") != m.get("mission_id"):
        raise Fail(f"the downloaded export is mission {(export.get('mission') or {}).get('mission_id')}, "
                   f"not {m.get('mission_id')}")
    fleet = (export.get("gateway") or {}).get("fleet")
    doc = {"label": LABEL, "profile": PROFILE, "planner": PLANNER, "command": args.command, "fleet": fleet,
           "evidence": fleet_evidence(fleet), "approve_stages": True, "approvals": approvals, "via": "browser",
           "export": export}
    (out / f"{args.name}.json").write_text(json.dumps(doc, indent=1, sort_keys=True), encoding="utf-8")
    labels = sorted({(r.get("planner") or {}).get("label") for r in m.get("revisions") or []} - {None})
    say(f"export {args.name}.json (via Export run): status {m.get('status')}, revisions' planner {labels}, "
        f"evidence {doc['evidence']}")
    if doc["evidence"] != "emulated":
        raise Fail(f"the export's gateway.fleet evidence is {doc['evidence']}")
    return 0 if m.get("status") == "completed" else 1


def main(argv):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    mp = sub.add_parser("map")
    mp.add_argument("--out", required=True)
    ms = sub.add_parser("mission")
    ms.add_argument("--out", required=True)
    ms.add_argument("--name", required=True)
    ms.add_argument("--command", required=True)
    ms.add_argument("--timeout", type=float, default=600.0)
    args = p.parse_args(argv)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    try:
        return cmd_map(args, out) if args.cmd == "map" else cmd_mission(args, out)
    except (Fail, PwTimeout, OSError, ValueError) as exc:
        say(f"FAIL: {exc}")
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
