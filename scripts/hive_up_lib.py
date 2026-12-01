#!/usr/bin/env python3
"""hive_up_lib: the reads and verdicts scripts/hive_up.sh needs from files and JSON (Phase I2).

    hive_up_lib.py start-pose ARENA ROBOT            x,y,yaw of arena start_poses.ROBOT (the operator's mark)
    hive_up_lib.py names ARENA NAME...               every NAME is a zone or a route of ARENA, else each missing one
    hive_up_lib.py camera-teach ARENA ROOT CAMERA PROFILE AREA...
                                                     teach.floors.CAMERA and teach.areas.AREA.CAMERA exist, are of
                                                     PROFILE and their images are in ROOT; prints one line each
    hive_up_lib.py watch-pose ROOT PLACE_JSON MAP_STEM
                                                     the observer's watch pose, "zone x y" last: observer_place.py's
                                                     ranking (PLACE_JSON, of the map MAP_STEM) and the first pose
                                                     clear of depth edges in the route window's band on that map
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
# watch-pose: teach route refuses a beam whose scans spread more than EDGE_JUMP_M and caps ranges at the band's far
# edge + CAP_M (src/agent hive_agent cli.py); the band and bearings are operator_tools route-window's (ZONE_BUFFER_M
# its --zone-buffer default). POSE_SLACK_M: the laser's mount offset and the arrival error.
EDGE_JUMP_M = 0.10
CAP_M = 0.10
NEAR_SLACK_M = 0.10
RAY_STEP_DEG = 0.25
POSE_SLACK_M = 0.06
ZONE_BUFFER_M = 0.3
SHOW_SKIPPED = 5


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


def _depth_edges(np, gd, ot, raw, wpts, x, y):
    """(bearing_deg, range, next range, (dx, dy)) of every depth edge in the route window's distance band seen from
    (x, y) and from the four points POSE_SLACK_M around it: rays RAY_STEP_DEG apart across the window's bearings, cast
    on the observer's own map (an occupied cell is a return, off the map none), each range as teach route uses it (a
    return nearer than the band dropped, the far side capped at far + CAP_M), an edge where neighbours differ by more
    than EDGE_JUMP_M. The world frame throughout: route_window gets yaw 0, so its bearings are world bearings."""
    meta, res = raw.meta, raw.meta.resolution
    out = []
    for dx, dy in ((0.0, 0.0), (POSE_SLACK_M, 0.0), (-POSE_SLACK_M, 0.0), (0.0, POSE_SLACK_M), (0.0, -POSE_SLACK_M)):
        lx, ly = x + dx, y + dy
        a0, a1, near, far = ot.route_window(wpts, (lx, ly, 0.0))
        cap = far + CAP_M
        deg = a0 + np.arange(0.0, (a1 - a0) % 360.0 + 1e-9, RAY_STEP_DEG)
        t = np.arange(0.0, cap + 0.3, res / 4.0)
        xs = lx + np.outer(np.cos(np.radians(deg)), t)
        ys = ly + np.outer(np.sin(np.radians(deg)), t)
        mx = np.floor((xs - meta.origin_x) / res).astype(int)
        my = np.floor((ys - meta.origin_y) / res).astype(int)
        inside = (mx >= 0) & (my >= 0) & (mx < meta.width) & (my < meta.height)
        cell = np.full(mx.shape, gd.UNKNOWN, dtype=np.int16)
        cell[inside] = raw.data[my[inside], mx[inside]]
        first_off = np.where((~inside).any(axis=1), (~inside).argmax(axis=1), t.size)
        occ = (cell == gd.OCCUPIED) & (np.arange(t.size)[None, :] < first_off[:, None])
        r = np.where(occ.any(axis=1), t[occ.argmax(axis=1)], np.inf)
        v = np.where(r < near - NEAR_SLACK_M, np.nan, np.minimum(r, cap))
        for i in np.nonzero(np.abs(np.diff(v)) > EDGE_JUMP_M)[0]:
            out.append((float(deg[i]), float(r[i]), float(r[i + 1]), (dx, dy)))
    return out


def watch_pose(root, doc, stem):
    """The observer's watch pose: observer_place's own ranking (every candidate that sees both ends of the route, in
    its order), the first clear of depth edges in the route window's band (_depth_edges) at it and around it; else the
    first clear at its own spot only (said so); else none. A thin object's silhouette edge in that band reads hit or
    miss scan to scan, so teach route refuses there whatever the scan noise (DECISIONS, I2)."""
    best = doc.get("best") or {}
    pose = best.get("pose") or []
    if not best.get("zone") or len(pose) < 2:
        return 1, [f"observer_place found no best pose: {json.dumps(doc.get('best'))}"]
    import hashlib
    import math

    try:
        sha = hashlib.sha256(Path(f"{stem}.pgm").read_bytes()).hexdigest()
        tracked, observer, profile = doc["tracked"], doc["observer"], doc["profile"]
        route_id, to, path = doc["route"]["id"], doc["route"]["to"], [tuple(p) for p in doc["route"]["path"]]
        ini, free_radius, route_clear = doc["initial"], doc["free_radius_m"], doc["route_clearance_m"]
        coast = doc["coast_m"]
    except OSError as exc:
        raise Usage(f"{stem}.pgm: {exc}") from exc
    except (KeyError, TypeError) as exc:
        raise Usage(f"not an observer_place document (no {exc})") from exc
    if sha != (doc.get("map") or {}).get("pgm_sha256"):
        return 1, [f"{stem}.pgm is not the map observer_place ranked ({(doc.get('map') or {}).get('stem')})"]
    sys.path.insert(0, str(Path(root) / "scripts"))
    import numpy as np
    import observer_place as op  # noqa: E402  (src/agent's own ranking; it puts hive_agent, hive_car_stack on the path)
    import operator_tools as ot  # noqa: E402  (src/agent's route-window, as the watch stage runs it)

    gd = op.gd
    try:
        tb = op.track_params.build(root, tracked, observer, profile)["tracked_box"]
        _, zones, routes = op._arena(root, profile)
        start = routes[route_id]["from"]
        raw = gd.load_map(str(stem))
        wpts = ot.between_zones(op.samples(path, op.SAMPLE_STEP_M), [zones[start], zones[to]], ZONE_BUFFER_M)
    except (op.PlaceError, op.track_params.TrackParamsError, gd.MapFileError, KeyError) as exc:
        return 1, [f"watch-pose: {exc}"]
    grid = op.cleared(raw, op.tc.Box(tb["length_m"], tb["width_m"]), (ini["x"], ini["y"], ini["yaw"]),
                      ini["cleared_margin_m"])
    counted = [p for p in op.samples(path, op.SAMPLE_STEP_M) if grid.value_at(*p) == gd.FREE]
    rows = []
    for zone, rect in zones.items():
        for x, y in op.lattice(rect, op.LATTICE_M):
            if op.distance_to_path(path, x, y) < route_clear or not op.fits(grid, x, y, free_radius):
                continue
            seen = [op.sight(grid, (x, y), p) for p in counted]
            ends, gap = op.gaps(counted, seen)
            if ends:
                far = max(math.hypot(p[0] - x, p[1] - y) for p in counted)
                rows.append((round(gap, 9), -seen.count("visible"), far, zone, x, y))
    rows.sort()
    if not rows or rows[0][3] != best["zone"] or math.dist(rows[0][4:], pose[:2]) > 1e-6:
        first = f"{rows[0][3]} ({rows[0][4]:g}, {rows[0][5]:g})" if rows else "none"
        return 1, [f"watch-pose: its ranking's first pose, {first}, is not observer_place's best, {best['zone']} "
                   f"({pose[0]:g}, {pose[1]:g}): has src/agent's observer_place changed?"]
    lines, fallback = [], None
    for n, (gap, _, _, zone, x, y) in enumerate(rows, 1):
        found = _depth_edges(np, gd, ot, raw, wpts, x, y)
        where = f"{zone} ({x:g}, {y:g}), rank {n} of {len(rows)} that see both ends (gap {gap:.3f} m, coast {coast:.3f} m)"
        if not found:
            return 0, lines + [f"watch pose: {where}: no depth edge in the route window's band from it or "
                               f"{POSE_SLACK_M:g} m around it", f"{zone} {x:g} {y:g}"]
        if fallback is None and not any(e[3] == (0.0, 0.0) for e in found):
            fallback = (where, zone, x, y, len(found))
        if n <= SHOW_SKIPPED:
            a, r0, r1, (dx, dy) = found[0]
            lines.append(f"skipped {where}: {len(found)} depth edges in the band, first at {a:.1f} deg {r0:.2f}|"
                         f"{r1:.2f} m (from {dx:+.2f},{dy:+.2f})")
    if fallback:
        where, zone, x, y, k = fallback
        return 0, lines + [f"watch pose: {where}: no pose is clear of depth edges {POSE_SLACK_M:g} m around it; "
                           f"this one is clear at its own spot only ({k} edges around it): teach route may refuse "
                           "there", f"{zone} {x:g} {y:g}"]
    return 1, lines + [f"watch-pose: none of the {len(rows)} poses that see both ends of the route is clear of depth "
                       "edges in the route window's band (a thin object's edge there reads hit or miss scan to scan, "
                       "so teach route refuses)"]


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
    need = {"start-pose": 2, "names": 2, "camera-teach": 4, "watch-pose": 3, "caps": 3, "map": 3, "health": 2,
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
    if cmd == "watch-pose":
        return watch_pose(args[0], _json(args[1]), args[2])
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
