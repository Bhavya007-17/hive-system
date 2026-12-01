#!/usr/bin/env python3
"""hive_up_lib: the reads and verdicts scripts/hive_up.sh needs from files and JSON (Phase I2).

    hive_up_lib.py start-pose ARENA ROBOT            x,y,yaw of arena start_poses.ROBOT (the operator's mark)
    hive_up_lib.py names ARENA NAME...               every NAME is a zone or a route of ARENA, else each missing one
    hive_up_lib.py camera-teach ARENA ROOT CAMERA PROFILE AREA...
                                                     teach.floors.CAMERA and teach.areas.AREA.CAMERA exist, are of
                                                     PROFILE and their images are in ROOT; prints one line each
    hive_up_lib.py park PLACE_JSON                   "zone x y" of observer_place.py's best pose
    hive_up_lib.py caps ROOT CAR PROFILE             the car's v_max_mps (its body's cap, for a MOTION REQUEST)
    hive_up_lib.py map MAP_JSON PROFILE OBSERVER     GET /api/exec/map: the observer's map_area record, of the
                                                     profile's evidence, known_fraction within 0.01 of coverage
    hive_up_lib.py health HEALTH_JSON PROFILE        GET /api/exec/health: ready, gateway and bridge connected,
                                                     gateway.fleet evidence of the profile; one line per check
    hive_up_lib.py status STATUS_JSON ROBOT...       fleet_probe.py status: every ROBOT available, else its reason

Only start_poses, zones, routes and teach are used from an arena file. Its world sections (walls, obstacles,
blocks: the emulator's truth on the laptop) are parsed with the file and dropped, never read. Exit status: 0 yes,
1 no (the reason printed), 2 usage or an unreadable input."""
import json
import sys
from pathlib import Path

PROFILE_EVIDENCE = {"laptop": "emulated", "desktop": "real"}
AGENT_KIND = "hive_agent"
KNOWN_TOL = 0.01


class Usage(Exception):
    pass


def _yaml(path):
    import yaml

    try:
        with open(path, encoding="utf-8") as f:
            return yaml.safe_load(f) or {}
    except (OSError, yaml.YAMLError) as exc:
        raise Usage(f"{path}: {exc}") from exc


def _json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError) as exc:
        raise Usage(f"{path}: {exc}") from exc


def start_pose(arena, robot):
    pose = (arena.get("start_poses") or {}).get(robot)
    if not isinstance(pose, dict) or not all(isinstance(pose.get(k), (int, float)) for k in ("x", "y", "yaw")):
        return 1, [f"start_poses.{robot} is missing or not {{x, y, yaw}}"]
    return 0, [f"{pose['x']:g},{pose['y']:g},{pose['yaw']:g}"]


def _ids(section):
    """The ids of an arena section: a list of {id: ...} (as arena.<profile>.yaml has them) or a map keyed by id."""
    if isinstance(section, dict):
        return set(section)
    return {item.get("id") for item in section or [] if isinstance(item, dict)}


def names(arena, wanted):
    known = _ids(arena.get("zones")) | _ids(arena.get("routes"))
    missing = [n for n in wanted if n not in known]
    if missing:
        return 1, [f"not a zone or route of the arena: {n}" for n in missing]
    return 0, [f"zones and routes known: {' '.join(wanted)}"]


def camera_teach(arena, root, camera, profile, areas):
    teach = arena.get("teach") or {}
    lines, ok = [], True
    wanted = [(f"teach.floors.{camera}", (teach.get("floors") or {}).get(camera))]
    wanted += [(f"teach.areas.{a}.{camera}", ((teach.get("areas") or {}).get(a) or {}).get(camera)) for a in areas]
    for key, entry in wanted:
        if not isinstance(entry, dict):
            lines.append(f"MISSING {key}")
            ok = False
            continue
        problems = []
        if entry.get("profile") != profile:
            problems.append(f"profile {entry.get('profile')!r}, not {profile}")
        image = (entry.get("image") or {}).get("path")
        if not image or not (Path(root) / image).is_file():
            problems.append(f"its image {image!r} is not in {root}")
        when = entry.get("taught_at", "?")
        if problems:
            lines.append(f"BAD     {key} (taught {when}): " + "; ".join(problems))
            ok = False
        else:
            lines.append(f"ok      {key} (taught {when})")
    return (0 if ok else 1), lines


def park(doc):
    best = doc.get("best") or {}
    pose = best.get("pose") or []
    if not best.get("zone") or len(pose) < 2:
        return 1, [f"observer_place found no best pose: {json.dumps(doc.get('best'))}"]
    return 0, [f"{best['zone']} {pose[0]:g} {pose[1]:g}"]


def caps(root, car, profile):
    sys.path.insert(0, str(Path(root) / "scripts"))
    import car_params  # noqa: E402  (src/agent's own loader: the fleet entry and the body)

    try:
        params = car_params.resolve(root, car, profile, fence=False)
    except Exception as exc:  # noqa: BLE001  (car_params.CarParamsError and the fleet's errors)
        return 1, [f"{car}: {exc}"]
    return 0, [f"{params['caps']['v_max_mps']:g}"]


def map_record(doc, profile, observer):
    prov = doc.get("provenance") or {}
    known, coverage = doc.get("known_fraction"), prov.get("coverage")
    want = PROFILE_EVIDENCE[profile]
    problems = []
    if not doc.get("available"):
        problems.append("no map record (available false)")
    if prov.get("source") != "map_area":
        problems.append(f"source {prov.get('source')!r}, not map_area")
    if prov.get("robot_id") != observer:
        problems.append(f"robot {prov.get('robot_id')!r}, not {observer}")
    if prov.get("evidence") != want:
        problems.append(f"evidence {prov.get('evidence')!r}, not {want} (profile {profile})")
    if not isinstance(known, (int, float)) or not isinstance(coverage, (int, float)):
        problems.append(f"known_fraction {known!r} or coverage {coverage!r} is not a number")
    elif abs(known - coverage) > KNOWN_TOL + 1e-9:
        problems.append(f"known_fraction {known:.4f} differs from coverage {coverage:.4f} by more than {KNOWN_TOL}")
    head = (f"map record: source {prov.get('source')} robot {prov.get('robot_id')} evidence {prov.get('evidence')} "
            f"known_fraction {known} coverage {coverage} attempt {prov.get('attempt_id')}")
    return (1, [head] + problems) if problems else (0, [head])


def fleet_evidence(fleet_block):
    """The evidence the Executive gives this fleet's results: simulated unless a hive_agent report says otherwise
    (as src/agent's exec_e2e.py and Hive's shared_map read it)."""
    if fleet_block and fleet_block.get("kind") == AGENT_KIND and fleet_block.get("evidence") in ("emulated", "real"):
        return fleet_block["evidence"]
    return "simulated"


def health(doc, profile):
    gw = doc.get("gateway") or {}
    bridge = doc.get("bridge") or {}
    evidence = fleet_evidence(gw.get("fleet"))
    want = PROFILE_EVIDENCE[profile]
    checks = [
        ("exec health ready", bool(doc.get("ready")), f"missing {doc.get('missing')}"),
        ("bridge connected", bool(gw.get("connected")) and bool(bridge.get("used")) and bool(bridge.get("connected")),
         f"gateway {gw.get('kind')} connected {gw.get('connected')}, bridge {json.dumps(bridge, sort_keys=True)}"),
        ("fleet evidence", evidence == want, f"gateway.fleet evidence {evidence}, profile {profile} wants {want}"),
    ]
    lines = [f"{'PASS' if ok else 'FAIL'} {name}: {detail}" for name, ok, detail in checks]
    return (0 if all(ok for _, ok, _ in checks) else 1), lines


def _robot_rows(status):
    """(robot_id, row) for every row of fleet_probe.py status, whatever its nesting (list or dict of rows)."""
    rows = status.get("robots", status) if isinstance(status, dict) else status
    if isinstance(rows, dict):
        return [(rid, row) for rid, row in rows.items() if isinstance(row, dict)]
    return [(row.get("robot_id") or row.get("id"), row) for row in rows or [] if isinstance(row, dict)]


def status(doc, robots):
    rows = dict(_robot_rows(doc))
    lines, ok = [], True
    for rid in robots:
        row = rows.get(rid)
        if row is None:
            lines.append(f"FAIL {rid}: not in fleet_control status")
            ok = False
        elif row.get("available") is True:
            lines.append(f"PASS {rid}: available")
        else:
            reason = row.get("health") or row.get("reason") or json.dumps(row, sort_keys=True)
            lines.append(f"FAIL {rid}: unavailable: {reason}")
            ok = False
    return (0 if ok else 1), lines


def main(argv):
    if not argv:
        raise Usage("no command")
    cmd, args = argv[0], argv[1:]
    need = {"start-pose": 2, "names": 2, "camera-teach": 4, "park": 1, "caps": 3, "map": 3, "health": 2,
            "status": 2}
    if cmd not in need or len(args) < need[cmd]:
        raise Usage(f"usage: see {Path(__file__).name} --help")
    if cmd in ("map", "health") and args[1] not in PROFILE_EVIDENCE:
        raise Usage(f"profile {args[1]!r} is not laptop or desktop")
    if cmd == "start-pose":
        return start_pose(_yaml(args[0]), args[1])
    if cmd == "names":
        return names(_yaml(args[0]), args[1:])
    if cmd == "camera-teach":
        return camera_teach(_yaml(args[0]), args[1], args[2], args[3], args[4:])
    if cmd == "park":
        return park(_json(args[0]))
    if cmd == "caps":
        return caps(args[0], args[1], args[2])
    if cmd == "map":
        return map_record(_json(args[0]), args[1], args[2])
    if cmd == "health":
        return health(_json(args[0]), args[1])
    return status(_json(args[0]), args[1:])


if __name__ == "__main__":
    if sys.argv[1:2] in (["-h"], ["--help"]):
        print(__doc__)
        sys.exit(0)
    try:
        rc, out = main(sys.argv[1:])
    except Usage as exc:
        print(f"hive_up_lib.py: {exc}", file=sys.stderr)
        sys.exit(2)
    print("\n".join(out))
    sys.exit(rc)
