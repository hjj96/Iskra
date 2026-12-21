#!/usr/bin/env python3
"""Verify the bundled files and run the native release checks on a Mac."""

import argparse
import json
import math
import plistlib
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import uuid
from xml.etree import ElementTree


IOS = Path(__file__).resolve().parents[1]
REPO = IOS.parent
APP = IOS / "IskraIOS"
PROJECT = IOS / "Iskra.xcodeproj"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def asset_filenames(value):
    if isinstance(value, dict):
        if "filename" in value:
            yield value["filename"]
        for field in value.values():
            yield from asset_filenames(field)
    elif isinstance(value, list):
        for item in value:
            yield from asset_filenames(item)


# The stock parts keep their existing asset names. The other ranks are
# compact donors containing only the casting and its structural sockets.
SHELLS = {
    # finish: (evolution branch, ready rank)
    "tank": ("A", 5), "rocket": ("C", 2), "snake": ("B", 2),
    "fire": ("B", 4), "pulse": ("C", 4), "speed": ("E", 1),
}


def shell_stages():
    for finish, (family, ready) in SHELLS.items():
        first = 0 if ready < 3 else 3
        for rank in range(first, 6):
            yield finish, rank, (None if rank < 3 else family)


def shell_mesh_name(host, finish, rank, branch):
    base = f"core-{host}-{finish}"
    if rank != SHELLS[finish][1]:
        return f"{base}-{branch or 'base'}-{rank}"
    default = "tank" if host == "bastion-snake" else host
    return host if default == finish else base


def shell_poses():
    # A stock prototype uses its own palette, then the Iskra donor on upgrade.
    stock = {"razryad": 0, "pepel": 0, "goliath": 1, "omega": 1}
    for finish, rank, branch in shell_stages():
        pilots = ["chassis-part-iskra", "chassis-part-osa"]
        pilots.extend(f"roster-part-{pilot}" for pilot, base in stock.items() if rank == base)
        for pilot in pilots:
            stem = f"{pilot}-core-{rank}{branch or ''}"
            for heading in range(8):
                for prefix in ("", "chassis-rocket-clear-shL-", "chassis-rocket-clear-shR-"):
                    for power in ("", "-overdrive"):
                        yield f"{prefix}{stem}-{heading}{power}#finish-{finish}"
                    if prefix:
                        yield f"{prefix}{stem}-{heading}-saddle#finish-{finish}"


def check_shell_panels(name, model, panels):
    """Enamel follows its parent face, including on mirrored shoulder slopes."""
    vertices = model["idle"]["vertices"]
    for index in panels:
        decal = model["decals"][index]
        face = model["faces"][decal["face"]]
        corners = [vertices[n] for n in face["indices"]]
        normal = [0.0, 0.0, 0.0]
        for a, b in zip(corners, corners[1:] + corners[:1]):
            for k, i, j in ((0, 1, 2), (1, 2, 0), (2, 0, 1)):
                normal[k] += (a[i] - b[i]) * (a[j] + b[j])
        size = math.hypot(*normal)
        require(size > 1e-6, f"{name}: degenerate support for panel {index}")
        for vertex in decal["points"]:
            point = vertices[vertex]
            offset = sum(n * (x - y) for n, x, y in zip(normal, point, corners[0]))
            require(abs(offset) / size < .002, f"{name}: panel {index} is off the casting")


def check_workshop_receivers(catalog):
    """Slots are shared across carriers. Blanks have their own removable geometry."""
    for source, prefix, robots in (("Armory", "armory-body-", ("iskra", "osa")),
                                   ("Roster", "actor-", ("goliath", "pepel", "razryad", "omega"))):
        atlas = f"{source}Sockets"
        sockets = json.loads((catalog / f"{atlas}.dataset" / f"{atlas}.json").read_text())
        for robot in robots:
            base = f"{prefix}{robot}-"
            poses = {key.split("#")[0] for key in sockets if key.startswith(base)}
            require(all(base + str(i) in poses for i in range(8)), f"{robot}: missing base mount poses")
            for pose in poses:
                for slot in ("armL", "armR", "shL", "shR", "back", "chest"):
                    point = sockets.get(f"{pose}#{slot}", [])
                    require(len(point) == 2 and all(map(math.isfinite, point)), f"{pose}: missing {slot}")

    forward = ("blaster", "flamer", "trigon", "beltgun", "cannon", "magnet", "cryo")
    shoulder = ("missiles", "drones", "arc", "rail", "grenadeLauncher", "deflector", *forward)
    front = ("shock", "mines", "nanites", "deflector", "gravity")
    for slot, fixed, weapons in (("shR", "bearing_shR", shoulder), ("shL", "bearing_shL", shoulder),
                                 ("chest", "chestSeat", front), ("back", "waist", ("mines", "nanites", "rail"))):
        for item in ["empty", *(f"{name}-{rank}" for name in weapons for rank in range(1, 4))]:
            suffixes = ("", "-left") if slot == "back" else ("",)
            if slot == "back" and item.startswith("rail-"):
                suffixes += ("-centre",)
            for suffix in suffixes:
                key = f"mount-{slot}-{item}{suffix}"
                mesh = catalog / f"LiveMixedHeroMesh-{key}.dataset" / "LiveMixedHeroMesh.json"
                model = json.loads(mesh.read_text())["model"]
                component = model["components"][f"slot_{slot}"]
                require(component["anchor"] == fixed and component["faces"], f"{key}: no physical receiver")
                if slot == "chest" and item == "empty":
                    require(all(face.get("beltCover") for face in model["faces"]), f"{key}: missing cover")
                for pose in [model["idle"], *model["walk"], model["fire"],
                             *(track["frame"] for track in model.get("weaponRecoil", []))]:
                    seat = pose["sockets"][fixed]
                    port = pose["sockets"]["socket_" + slot]
                    require(len(seat) == len(port) == 3 and all(map(math.isfinite, seat + port)),
                            f"{key}: invalid receiver")
                    if slot == "back":
                        # Measure the receiver itself, independent of any moving effects.
                        # The raised rail clears the helmet with both shoulders full.
                        side = -1 if suffix == "-left" else 1
                        # The longer walking rig raises both ends of the mount by 4.2.
                        # Verify the pelvis datum separately from the receiver's offset.
                        rest = model["idle"]["sockets"]
                        require(math.dist(rest["waist"], [0, 0, 19.35]) < .001, f"{key}: incorrect pelvis datum")
                        offset = [side * 3, -8.4, 18.15] if item == "empty" else [side * 3.8, -14.3, 21.35]
                        if item.startswith("rail-"):
                            offset = [0, -13.65, 39.3] if suffix == "-centre" else [side * 15.55, -10.35, 28.7]
                        expected = [a + b for a, b in zip(rest["waist"], offset)]
                        require(math.dist(rest["socket_back"], expected) < .001, f"{key}: incorrect rear seat")
                        require(abs(math.dist(port, seat) - math.dist(expected, rest["waist"])) < .001,
                                f"{key}: moving rear stand-off")
                    if slot == "chest":
                        expected = .73 if item == "empty" else 4.25
                        require(abs(math.dist(seat, port) - expected) < .001, f"{key}: belt stand-off")
    for host, side in (("tank", "L"), ("tank", "R"), ("fire", "L"),
                       ("snake", "L"), ("speed", "L"), ("speed", "R")):
        key = f"{host}-arm{side}-empty"
        mesh = catalog / f"LiveMixedHeroMesh-{key}.dataset" / "LiveMixedHeroMesh.json"
        model = json.loads(mesh.read_text())["model"]
        arm = model["components"]["slot_arm" + side]
        require(arm["anchor"] == "armSeat" + side and arm["faces"] and
                {"j" + side, "e" + side, "wr" + side, "socket_arm" + side}.issubset(arm["sockets"]),
                f"{key}: incomplete free arm")


def check_blueprint_modules(catalog):
    """Validate detachable geometry and the wrist basis used by Swift composition."""
    def mesh(name):
        path = catalog / f"LiveMixedHeroMesh-{name}.dataset" / "LiveMixedHeroMesh.json"
        return json.loads(path.read_text())["model"]

    def samples(model):
        return [model["idle"], *model["walk"], model["fire"],
                *(track["frame"] for track in model["weaponRecoil"])]

    def shoulder_contacts(key, model):
        # The shoulder bake starts with four independent solids in this
        # order: hinge, shoe, saddle, receiver. A valid muzzle marker alone
        # doesn't catch an air gap between the saddle and a slim receiver.
        roots = list(range(len(model["idle"]["vertices"])))

        def root(i):
            while roots[i] != i:
                roots[i] = roots[roots[i]]
                i = roots[i]
            return i

        for face in model["faces"]:
            base, *others = face["indices"]
            for i in others:
                roots[root(i)] = root(base)
        solids = {}
        for i in range(len(roots)):
            solids.setdefault(root(i), []).append(i)
        joints = [ids for ids in solids.values() if len(ids) >= 4][:4]
        require(len(joints) == 4, f"{key}: incomplete shoulder joint")
        for frame in samples(model):
            boxes = []
            for joint in joints:
                axes = zip(*(frame["vertices"][i] for i in joint))
                boxes.append([(min(xs), max(xs)) for xs in axes])
            for i, (a, b) in enumerate(zip(boxes, boxes[1:])):
                overlap = min(min(u[1], v[1]) - max(u[0], v[0]) for u, v in zip(a, b))
                require(overlap > .02, f"{key}: shoulder gap at connection {i + 1}")

    tools = set()
    prefix = "LiveMixedHeroMesh-tool-armL-"
    for path in catalog.glob(prefix + "*.dataset"):
        tools.add(path.stem[len(prefix):])
    require(len(tools) == 117, f"Expected 117 stage, evolution and edition meshes per hand, found {len(tools)}")
    for side in ("L", "R"):
        slot = "arm" + side
        for owner in SHELLS:
            name = f"wrist-{owner}-{slot}"
            sleeve = mesh(name)
            part = sleeve["components"]["slot_" + slot]
            require(part["anchor"] == "armSeat" + side and part["faces"] and slot not in part["sockets"],
                    f"{name}: payload baked into sleeve")
            for frame in samples(sleeve):
                s = frame["sockets"]
                origin = s["socket_" + slot]
                across, up = s["wristAcross" + side], s["wristUp" + side]
                require(origin == s["dock" + side] and abs(math.dist(origin, across) - 1) < .001
                        and abs(math.dist(origin, up) - 1) < .001 and abs(math.dist(up, across) - math.sqrt(2)) < .001,
                        f"{name}: skewed or disconnected wrist")
        for item in tools:
            name = f"tool-{slot}-{item}"
            model = mesh(name)
            part = model["components"]["tool_" + slot]
            require(part["anchor"] == "socket_" + slot and part["faces"] and slot in part["sockets"],
                    f"{name}: disconnected module")
            for frame in samples(model):
                require(all(len(p) == 3 and all(map(math.isfinite, p)) for p in
                            [*frame["vertices"], *(frame["sockets"][s] for s in part["sockets"])]),
                        f"{name}: missing geometry or effect position")
            if item.startswith("saw-"):
                groups = [g for g in model["visibilityGroups"] if g["slot"] == slot and g["kind"] == "saw"]
                require(len(groups) == 1 and groups[0]["faces"]
                        and set(part["faces"]).difference(groups[0]["faces"]),
                        f"{name}: missing detachable part or fixed fork")
            if item.startswith(("trigon-", "beltgun-", "blaster-", "flamer-", "cryo-", "cannon-", "magnet-")):
                for socket, rig in ((slot, model), ("sh"+side, mesh(f"mount-sh{side}-{item}"))):
                    if socket.startswith("sh"):
                        shoulder_contacts(f"{socket}-{item}", rig)
                    ports = rig["idle"]["sockets"]
                    require(socket in ports, f"{socket}-{item}: no muzzle")
                    groups = rig.get("visibilityGroups", [])
                    require(all(g["kind"] != "triangle" for g in groups), f"{socket}-{item}: retired triangle")
                    if item.startswith("trigon-triad"):
                        require(all(socket+"Volt"+direction in ports for direction in ("L", "R")),
                                f"{socket}-{item}: missing side emitter")
                    if item.startswith("beltgun-"):
                        require(len(groups) == 1 and groups[0]["kind"] == "rotary"
                                and len(groups[0]["vertices"]) > 0
                                and math.dist(ports[socket+"DrumPivot"], ports[socket+"DrumAxis"]) > 0.8,
                                f"{socket}-{item}: invalid rotor")


def check_wrist_alignment(model, key, side, weapon, stage):
    """Keep the rendered wrist and moving effect sockets on the forearm axis."""
    slot = "arm" + side
    twin = weapon == "beltgun" and stage == 3
    tips = [slot + "Cannon"] if weapon == "cannon" else [slot + "Belt0"]
    if twin:
        tips.append(slot + "Belt1")
    tracks = {track["slot"]: track["frame"] for track in model["weaponRecoil"]}
    required = [slot, slot + "Charge"] if weapon == "cannon" else tips
    require(all(name in tracks for name in required), f"{key}: incomplete animation for {slot}")
    for frame in [model["idle"], *model["walk"], model["fire"], *tracks.values()]:
        sockets = frame["sockets"]
        elbow, wrist = sockets["e" + side], sockets["wr" + side]
        seat = sockets["socket_" + slot]
        require(seat == sockets["dock" + side] and sockets[slot] == sockets[tips[0]],
                f"{key}: inconsistent module or effect anchor for {slot}")
        # A rotary muzzle travels around the forearm axis. Check its
        # actual rotating axle, not the midpoint of two moving emitters.
        center = sockets[slot+"DrumAxis"] if weapon == "beltgun" else sockets[tips[0]]
        if weapon == "beltgun":
            axle = sockets[slot+"DrumPivot"]
            direction = [b-a for a,b in zip(axle, center)]
            require(abs(math.dist(axle, center)-1) < .001, f"{key}: bad drum axis")
            for tip in tips:
                radial = [p-a for p,a in zip(sockets[tip], axle)]
                along = sum(x*y for x,y in zip(radial,direction))
                radius = math.dist(radial,[along*d for d in direction])
                require(along>3 and .95<radius<1.9, f"{key}: {tip} disconnected from drum")
        length = math.dist(elbow, wrist)
        require(length > 0, f"{key}: collapsed forearm on {slot}")
        axis = [(w - e) / length for e, w in zip(elbow, wrist)]
        previous = 0
        for point in (seat, center):
            along = sum((p - w) * d for p, w, d in zip(point, wrist, axis))
            projected = [w + along * d for w, d in zip(wrist, axis)]
            require(along > previous and math.dist(point, projected) < .001,
                    f"{key}: off-axis {slot} at {point}")
            previous = along


def check_bastion(catalog):
    """Keep the three track levels distinct and the shoulder pivots inside the stock silhouette."""
    def mesh(asset, filename="LiveMixedHeroMesh"):
        return json.loads((catalog / f"{filename}-{asset}.dataset" / f"{filename}.json").read_text())["model"]

    starter = mesh("iskra-blaster-armR-1", "LiveHeroMesh")
    outlines = {f["contour"] for f in starter["faces"]}
    tank = mesh("tank")
    for key, model in (("tank", tank), ("bastion-snake", mesh("bastion-snake"))):
        check_wrist_alignment(model, key, "L", "cannon", 3)
        check_wrist_alignment(model, key, "R", "beltgun", 2)
    for side in ("L", "R"):
        for weapon in ("cannon", "beltgun"):
            for stage in (1, 2, 3):
                if (side, weapon, stage) == ("R", "beltgun", 2):
                    continue  # This exact arm is supplied by the preset above.
                key = f"tank-arm{side}-{weapon}-{stage}"
                check_wrist_alignment(mesh(key), key, side, weapon, stage)

    for part in ("part_core", "part_legs", "part_back", "slot_shL", "slot_shR", "slot_chest"):
        for index in tank["components"][part]["faces"]:
            require(tank["faces"][index]["contour"] in outlines, f"Bastion: non-stock edge on {part}")

    # A shared saddle is baked on a different carrier. Check its actual
    # installed colours, allowing dedicated optical indicators to remain lit.
    palette = tank["mountPalette"]
    for slot in ("shL", "shR", "chest", "back"):
        for face in mesh(f"mount-{slot}-empty")["faces"]:
            color = face["contour"]
            require(palette.get(color, color) in outlines, f"Bastion: donor outline leaked onto {slot}")

    idle = tank["idle"]
    for side in ("L", "R"):
        x, y, _ = idle["sockets"]["track" + side]
        roofs = []
        for index in tank["components"]["part_legs"]["faces"]:
            points = [idle["vertices"][i] for i in tank["faces"][index]["indices"]]
            xs, ys, zs = zip(*points)
            if len(set(zs)) != 1 or not (min(xs) < x < max(xs) and min(ys) < y < max(ys)):
                continue
            # The underside of the guard faces down. Only upward faces can
            # fight for depth as the track turns away from the camera.
            area = sum(a[0]*b[1] - b[0]*a[1] for a,b in zip(points, points[1:] + points[:1]))
            if area > 0:
                roofs.append((zs[0], index, max(ys)-min(ys)))
        # The MK-V belt, fender and central cover overlap only in plan.
        # Each successive plate is shorter and has its own depth.
        roofs.sort()
        require(len(roofs) == 3, f"Bastion: {len(roofs)} surfaces on track {side}")
        for (z, _, _), datum in zip(roofs, (12.36, 14.15, 15.30)):
            require(abs(z-datum) < .001, f"Bastion: incorrect track {side} height {z}")
        require(roofs[0][2] > roofs[1][2] > roofs[2][2], f"Bastion: buried track return on {side}")
        moving = {d["face"] for d in tank["decals"] if d.get("role") == "trackSeam"}
        require([i in moving for _, i, _ in roofs] == [True, False, False],
                f"Bastion: return seams must move under the two fixed guards on {side}")

        # Measure in the arm's own frame. The sleeve tapers under the disk,
        # and a world-X bounding box misses the small outward shoulder yaw.
        joint, elbow = (idle["sockets"][key + side] for key in ("j", "e"))
        dx, dy, _ = (a - b for a, b in zip(elbow, joint))
        span = math.hypot(dx, dy)
        require(span > 0, f"Bastion: missing shoulder direction on {side}")
        pivot, sleeve = [], []
        for index in tank["components"]["slot_arm" + side]["faces"]:
            points = [idle["vertices"][i] for i in tank["faces"][index]["indices"]]
            if len(points) < 6:
                continue
            center = [sum(axis) / len(points) for axis in zip(*points)]
            if math.dist(center, joint) > 3.6:
                continue
            reach = [((x - joint[0]) * dy - (y - joint[1]) * dx) / span for x, y, _ in points]
            if max(reach) - min(reach) < .001:
                pivot.append(abs(reach[0]))
            elif min(reach) < -1 and max(reach) > 1:
                sleeve.append(max(map(abs, reach)))
        require(len(pivot) == 2 and len(sleeve) == 1 and sleeve[0] < min(pivot),
                f"Bastion: arm {side} sleeve {sleeve} must fit inside the shoulder disks {pivot}")


def check_workshop_shells(catalog):
    """Keep the live model, donor rigs and fallback atlas in sync."""
    mounts = {"slot_chest": "chestSeat", "slot_shL": "bearing_shL", "slot_shR": "bearing_shR"}
    for host in (*SHELLS, "bastion-snake"):
        for finish, rank, branch in shell_stages():
            name = shell_mesh_name(host, finish, rank, branch)
            asset = catalog / f"LiveMixedHeroMesh-{name}.dataset" / "LiveMixedHeroMesh.json"
            model = json.loads(asset.read_text())["model"]
            core = model["components"]["part_core"]
            require(core["anchor"] == "waist", f"{name}: core must pivot at the waist")
            for pose in [model["idle"], *model["walk"], model["fire"],
                         *(track["frame"] for track in model.get("weaponRecoil", []))]:
                seats = pose["sockets"]
                for socket in (*mounts.values(), "neck", "waist", "armSeatL", "armSeatR", "part_back",
                               "socket_shL", "socket_shR", "socket_chest", "socket_back"):
                    require(len(seats.get(socket, [])) == 3 and all(map(math.isfinite, seats[socket])),
                            f"{name}: invalid torso socket {socket}")
                # Live composition places a replacement receiver from its seat.
                # A blank is flush, while an occupied mount has a fixed stand-off.
                distance = math.dist(seats["chestSeat"], seats["socket_chest"])
                require(abs(distance - (4.25 if host == "pulse" else .73)) < .001,
                        f"{name}: wrong chest stand-off {distance}")
            seats = model["idle"]["sockets"]
            left, right = seats["armSeatL"], seats["armSeatR"]
            require(left[0] < 0 and left[0] == -right[0] and left[1:] == right[1:]
                    and seats["waist"][:2] == seats["neck"][:2] == [0, 0],
                    f"{name}: uneven shoulders or off-axis neck")
            if branch == "E":
                for side in ("L", "R"):
                    require(len(seats.get(f"stabilizerPad{side}", [])) == 3,
                            f"{name}: missing integrated stabilizer pad {side}")
            panels = {i for i, d in enumerate(model["decals"]) if d["kind"] == "armorPanel"}
            require(len(panels.intersection(core["decals"])) >= 2, f"{name}: missing torso panels")
            check_shell_panels(name, model, panels.intersection(core["decals"]))
            # The fixed visor light leaves with the head. All three turbine
            # emitters must follow the correct solid, including on donor rigs.
            optics = {i for i, d in enumerate(model["decals"]) if d.get("role") == "shellLight"}
            require(all(model["decals"][i]["group"] == "head" for i in optics),
                    f"{name}: old shell emitter outside helmet")
            for role, points, joint in (("reactorPlenum", 3, "reactorSeat"),
                                        ("reactorGlow", 1, "reactorCell"),
                                        ("reactorCorona", 3, "reactorCell")):
                lights = [(i, d) for i, d in enumerate(model["decals"]) if d.get("role") == role]
                require(len(lights) == 1, f"{name}: expected one {role} light")
                index, light = lights[0]
                faces = {core["faces"][i] for key, ids in core["actuators"].items()
                         if key.startswith(joint) for i in ids}
                require(index in core["decals"] and light["face"] in faces and
                        light["group"] == "upper" and light["kind"] == "glow" and
                        len(light["points"]) == points and all(i in core["vertices"] for i in light["points"]),
                        f"{name}: unbound {role} light")
            if name == host:
                for part in ("slot_back", "part_back"):
                    require(model["components"][part]["anchor"] == "waist",
                            f"{name}: {part} must be referenced to the chassis")
                for slot in ("armL", "armR", "shL", "shR", "back", "chest"):
                    require(model["components"]["slot_" + slot]["faces"], f"{name}: missing {slot} seat")
                for slot, fixed in mounts.items():
                    require(model["components"][slot]["anchor"] == fixed,
                            f"{name}: {slot} must attach to {fixed}")
                head = model["components"]["part_head"]
                require(head["anchor"] == "neck" and "headOptic" in head["sockets"] and
                        optics and optics.issubset(head["decals"]) and set(head["decals"]).isdisjoint(core["decals"]),
                        f"{name}: missing or misbound helmet light")
                require(any(model["decals"][i]["kind"] == "inlay" for i in head["decals"]) and
                        all(model["decals"][i]["face"] in head["faces"] for i in head["decals"]),
                        f"{name}: missing or detached helmet glass")

    atlas = json.loads((catalog / "CoreRigFrames.dataset/CoreRigFrames.json").read_text())
    expected = set(shell_poses())
    missing, extra = expected - atlas.keys(), atlas.keys() - expected
    if missing or extra:
        raise ValueError(f"Core atlas: {len(missing)} missing, {len(extra)} unknown, e.g. {min(missing or extra)}")
    sizes = {}
    for key, entry in atlas.items():
        sheet = entry["sheet"]
        if sheet not in sizes:
            with (catalog / f"{sheet}.imageset" / f"{sheet}.png").open("rb") as stream:
                header = stream.read(24)
                require(header[:8] == b"\x89PNG\r\n\x1a\n" and header[12:16] == b"IHDR",
                        f"{sheet}: invalid atlas PNG")
                sizes[sheet] = struct.unpack(">II", header[16:24])
        width, height = sizes[sheet]
        x, y, w, h = entry["rect"]
        frame = entry["frame"]
        require(0 <= x < x + w <= width and 0 <= y < y + h <= height and len(frame) == 4
                and abs(frame[0] * 3 - w) < .001 and abs(frame[1] * 3 - h) < .001,
                f"{key}: invalid core frame")


def check_field_loot(catalog):
    # Field drops and cache use the runtime mesh path. The retired PNGs would
    # mask an accidental return to the flat renderer on a developer's machine.
    require(not (catalog / "field-cache.imageset").exists() and not any(catalog.glob("pickup-*.imageset")),
            "Legacy field loot sprites found in the asset catalog")
    scene = (APP / "BattleScene.swift").read_text()
    require('"field-cache"' not in scene and '"pickup-' not in scene,
            "BattleScene still references a legacy field loot sprite")
    core = "\n".join(path.read_text() for path in (IOS / "Sources" / "IskraCore").glob("*.swift"))
    for name in ("FieldLootFigure", "FieldLootRenderer"):
        require(re.search(rf"\b(?:enum|struct|class)\s+{name}\b", core), f"Missing {name} in IskraCore")
    require("FieldLootFigure" in scene and "FieldLootArt" in scene,
            "BattleScene is missing its field loot mesh presentation")


def check_sources():
    project = (PROJECT / "project.pbxproj").read_text()
    sources_build_phase = project.split("/* Begin PBXSourcesBuildPhase section */", 1)[1]
    sources_build_phase = sources_build_phase.split("/* End PBXSourcesBuildPhase section */", 1)[0]
    listed_sources = re.findall(r"/\* ([^*/]+\.swift) in Sources \*/", sources_build_phase)
    actual_sources = {
        path.name for folder in (APP, IOS / "IskraIOSUITests") for path in folder.glob("*.swift")
    }
    require(len(listed_sources) == len(set(listed_sources)), "Duplicate Swift source in Xcode build phases")
    require(set(listed_sources) == actual_sources,
            f"Swift source membership mismatch: {sorted(set(listed_sources) ^ actual_sources)}")

    scheme = ElementTree.parse(PROJECT / "xcshareddata/xcschemes/Iskra.xcscheme")
    debug_scheme = ElementTree.parse(PROJECT / "xcshareddata/xcschemes/Iskra-Debug.xcscheme")
    for plan, run in ((scheme, "Release"), (debug_scheme, "Debug")):
        for action, config in (("LaunchAction", run), ("TestAction", "Debug"), ("ArchiveAction", "Release")):
            item = plan.find(f"./{action}")
            require(item is not None and item.get("buildConfiguration") == config,
                    f"Expected {config} for {action} in the {run} scheme")
        runnable = plan.find("./LaunchAction/BuildableProductRunnable/BuildableReference")
        require(runnable is not None and runnable.get("BlueprintName") == "Iskra",
                f"The {run} scheme must launch the actual app")
    enabled_tests = [
        target.find("BuildableReference")
        for target in scheme.findall("./TestAction/Testables/TestableReference")
        if target.get("skipped") != "YES"
    ]
    require(any(target is not None and target.get("BlueprintName") == "IskraIOSUITests"
                for target in enabled_tests),
            "The shared Iskra scheme must include IskraIOSUITests")
    for path in (APP / "Info.plist", APP / "PrivacyInfo.xcprivacy"):
        require(isinstance(plistlib.loads(path.read_bytes()), dict), f"Invalid plist: {path.name}")
    require("PrivacyInfo.xcprivacy in Resources" in project, "Privacy manifest is not bundled")
    resources = project.split("/* Begin PBXResourcesBuildPhase section */", 1)[1]
    resources = resources.split("/* End PBXResourcesBuildPhase section */", 1)[0]
    for name in ("Localizable.xcstrings", "InfoPlist.xcstrings"):
        path = APP / name
        require(path.is_file() and f"/* {name} in Resources */" in resources, f"String catalog is not bundled: {name}")
        catalog_data = json.loads(path.read_text())
        require(catalog_data.get("sourceLanguage") == "ru", f"Missing Russian source language: {path.name}")
        require(any(entry.get("localizations", {}).get("en", {}).get("stringUnit", {}).get("value")
                    for entry in catalog_data.get("strings", {}).values()), f"Missing English strings: {path.name}")

    catalog = APP / "Assets.xcassets"
    # Save-compatible Volt icons and native meshes retain the wire ID,
    # but an exported sheet from the old guided triangle must never ship.
    require(not (catalog / "TrigonFlightGeometry.dataset").exists(), "Retired triangle flight data")
    require(not any(p.name.startswith(("mechanism-", "armory-mount-", "chassis-weapon-"))
                    for p in catalog.glob("*-trigon-*.imageset")), "Retired triangle mounted sprites")
    for option in ("1", "2", "3", "4", "4-longcurve", "edition-light-guide", "edition-wide-optics",
                   "edition-return-bus"):
        name = f"armory-icon-trigon-{option}"
        require((catalog / f"{name}.imageset" / f"{name}.png").is_file(), f"Missing Volt icon {name}")
    check_field_loot(catalog)
    check_workshop_receivers(catalog)
    check_blueprint_modules(catalog)
    check_bastion(catalog)
    check_workshop_shells(catalog)
    count = 0
    for manifest in catalog.rglob("Contents.json"):
        try:
            contents = json.loads(manifest.read_text())
            for name in asset_filenames(contents):
                require(isinstance(name, str) and Path(name).name == name and (manifest.parent / name).is_file(),
                        f"Missing or invalid asset filename: {name!r}")
        except ValueError as error:
            raise ValueError(f"{manifest.relative_to(IOS)}: {error}") from error
        count += 1
    icon = catalog / "AppIcon.appiconset/AppIcon.png"
    with icon.open("rb") as stream:
        header = stream.read(24)
    require(header[:8] == b"\x89PNG\r\n\x1a\n" and header[12:16] == b"IHDR"
            and len(header) == 24 and struct.unpack(">II", header[16:24]) == (1024, 1024),
            "AppIcon.png must be a 1024×1024 PNG")
    print(f"Xcode sources, shared scheme, plists, string catalogs and {count:,} asset manifests checked", flush=True)


def run(*arguments):
    subprocess.run(arguments, check=True, cwd=REPO)


def capture(*arguments):
    return subprocess.check_output(arguments, text=True, cwd=REPO).strip()


def create_simulator():
    runtimes = json.loads(capture("xcrun", "simctl", "list", "-j", "runtimes", "available"))["runtimes"]
    versions = {
        runtime["identifier"]: tuple(int(component) for component in runtime["version"].split("."))
        for runtime in runtimes if runtime["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-")
    }
    devices = json.loads(capture("xcrun", "simctl", "list", "-j", "devices", "available"))["devices"]
    for runtime in sorted(versions, key=versions.get, reverse=True):
        if versions[runtime] < (17,):
            continue
        iphones = [device for device in devices.get(runtime, [])
                   if device.get("deviceTypeIdentifier", "").startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-")]
        iphones.sort(key=lambda device: (device["name"] not in ("iPhone 17", "iPhone 16"), device["name"]))
        if iphones:
            model = iphones[0]["deviceTypeIdentifier"]
            return capture("xcrun", "simctl", "create", f"Iskra Preflight {uuid.uuid4().hex[:8]}", model, runtime)
    raise ValueError("Install an iOS 17+ simulator runtime with an iPhone device in Xcode")


def native_checks(results):
    require(sys.platform == "darwin" and shutil.which("xcodebuild"), "Native checks require macOS with Xcode")
    require(not results.exists(), f"Choose a fresh results directory: {results}")
    results.mkdir(parents=True)
    print(capture("xcodebuild", "-version"), flush=True)
    with tempfile.TemporaryDirectory(prefix="iskra-preflight-") as directory:
        build = Path(directory)
        run("xcrun", "swift", "test", "--package-path", str(IOS), "--scratch-path", str(build / "CoreBuild"))
        common = ("xcodebuild", "-project", str(PROJECT), "-scheme", "Iskra",
                  "-derivedDataPath", str(build / "DerivedData"))
        archive = build / "Iskra.xcarchive"
        run(*common, "-configuration", "Release", "-destination", "generic/platform=iOS",
            "-archivePath", str(archive), "-resultBundlePath", str(results / "DeviceArchive.xcresult"),
            "CODE_SIGNING_ALLOWED=NO", "archive")
        # Inspect the built bundle, where build settings have been expanded by Xcode.
        product = archive / "Products/Applications/Iskra.app"
        info = plistlib.loads((product / "Info.plist").read_bytes())
        require(info["CFBundleIdentifier"] == "com.verbario.iskra", "Unexpected app identifier in the archive")
        require(info["CFBundleShortVersionString"] and info["CFBundleVersion"], "Missing archive version metadata")
        require((product / "PrivacyInfo.xcprivacy").is_file(), "Privacy manifest is missing from the archive")
        run("du", "-sh", str(product))

        simulator = create_simulator()
        try:
            run("xcrun", "simctl", "boot", simulator)
            run("xcrun", "simctl", "bootstatus", simulator, "-b")
            run(*common, "-configuration", "Debug", "-destination", f"platform=iOS Simulator,id={simulator}",
                "-parallel-testing-enabled", "NO", "-resultBundlePath", str(results / "Simulator.xcresult"),
                "CODE_SIGNING_ALLOWED=NO", "test")
        finally:
            for action in ("shutdown", "delete"):
                subprocess.run(("xcrun", "simctl", action, simulator), check=False, cwd=REPO)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--native", action="store_true", help="run Swift tests, unsigned device archive and XCUITest")
    parser.add_argument("--results", type=Path, default=IOS / "DerivedData/ReleasePreflight",
                        help="new directory for native result bundles")
    args = parser.parse_args()
    try:
        check_sources()
        run(sys.executable, "-B", "-m", "unittest", "discover", "-s", "services/iskra-gallery")
        run(sys.executable, "-B", "-m", "unittest", "discover", "-s", "ios/Tools", "-p", "test_frame_report.py")
        if args.native:
            native_checks(args.results.resolve())
    except (OSError, ValueError, KeyError, IndexError, struct.error, subprocess.CalledProcessError, ElementTree.ParseError) as error:
        parser.exit(1, f"Preflight failed: {error}\n")


if __name__ == "__main__":
    main()
