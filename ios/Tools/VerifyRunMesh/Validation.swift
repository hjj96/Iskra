// Check both battle emitters and the structural anchors used by assembly previews.
func requiredMarkers(_ sample: Sample) -> Set<String> {
    var required = BattleArmoryPresentation.requiredLiveSockets(for: sample.loadout)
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
        case .trigon:
            for i in 0..<(item.evolution == .triad ? 2 : 1) { expected.insert(.triangle(slot: slot, port: i)) }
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
    try require(gait.vertices != turn.vertices, "stationary gait")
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
              var stage = WeaponFitting(before: .init(), after: sample.loadout, weapon: item.weapon, quiet: false) else {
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
            try require(follows(start.vertices[i], end.vertices[i]) && abs(after[i] - before[i] - delta.z) < 1e-6,
                        "incorrect projected displacement in \(key)")
        }
        for marker in part.sockets {
            guard let a = start.sockets[marker], let b = end.sockets[marker], follows(a, b) else {
                throw Failure("detached \(marker) on \(key)")
            }
        }
    }
    try require(seen == Set(start.vertices.indices), "unassigned attachment vertices")
}
