// Check both battle emitters and the structural anchors used by assembly previews.
func requiredMarkers(_ sample: Sample) -> Set<String> {
    var required = HeroAttachmentMotion.requiredLiveSockets(for: sample.loadout)
    required.formUnion(["neck", "waist", "pelvis", "armSeatL", "armSeatR", "head", "core", "part_legs", "part_back",
                        "jL", "jR", "bearing_shL", "bearing_shR"])
    for slot in MountSlot.allCases {
        required.insert(slot.rawValue)
        required.insert("socket_" + slot.rawValue)
    }
    for module in sample.chassis.modules {
        guard let branch = module.branch else { continue }
        let rank = module.rank
        switch (module.part, branch) {
        case (.head, .c): required.formUnion(["eyeL", "eyeR"])
        case (.head, .e): required.insert("hackEmitter")
        case (.head, .f): required.insert("cascadeEmitter")
        case (.legs, .a): required.formUnion(["trackL", "trackR"])
        case (.legs, .c):
            for i in 1...(rank == 5 ? 4 : 3) {
                for joint in ["hip", "knee", "ankle"] { required.formUnion(["\(joint)L\(i)", "\(joint)R\(i)"]) }
            }
        case (.legs, .f): required.formUnion(rank == 3 ? ["interruptPadR"] : ["interruptPadL", "interruptPadR"])
        case (.arms, .c): required.formUnion((0..<(rank - 2) * 2).map { "mg\($0)" })
        case (.arms, .e): required.formUnion(rank == 3 ? ["shovePadR"] : ["shovePadL", "shovePadR"])
        case (.arms, .f): required.formUnion(rank == 5 ? ["grenadePortL", "grenadePortR"] : ["grenadePortL"])
        case (.back, .a):
            for i in 0..<(rank - 2) { required.formUnion(["cellL\(i)", "cellR\(i)"]) }
        case (.back, .c): required.formUnion(["repulsorL", "repulsorR", "repulsorCenterL", "repulsorCenterR"])
        case (.back, .f): required.insert("radiatorVent")
        case (.back, .g): required.insert("slowFieldEmitter")
        case (.back, .h): required.insert("decoyOutlet")
        case (.back, .i): required.formUnion(rank == 3 ? ["mineLayerDrop"] : ["mineLayerDropL", "mineLayerDropR"])
        case (.back, .j): required.formUnion(rank == 5 ? ["cryoFieldPort", "cryoFieldAux"] : ["cryoFieldPort"])
        default: break
        }
    }
    return required
}

// These are the same structural dimensions as check-blueprint.cjs, in rig
// units. Export rounds to 1e-4, and recomposing a wrist transforms it twice.
private func distance(_ v: Hero.Point3) -> Double { hypot(hypot(v.x, v.y), v.z) }

private func checkJoints(_ frame: Geometry.Frame, name: String, sample: Sample, required: Set<String>) throws {
    let markers = frame.sockets.compactMapValues(Hero.Mesh.point)
    let missing = required.subtracting(markers.keys)
    try require(missing.isEmpty, "\(name) missing \(missing.sorted())")
    try require(markers.count == frame.sockets.count, "\(name) non-finite marker")
    func point(_ key: String) throws -> Hero.Point3 {
        guard let value = markers[key] else { throw Failure("\(name) missing \(key)") }
        return value
    }
    func span(_ a: String, _ b: String, _ expected: Double) throws {
        let actual = try distance(point(a) - point(b))
        try require(abs(actual - expected) < 0.002, "\(name) \(a) to \(b) expected \(expected), got \(actual)")
    }
    for slot in MountSlot.allCases where sample.loadout[slot] == nil {
        try span("socket_" + slot.rawValue, slot.rawValue, 0)
    }
    try span("chestSeat", "socket_chest", sample.loadout[.chest] == nil ? 0.73 : 4.25)
    for slot in [MountSlot.armL, .armR] {
        let side = String(slot.rawValue.suffix(1))
        let dock = "dock" + side
        try span("bearing_sh" + side, "socket_sh" + side, hypot(3.05, 3.82))
        try span("j" + side, "e" + side, 9)
        try span("e" + side, "wr" + side, 9)
        try span(dock, "socket_" + slot.rawValue, 0)
        try span(dock, "wr" + side, sample.loadout[slot] == nil ? 0 : 1.85)
        try span(dock, "wristAcross" + side, 1)
        try span(dock, "wristUp" + side, 1)
        let wrist = try point("wr" + side)
        let forward = try (wrist - point("e" + side)) / 9
        guard let basis = Geometry.WristFrame(slot: slot.rawValue, sockets: frame.sockets) else {
            throw Failure("\(name) degenerate \(slot.rawValue) wrist basis")
        }
        try require(distance(forward - basis.forward) < 0.002, "\(name) misaligned \(slot.rawValue) wrist")
        if sample.loadout[slot] != nil {
            let tip = try point(slot.rawValue) - basis.origin
            let reach = tip.x * forward.x + tip.y * forward.y + tip.z * forward.z
            try require(reach > 0, "\(name) \(slot.rawValue) tip behind receiver")
        }
    }
}

func checkGeometry(_ model: Geometry, sample: Sample, required: Set<String>) throws {
    var expected = Set<Hero.MountPart>()
    for item in sample.loadout.weapons {
        let slot = item.slot.rawValue
        switch item.weapon {
        case .saw: expected.insert(.saw(slot: slot))
        case .beltgun: expected.insert(.rotary(slot: slot))
        case .flamer where item.evolution == .supernova: expected.insert(.rotary(slot: slot))
        case .missiles:
            let count = item.evolution == .skyguard ? 2 : [1, 2, 2, 3][item.stage - 1]
            for i in 0..<count { expected.insert(.rocket(slot: slot, port: i)) }
        default: break
        }
    }
    try require(Set((model.visibilityGroups ?? []).map(\.part)) == expected, "wrong detachable parts")
    try require(!model.decals.isEmpty, "no decals")
    for (index, decal) in model.decals.enumerated() {
        if decal.face >= 0 {
            try require(model.faces[decal.face].group == decal.group, "decal \(index) on wrong moving part")
        } else {
            try require(decal.role != .shellLight && decal.material == nil, "decal \(index) detached from plate")
        }
    }
    var frames = [("idle", model.idle), ("fire", model.fire)]
    frames += model.walk.enumerated().map { ("walk \($0.offset)", $0.element) }
    frames += (model.weaponRecoil ?? []).map { ($0.slot, $0.frame) }
    for (name, frame) in frames {
        for values in [frame.decalAlpha, frame.decalRadius] {
            try require(values?.count == model.decals.count && values?.allSatisfy(\.isFinite) == true,
                        "\(name) missing or invalid decal samples")
        }
        try checkJoints(frame, name: name, sample: sample, required: required)
    }
    let links = sample.chassis.hasBranch(.legs, .g) ? SerpentineTail.linkCount : 0
    try require((model.snakeLinks?.count ?? 0) == links, "tail does not match leg module")
}

func checkMotion(_ sample: Sample, model: Geometry, mesh: Hero.Mesh, required: Set<String>) throws -> Hero.ProjectedFrame {
    func project(_ pose: Hero.Pose) throws -> Hero.ProjectedFrame {
        try require(mesh.supports(required, pose: pose), "unsupported pose \(pose)")
        let frame = mesh.project(pose)
        let finite = { (p: CGPoint) in p.x.isFinite && p.y.isFinite }
        try require(!frame.visible.isEmpty && frame.vertices.allSatisfy(finite) && frame.sockets.values.allSatisfy(finite)
                    && frame.depths?.allSatisfy(\.isFinite) == true && frame.faces.allSatisfy { $0.depth.isFinite }
                    && frame.accents.allSatisfy { $0.alpha.isFinite && $0.radius.isFinite }, "invalid projection")
        try require(required.isSubset(of: frame.sockets.keys), "missing projected sockets")
        return frame
    }
    func pose(turn: Bool, stride: Double = 0) -> Hero.Pose {
        Hero.Pose(torsoHeading: -1.1, legsHeading: turn ? -2.3 : -1.1, headHeading: turn ? -0.3 : -1.1,
                  stridePhase: 0.31, strideWeight: stride, recoil: 0, blueprint: true)
    }
    let idle = try project(pose(turn: false))
    let turn = try project(pose(turn: true))
    try require(idle.sockets["head"] != turn.sockets["head"], "head did not turn")
    for group in [Hero.Group.legs, .head, .upper] {
        let vertices = model.faces.filter { $0.group == group }.flatMap(\.indices)
        let moved = vertices.contains { idle.vertices[$0] != turn.vertices[$0] }
        try require(!vertices.isEmpty && moved == (group != .upper), "invalid independent \(group) turn")
    }
    var pose = pose(turn: true, stride: 0.9)
    if sample.chassis.hasBranch(.legs, .a) { pose.mixedTreadPhase = 0.78 }
    if sample.chassis.hasBranch(.legs, .g) {
        let trail = SerpentineTail().joints(heading: pose.legsHeading, scale: mesh.scale)
        pose.mixedTailJoints = trail.map { SIMD2($0.x, $0.y * 0.74) }
    }
    if sample.loadout[.saw] != nil { pose.mixedSawAngle = 0.7 }
    let gait = try project(pose)
    let ordinaryPose = pose
    if sample.chassis.hasBranch(.arms, .c) {
        var active = ordinaryPose
        active.fieldMove = .carousel
        active.fieldStrength = 1
        let fan = try project(active)
        for key in gait.sockets.keys where key.hasPrefix("mg") || key.hasPrefix("aux") {
            try require((gait.sockets[key] == fan.sockets[key]) == key.hasPrefix("auxShoulder"),
                        "secondary muzzle or pivot out of sync " + key)
        }
        try require(gait.sockets["armL"] == fan.sockets["armL"] &&
                    gait.sockets["armR"] == fan.sockets["armR"], "fan took over primary muzzle")
        active.fieldStrength = 0
        let stowed = try project(active)
        try require(gait.vertices == stowed.vertices && gait.sockets == stowed.sockets, "fan did not reset")
    }
    if sample.chassis.hasBranch(.arms, .a) {
        var active = ordinaryPose
        active.fieldMove = .lancet
        active.fieldStrength = 1
        let aimed = try project(active)
        for side in ["L","R"] {
            try require(gait.sockets["e" + side] == aimed.sockets["e" + side] &&
                        gait.sockets["wr" + side] != aimed.sockets["wr" + side], "charge moved elbow " + side)
        }
    }
    pose.assemblyStroke = .showcase(0.43)
    let opened = try project(pose)
    try require(opened.vertices != gait.vertices, "missing mechanical opening")
    for side in ["L","R"] {
        let key = "slot_arm" + side
        guard let part = model.components?[key], let joints = part.armJoints else {
            throw Failure("no joint partition for " + key)
        }
        let indices = joints.values.flatMap { $0 }
        try require(indices.count == Set(indices).count && indices.allSatisfy(part.faces.indices.contains),
                    "invalid solid tags on " + key)
        for hinge in ["j" + side, "e" + side] {
            try require(joints[hinge]?.isEmpty == false, "missing link " + hinge)
        }
        // Every secondary pivot stays on its support while its own elbow
        // folds. Swivelling a primary hand must leave every secondary port,
        // solid and light in exactly the original projected position.
        var swivel = ordinaryPose
        swivel.mountSwivels = ["arm" + side: side == "L" ? 0.26 : -0.26]
        let tracking = try project(swivel)
        try require(gait.sockets["e" + side] == tracking.sockets["e" + side] &&
                    gait.sockets["wr" + side] != tracking.sockets["wr" + side], "invalid elbow swivel on " + key)
        for name in part.sockets where name.hasPrefix("mg") || name.hasPrefix("aux") {
            try require(gait.sockets[name] == tracking.sockets[name], "crossed control group " + name)
            if name.hasPrefix("auxShoulder") {
                try require(joints[name]?.isEmpty == false && gait.sockets[name] == opened.sockets[name],
                            "detached secondary pivot " + name)
            } else {
                try require(gait.sockets[name] != opened.sockets[name], "stationary secondary link " + name)
            }
        }
        for (name, starts) in joints where name == "j" + side || name.hasPrefix("auxShoulder") {
            for i in starts {
                for vertex in model.faces[part.faces[i]].indices {
                    try require(gait.vertices[vertex] == tracking.vertices[vertex], "wrist twisted " + name)
                }
            }
        }
    }
    if sample.chassis.hasBranch(.arms, .b) {
        var spin = ordinaryPose
        spin.feedAngle = 0.81
        let rotated = try project(spin)
        try require(rotated.sockets == gait.sockets, "feed drum moved the weapon ports")
        for side in ["L","R"] {
            guard let part = model.components?["slot_arm" + side],
                  let lobes = part.armJoints?["feed" + side] else { throw Failure("missing drum " + side) }
            try require(lobes.count == (sample.chassis[.arms].rank == 5 ? 4 : 3), "wrong number of feed vanes")
            for (name, offsets) in part.armJoints ?? [:] {
                for offset in offsets {
                    let moved = model.faces[part.faces[offset]].indices.contains { rotated.vertices[$0] != gait.vertices[$0] }
                    try require(moved == (name == "feed" + side), "drum motion escaped " + name)
                }
            }
        }
        spin.feedAngle = 2 * .pi
        let loop = try project(spin)
        try require(zip(loop.vertices, gait.vertices).allSatisfy {
            abs($0.x - $1.x) < 0.00001 && abs($0.y - $1.y) < 0.00001
        }, "feed drum does not loop")
    }
    if sample.chassis.hasBranch(.arms, .e) {
        let hit = ChassisEffectState(id: 5, mechanic: .shove, kind: .swing, emitter: "shovePadR",
                                     position: .zero, target: .zero, heading: 0, radius: 1, time: 1,
                                     duration: 0.25, colorHex: "#ffffff")
        var push = ordinaryPose
        push.sampleArms(sample.chassis[.arms], effects: [hit], at: 1.08)
        let contact = try project(push)
        for (port, rest) in gait.sockets {
            try require((contact.sockets[port] != rest) == port.hasPrefix("shovePad"), "wrong shove motion " + port)
        }
        push.sampleArms(sample.chassis[.arms], effects: [hit], at: 1.25)
        let home = try project(push)
        try require(home.vertices == gait.vertices && home.sockets == gait.sockets, "piston return drift")
    }
    pose.assemblyStroke = .showcase(1.0)
    let closed = try project(pose)
    try require(closed.vertices == gait.vertices && closed.sockets == gait.sockets, "assembly drift after closing")
    pose = ordinaryPose
    // Exercise both halves of a duplicate including the carried emitter.
    for mount in sample.loadout.weapons where model.components?["tool_" + mount.slot.rawValue] != nil {
        let side = String(mount.slot.rawValue.suffix(1))
        var fit = WeaponFitting(before: .init(), after: sample.loadout, weapon: mount.weapon, slot: mount.slot, quiet: false)!
        fit.advance(seconds: 0.415 * fit.duration)
        HeroAttachmentMotion.install(fit, on: &pose, scale: mesh.scale, heavyArms: sample.chassis.hasBranch(.arms, .a))
        let firing = try project(pose)
        let slot = mount.slot.rawValue
        try require(firing.sockets["j"+side] == gait.sockets["j"+side], "lost shoulder pivot " + slot)
        try require(firing.sockets["docking_" + slot] != nil && firing.sockets["docking_" + slot] != firing.sockets["socket_" + slot],
                    "missing open joint " + slot)
        try require(firing.sockets[slot] != gait.sockets[slot], "stationary carried emitter " + slot)
        pose = ordinaryPose
    }
    for mount in sample.loadout.weapons {
        var before = sample.loadout
        let slot = mount.slot
        guard before.remove(at: slot), var fit = WeaponFitting.preview(before: before, after: sample.loadout, at: slot)
        else { throw Failure("cannot preview socket " + slot.rawValue) }
        fit.advance(seconds: 0.44 * fit.duration)
        HeroAttachmentMotion.install(fit, on: &pose, scale: mesh.scale, heavyArms: sample.chassis.hasBranch(.arms, .a))
        let extended = try project(pose)
        if let component = model.components?[fit.attachmentKey], !component.faces.isEmpty {
            let casting = Set(extended.faces.indices.filter { extended.faces[$0].casting })
            try require(!casting.isEmpty && casting.isSubset(of: component.faces),
                        "casting bled into adjacent mount " + slot.rawValue)
            try require(casting.contains { extended.faces[$0].opacity < extended.faces[$0].edgeAlpha },
                        "outline should form first " + slot.rawValue)
        }
        try require(extended.vertices != gait.vertices, "missing workshop installation for " + slot.rawValue)
        try require(extended.sockets["socket_" + slot.rawValue] != nil, "lost seat in preview " + slot.rawValue)
        pose = ordinaryPose
        fit.advance(seconds: fit.duration)
        HeroAttachmentMotion.install(fit, on: &pose, scale: mesh.scale, heavyArms: sample.chassis.hasBranch(.arms, .a))
        let seated = try project(pose)
        try require(seated.faces.allSatisfy { !$0.casting && $0.opacity == 1 }, "faded after lock " + slot.rawValue)
        try require(seated.vertices == gait.vertices && seated.sockets == gait.sockets,
                    "workshop preview did not settle on " + slot.rawValue)
        pose = ordinaryPose
    }
    try require(gait.vertices != turn.vertices, "stationary gait")
    for item in sample.loadout.weapons where [.beltgun, .flamer, .volt, .blaster].contains(item.weapon) {
        let slot = item.slot.rawValue, side = String(slot.suffix(1))
        let pivot = slot.hasPrefix("arm") ? "e" + side : "socket_" + slot
        pose.mountSwivels = [slot: side == "L" ? 0.23 : -0.23]
        let tracking = try project(pose)
        try require(tracking.sockets[pivot] != nil && tracking.sockets[pivot] == gait.sockets[pivot],
                    "lost mount pivot " + slot)
        try require(tracking.sockets[slot] != gait.sockets[slot] && tracking.vertices != gait.vertices,
                    "stationary swivel " + slot)
        for other in sample.loadout.weapons where other.slot != item.slot {
            let key = other.slot.rawValue
            try require(tracking.sockets[key] == gait.sockets[key], "swivel affected another socket " + slot + "/" + key)
        }
        pose = ordinaryPose
    }
    for item in sample.loadout.weapons where item.weapon == .beltgun || item.evolution == .supernova {
        let slot = item.slot.rawValue
        pose.drumAngles = [slot: 1.17]
        let spin = try project(pose)
        try require(spin.sockets[slot] != gait.sockets[slot] && spin.vertices != gait.vertices,
                    "stationary drum at " + slot)
        if item.evolution == .supernova {
            for key in [slot,slot+"Jet1",slot+"Jet2"] {
                try require(spin.sockets[key] != nil && spin.sockets[key] != gait.sockets[key], "stationary outlet " + key)
            }
        }
        for key in ["DrumPivot", "DrumAxis"] {
            try require(spin.sockets[slot + key] != nil && spin.sockets[slot + key] == gait.sockets[slot + key],
                        "moving axle at " + slot)
        }
        for other in sample.loadout.weapons where other.slot != item.slot {
            let otherPort = other.slot.rawValue
            try require(gait.sockets[otherPort] == spin.sockets[otherPort], "drum moved its neighbour " + otherPort)
        }
        pose.drumAngles = [:]
    }
    for channel in mesh.motionKeys.sorted() {
        pose.weaponRecoil = [channel: 0.8]
        _ = try project(pose)
    }
    pose.weaponRecoil = [:]
    pose.hiddenMountParts = Set((model.visibilityGroups ?? []).map(\.part))
    if !pose.hiddenMountParts.isEmpty {
        let hidden = try project(pose)
        for group in model.visibilityGroups ?? [] {
            try require(group.faces.allSatisfy { !hidden.faces[$0].visible }
                        && group.decals.allSatisfy { hidden.accents[$0].alpha == 0 }, "detached part still visible")
        }
    }
    pose.hiddenMountParts = []
    // A wrist fitting moves only the payload, even in a ready-made build
    // whose normal pose combines the forearm and its tool.
    for slot in [MountSlot.armL, .armR] {
        let key = "tool_" + slot.rawValue
        let payload = model.components?[key]?.vertices ?? []
        if slot == sample.isolate { try require(!payload.isEmpty, "no detachable tool for " + slot.rawValue) }
        guard !payload.isEmpty else { continue }
        guard let item = sample.loadout[slot],
              var stage = WeaponFitting(before: .init(), after: sample.loadout, weapon: item.weapon, slot: slot, quiet: false) else {
            throw Failure("unexpected wrist payload")
        }
        stage.advance(seconds: stage.duration * 0.42)
        guard let basis = Geometry.WristFrame(slot: slot.rawValue, sockets: model.idle.sockets) else {
            throw Failure("missing wrist frame for " + key)
        }
        try require(distance(stage.offset / distance(stage.offset) - basis.forward) < 0.002,
                    "payload must leave along the wrist axis in " + key)
        let offset = HeroAttachmentMotion.project(stage.offset, heading: pose.torsoHeading, scale: mesh.scale)
        pose.attachmentOffsets = [stage.attachmentKey: offset]
        let extended = try project(pose)
        let moving = Set(payload)
        for i in gait.vertices.indices {
            let delta = moving.contains(i) ? offset : .zero
            try require(abs(extended.vertices[i].x - gait.vertices[i].x - delta.x) < 1e-6 &&
                        abs(extended.vertices[i].y - gait.vertices[i].y - delta.y) < 1e-6,
                        "wrist fitting displaced the wrong vertices in " + key)
        }
        for marker in ["armSeatL", "armSeatR", "socket_" + slot.rawValue] {
            try require(extended.sockets[marker] == gait.sockets[marker], "moved arm anchor " + marker)
        }
    }
    let spread = HeroAttachmentMotion.spread(0.6, torso: pose.torsoHeading, legs: pose.legsHeading, scale: mesh.scale)
    pose.attachmentOffsets = HeroAttachmentMotion.attachments(spread)
    let split = try project(pose)
    try checkAttachments(model, from: gait, to: split, offsets: pose.attachmentOffsets)
    pose.attachmentOffsets = [:]
    pose.attachmentRotations["slot_armL"] = SIMD4(0, 0, 1, 0.4)
    let rotated = try project(pose)
    try require(rotated.sockets["armL"] != gait.sockets["armL"] && rotated.sockets["armR"] == gait.sockets["armR"],
                "rotation escaped its arm or left the emitter behind")
    pose.attachmentRotations["slot_armL"] = SIMD4(0, 0, 0, 1)
    try require(!mesh.supports(required, pose: pose), "accepted zero rotation axis")
    pose.attachmentRotations = [:]
    pose.attachmentOffsets["part_head"] = SIMD3(.nan, 0, 0)
    try require(!mesh.supports(required, pose: pose), "accepted non-finite displacement")
    pose.attachmentOffsets = [:]
    pose.driveBoost = 1
    pose.dashLean = 0.9
    if sample.chassis.hasBranch(.legs, .c) { pose.spiderFold = 0.7 }
    let dash = try project(pose)
    try require(dash.sockets["head"] != gait.sockets["head"], "missing dash lean")
    if pose.spiderFold > 0 { try require(dash.sockets["ankleL1"] != gait.sockets["ankleL1"], "missing spider fold") }
    return idle
}

// Every face, decal and emitter follows its component, including a replacement
// payload mounted on a separately baked sleeve. Compare in scene coordinates.
private func checkAttachments(_ model: Geometry, from start: Hero.ProjectedFrame, to end: Hero.ProjectedFrame,
                              offsets: [String: Hero.Point3]) throws {
    guard let parts = model.components, let before = start.depths, let after = end.depths else {
        throw Failure("missing attachment data")
    }
    var seen = Set<Int>()
    for (key, part) in parts {
        guard let indices = part.vertices else { throw Failure("missing vertices for \(key)") }
        let vertices = Set(indices)
        try require(seen.isDisjoint(with: vertices), "overlapping attachment \(key)")
        seen.formUnion(vertices)
        for id in part.faces {
            try require(vertices.isSuperset(of: model.faces[id].indices), "detached face in \(key)")
        }
        for id in part.decals {
            try require(vertices.isSuperset(of: model.decals[id].points), "detached decal in \(key)")
        }
        // An empty shoulder can consist entirely of its bearing markers.
        guard !vertices.isEmpty || key.hasPrefix("slot_") else { continue }
        let owner = key == "part_trim" ? "part_core" : key.replacingOccurrences(of: "tool_", with: "slot_")
        guard let delta = offsets[owner] else { throw Failure("unknown attachment \(owner)") }
        func follows(_ a: CGPoint, _ b: CGPoint) -> Bool {
            abs(b.x - a.x - delta.x) < 1e-6 && abs(b.y - a.y - delta.y) < 1e-6
        }
        for i in indices {
            // The verification projection uses Double. The depth buffer
            // receives XYZ as Float, including the multiply by model scale.
            // Bound its rounding error by the magnitudes of BOTH operands,
            // even where depth itself is near zero through cancellation.
            let p = start.world[i], q = end.world[i]
            let size = max(1, abs(p.y), abs(p.z), abs(q.y), abs(q.z))
            let tolerance = 8 * Double(size.ulp)
            let error = abs(after[i] - before[i] - delta.z)
            try require(follows(start.vertices[i], end.vertices[i]) && error < tolerance,
                        "incorrect projected displacement in \(key) at \(i), depth error \(error) / \(tolerance)")
        }
        for marker in part.sockets {
            guard let a = start.sockets[marker], let b = end.sockets[marker], follows(a, b) else {
                throw Failure("detached \(marker) on \(key)")
            }
        }
    }
    try require(seen == Set(start.vertices.indices), "unassigned attachment vertices")
}

/// Compare both sides of the actual rig replacement. The hand can change
/// shape, but the shoulder, elbow, wrist and docking point must stay put.
func checkWristHandoff(_ sample: Sample, slot: MountSlot, bare: RobotLoadout, before: Hero.Mesh, after: Hero.Mesh) throws {
    let side = String(slot.rawValue.suffix(1))
    let joints = ["j" + side, "e" + side, "wr" + side, "socket_" + slot.rawValue]
    guard let fitting = WeaponFitting.preview(before: bare, after: sample.loadout, at: slot) else {
        throw Failure("missing wrist preview")
    }
    for heading in [-1.94, 0.1] {
        func project(_ mesh: Hero.Mesh, phase: Double) -> Hero.ProjectedFrame {
            var stage = fitting
            stage.advance(seconds: phase * stage.duration)
            var pose = Hero.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                 stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
            HeroAttachmentMotion.install(stage, on: &pose, scale: mesh.scale,
                                         heavyArms: sample.chassis.hasBranch(.arms, .a))
            return mesh.project(pose)
        }
        let resting = project(before, phase: 0), lifted = project(before, phase: 0.3899)
        let attached = project(after, phase: 0.3901)
        try require(resting.sockets["wr" + side] != lifted.sockets["wr" + side], "empty wrist never lifted")
        for joint in joints {
            guard let a = lifted.sockets[joint], let b = attached.sockets[joint] else {
                throw Failure("missing wrist marker " + joint)
            }
            let drift = hypot(a.x-b.x, a.y-b.y)
            try require(drift < 0.035, "\(joint) shifted by \(drift) at insertion")
        }
    }
}

// A standalone portrait has no torso, locomotion controller or weapon tracks.
// Exercise the same compact donors a player can rotate in the workshop.
func checkPartPortraits(cache: inout [String: Asset]) throws {
    var donors = [String: ChassisModule]()
    for part in [ChassisPart.head, .arms, .legs, .core] {
        let catalog = part.chassisDefinition
        for robot in RobotID.allCases {
            for rank in 0...ChassisBuild.maxRank {
                let branches: [ChassisBranchID?] = rank < ChassisBuild.branchRank ? [nil] : catalog.branches.map { $0.id }
                for branch in branches {
                    let editions = branch.flatMap(catalog.branch)?.variants ?? []
                    for variant in [nil] + editions.map({ Optional($0.id) }) {
                        guard let module = ChassisModule(part: part, rank: rank, branch: branch, variant: variant)
                        else { continue }
                        guard let donor = LiveMixedHeroFit.portrait(robot: robot, module: module) else {
                            throw Failure("no card for \(robot.rawValue) \(module)")
                        }
                        donors[donor] = module
                    }
                }
            }
        }
    }
    var driveFrames = 0
    var actionFrames = 0
    for key in donors.keys.sorted() {
        let path = catalogURL.appendingPathComponent("LiveMixedHeroMesh-\(key).dataset/LiveMixedHeroMesh.json")
        let asset = try cache[key] ?? JSONDecoder().decode(Asset.self, from: Data(contentsOf: path))
        cache[key] = asset
        let mesh = try renderMesh(asset.model, base: asset, label: key)
        let decals = asset.model.decals
        let module = donors[key]!
        let arm = module.part == .arms
        if arm {
            guard let part = asset.model.components?.values.first, asset.model.components?.count == 1,
                  let joints = part.armJoints, !joints.isEmpty else { throw Failure("incomplete arm in " + key) }
            let side = String(part.anchor.suffix(1))
            try require(part.anchor == "armSeat" + side && joints["j" + side] != nil && joints["e" + side] != nil,
                        "missing shoulder/elbow in " + key)
            let rest = asset.model.idle.sockets
            try require(rest["wr" + side] == rest["dock" + side], "armed wrist used for " + key)
            try require(asset.model.faces.allSatisfy { $0.group == .upper }, "unexpected parts in " + key)
        } else if module.part == .core {
            try require(asset.model.components?["part_core"]?.actuators?["reactorCell"] != nil, "dead portrait " + key)
        } else if module.part == .legs {
            try require(asset.model.faces.allSatisfy { $0.group == .legs }, "mixed portrait " + key)
        } else {
            try require(asset.model.faces.allSatisfy { $0.group == .head }, "\(key) non-head geometry in portrait")
        }
        for heading in 0..<8 {
            let angle = Double(heading) * .pi / 4
            var pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                 stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
            let rest = mesh.project(pose)
            try require(!rest.visible.isEmpty && rest.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite },
                        "\(key) empty or invalid portrait \(heading)")
            if module.part == .core {
                var demo = pose
                WorkshopModuleSample(subject:.reactor,time:1.15,reduceMotion:false).apply(to:&demo)
                let open = mesh.project(demo)
                try require(rest.sockets["reactor"] != open.sockets["reactor"] && rest.sockets["waist"] == open.sockets["waist"],
                            "cell lost or detached " + key)
                continue
            }
            if module.part == .legs {
                guard let still = rest.geometryBounds else { throw Failure("empty drive " + key) }
                var envelope = still
                var deployed = pose
                WorkshopModuleSample(subject: .drive,time: 0.30,reduceMotion: true).apply(to: &deployed)
                let held = mesh.project(deployed)
                guard let wide = held.geometryBounds, held.vertices != rest.vertices,
                      rest.sockets["pelvis"] == held.sockets["pelvis"] else {
                    throw Failure("drive bracket shifted or deployment missing " + key)
                }
                envelope = envelope.union(wide)
                for frame in 0..<12 {
                    var stride = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                           stridePhase: Double(frame)/12, strideWeight: 1, recoil: 0)
                    stride.blueprint = true
                    guard let moving = mesh.project(stride).geometryBounds else { throw Failure("empty gait " + key) }
                    envelope = envelope.union(moving)
                }
                if heading == 3 || heading == 7 {
                    for time in 0...24 {
                        var sample = pose
                        WorkshopModuleSample(subject: .drive,time: Double(time)/15,reduceMotion: false).apply(to: &sample)
                        guard let bounds = mesh.project(sample).geometryBounds else { throw Failure("empty fitting " + key) }
                        for canvas in [CGSize(width:278,height:140),CGSize(width:358,height:315),
                                       CGSize(width:355,height:595),CGSize(width:480,height:775)] {
                            let scale = WorkshopArmFraming.scale(for: envelope, unit: CGFloat(mesh.scale), canvas: canvas)
                            let half = max(envelope.midX-bounds.minX,bounds.maxX-envelope.midX)
                            let h = max(envelope.midY-bounds.minY,bounds.maxY-envelope.midY)
                            try require(half*scale < canvas.width/2-50 && h*scale < canvas.height*0.47,
                                        "drive extends beyond stage " + key)
                        }
                        driveFrames += 1
                    }
                }
                continue
            }
            if arm {
                let side = key.hasPrefix("run-armR-") ? "R" : "L"
                func demo(_ time: Double, quiet: Bool) -> Hero.ProjectedFrame {
                    var action = pose
                    WorkshopModuleSample(subject: .arms(module), time: time, reduceMotion: quiet).apply(to: &action)
                    return mesh.project(action)
                }
                let active = demo(0.80, quiet: false)
                try require(rest.sockets["j"+side] == active.sockets["j"+side]
                            && rest.sockets["wr"+side] != active.sockets["wr"+side],
                            "\(key) arm preview does not rotate around the shoulder")
                try require(demo(1.63, quiet: false).vertices == rest.vertices, "\(key) preview did not return")
                let held = demo(0.30, quiet: true)
                try require(held.vertices == demo(1.05, quiet: true).vertices && held.vertices != rest.vertices,
                            "\(key) reduced motion does not hold a single pose")
                // The workshop mirrors left-arm close-ups. Exercise both
                // actual views, including the wrist at peak extension.
                if (side == "L" ? [1, 5] : [3, 7]).contains(heading) {
                    guard let idle = rest.geometryBounds, let open = held.geometryBounds else {
                        throw Failure("empty arm frame in " + key)
                    }
                    let bounds = idle.union(open)
                    let panels = [CGSize(width: 278, height: 140), CGSize(width: 358, height: 315),
                                  CGSize(width: 355, height: 595), CGSize(width: 480, height: 775)]
                    let limits = panels.map { canvas -> CGRect in
                        let scale = WorkshopArmFraming.scale(for: bounds, unit: CGFloat(mesh.scale), canvas: canvas)
                        let halfWidth = (canvas.width / 2 - 51) / scale
                        let halfHeight = canvas.height / 2 / scale
                        return CGRect(x: bounds.midX - halfWidth, y: bounds.midY - halfHeight,
                                      width: halfWidth * 2, height: halfHeight * 2)
                    }
                    for step in 0..<50 {
                        guard let frame = demo(Double(step) / 30, quiet: false).geometryBounds,
                              limits.allSatisfy({ panel in
                                  // Compare the four edges directly. On Linux CGRect.contains
                                  // may round the intersection and reject an interior rectangle.
                                  panel.minX <= frame.minX && panel.maxX >= frame.maxX
                                      && panel.minY <= frame.minY && panel.maxY >= frame.maxY
                              }) else {
                            throw Failure("\(key) arm reaches a control at \(heading)/\(step)")
                        }
                        actionFrames += 1
                    }
                }
                continue
            }
            guard heading == 7 else { continue }
            pose.helmetSignal = 1
            pose.radarSweep = 1
            let action = mesh.project(pose)
            for name in ["neck","headOptic","eyeL","eyeR","hackEmitter"] {
                try require(rest.sockets[name] == action.sockets[name], "\(key) displaced emitter \(name)")
            }
            for (index, d) in decals.enumerated() {
                switch d.role {
                case .hackerBlade, .visorShutter, .radarCursor:
                    try require(d.points.allSatisfy { rest.vertices[$0] != action.vertices[$0] },
                                "\(key) motionless \(d.role!)")
                case .visorFlash:
                    try require(rest.accents[index].alpha == 0 && action.accents[index].alpha == 1, "\(key) visor timing")
                default: break
                }
            }
            if rest.sockets["hackEmitter"] != nil {
                for side in ["L","R"] {
                    let tip = "hackerWing" + side, pivot = "hackerHinge" + side
                    try require(rest.sockets[tip] != action.sockets[tip] && rest.sockets[pivot] == action.sockets[pivot],
                                "\(key) detached receiver \(side)")
                }
            }
        }
    }
    var pose = Hero.Pose(torsoHeading: 0, legsHeading: 0, headHeading: 0, stridePhase: 0, strideWeight: 0, recoil: 0)
    func effect(_ mechanic: ChassisMechanic, _ kind: WeaponEffectKind, _ emitter: String? = nil) -> ChassisEffectState {
        ChassisEffectState(id: 1, mechanic: mechanic, kind: kind, emitter: emitter, position: .zero, target: .zero,
                           heading: 0, radius: 1, time: 1, duration: 0.3, colorHex: "#ffffff")
    }
    pose.sampleHelmet(.e, effects: [effect(.hacker, .beam)], at: 1.15)
    try require(pose.helmetSignal == 0, "ally fire opened the pilot's receivers")
    let activations: [(ChassisBranchID, ChassisEffectState, WorkshopModuleSample.Subject)] = [
        (.a, effect(.tacticalAI, .impact), .tactical),
        (.b, effect(.radarPulse, .blast), .radar(pulses: true)),
        (.c, effect(.visor, .beam, "eyeL"), .visor),
        (.e, effect(.hacker, .beam, "hackEmitter"), .hacker),
    ]
    for (branch, event, subject) in activations {
        pose.sampleHelmet(branch, effects: [event], at: 0.99)
        try require(pose.helmetSignal == 0, "early pulse")
        pose.sampleHelmet(branch, effects: [event], at: 1.15)
        try require(pose.helmetSignal == 1, "missed pulse")
        try require((pose.radarSweep != 0) == (branch == .b), "wrong scanner")
        pose.sampleHelmet(branch, effects: [event], at: 1.31)
        try require(pose.helmetSignal == 0, "stale pulse")
        pose.sampleHelmet(nil, effects: [event], at: 1.15)
        try require(pose.helmetSignal == 0 && pose.radarSweep == 0, "stale animation after head exchange")
        let live = WorkshopModuleSample(subject: subject, time: 0.39, reduceMotion: false)
        live.apply(to: &pose)
        try require(pose.helmetSignal > 0 && (pose.radarSweep != 0) == (branch == .b), "workshop preview")
        pose.sampleHelmet(nil, effects: [], at: 0)
        let reduced = WorkshopModuleSample(subject: subject, time: 0.39, reduceMotion: true)
        reduced.apply(to: &pose)
        try require(pose.helmetSignal == 1 && pose.radarSweep == 0 && reduced.scanAngle(rank: 5) == 0,
                    "reduced motion must hold a still preview")
    }
    let heads = donors.values.filter { $0.part == .head }.count
    let legs = donors.values.filter { $0.part == .legs }.count
    let cores = donors.values.filter { $0.part == .core }.count
    print("\(heads) head, \(donors.count - heads - legs - cores) arm, \(legs) drive, \(cores) reactor portraits tested across 8 views")
    print("\(driveFrames) drive assembly frames checked against four inspector sizes")
    print("\(actionFrames) arm animation frames checked against four inspector sizes")
}
