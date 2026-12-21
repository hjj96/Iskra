// Check the pens actually used by the game. A fitted campaign officer
// needs a depth mask where its kit meets the hull. The ordinary horde
// uses the smaller sorted-face path without a per-pixel scratch plane.
func checkVisualStyle(cache: inout [String: Asset]) throws {
    try checkIntersectingPlates()
    try checkTrackGuard(cache: &cache)
    try checkServiceRails(cache: &cache)
    try checkRetrofits(cache: &cache)
    let actors: [Hero.AssetFamily] = [.enemy, .hammer, .serpent, .warden, .dockkeeper, .hive, .sluice, .reaper]
    let folders = try FileManager.default.contentsOfDirectory(atPath: catalogURL.path).sorted()
    var actorCount = 0, poseCount = 0, robotCount = 0
    var kitFits = 0
    let kits = try (["captain"] + CampaignEliteAffix.allCases.map(\.rawValue)).map { key in
        let dir = "LiveEnemyMesh-kit-" + key + ".dataset"
        let url = catalogURL.appendingPathComponent(dir).appendingPathComponent("LiveEnemyMesh.json")
        return try JSONDecoder().decode(Asset.self,from:Data(contentsOf:url))
    }
    typealias Layers = BattleAssemblyLayers
    let foreground = Layers.actor - Layers.worldEffects
    try require(BattleThreatLayer.floorEdge < 10 && BattleThreatLayer.floorSafety < 10,
                "warnings no longer below the first actor")
    try require(Layers.exposure < Layers.worldEffects + Layers.charge &&
                Layers.charge < Layers.wave && Layers.wave < Layers.fragments &&
                Layers.fragments < foreground && foreground < Layers.contact,
                "broad assembly effects no longer behind the displayed robot")
    try checkOpeningPair(cache: &cache)
    try checkInduction(cache: &cache)
    var sample = Sample(.iskra)
    for family in actors {
        let name = "Live\(family.rawValue)Mesh"
        let entries = folders.filter { $0.hasPrefix(name + "-") && $0.hasSuffix(".dataset") }
        try require(!entries.isEmpty, "no assets for \(name)")
        for folder in entries {
            let path = catalogURL.appendingPathComponent(folder).appendingPathComponent(name + ".json")
            let d = try JSONDecoder().decode(Asset.self, from: Data(contentsOf: path))
            guard let source = Hero.Mesh.point(d.light),
                  let mesh = Hero.Mesh(d.model, pitch: d.pitch, light: source, family: family,
                                       referenceRadius: d.referenceRadius, framePeriod: d.framePeriod,
                                       projectionCenter: d.projectionCenter, canvas: d.canvas)
            else { throw Failure("invalid \(folder)") }
            let key = String(folder.dropLast(".dataset".count))
            let fit = LiveMixedHeroFit(baseModel: key, replacements: [:], scale: d.model.scale, restLift: d.lift ?? 0)
            if family == .enemy && !key.hasPrefix("LiveEnemyMesh-kit-")
                && !key.hasPrefix("LiveEnemyMesh-vanguard-") && !key.hasPrefix("LiveEnemyMesh-escort-") {
                for (n, kit) in kits.enumerated() {
                    guard let diameter = kit.referenceRadius,
                          let assembled = d.model.fittingOfficer(kit.model, reference: diameter),
                          let rig = Hero.Mesh(assembled,pitch:d.pitch,light:source,family:.enemy,
                                              referenceRadius:d.referenceRadius,framePeriod:d.framePeriod,
                                              projectionCenter:d.projectionCenter,canvas:d.canvas)
                    else { throw Failure("invalid fitting \(key) + kit \(n)") }
                    for step in [assembled.idle,assembled.fire] + assembled.walk {
                        try require(step.sockets["officerStem"] == step.sockets["officerBase"],
                                    "floating joint \(key) + \(n)")
                    }
                    let bearing = Double(kitFits%11) * .pi / 5.5
                    let pose = Hero.Pose(torsoHeading:bearing,legsHeading:bearing,headHeading:bearing,
                                         stridePhase:0.39,strideWeight:1,recoil:0,blueprint:false)
                    let frame = rig.project(pose)
                    try require(frame.depths != nil && frame.visible.contains(where: { $0 >= d.model.faces.count }),
                                "fitting not visible \(key) + \(n)")
                    if key.hasPrefix("LiveEnemyMesh-rust-") { try checkPixelOutput(frame,label:key) }
                    kitFits += 1
                }
            }
            actorCount += 1
            for h in 0..<8 {
                let angle = Double(h) * .pi / 4
                let pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                     stridePhase: 0.23, strideWeight: 1, recoil: 0, blueprint: false)
                let frame = mesh.project(pose)
                if h == 2 || h == 6 { try checkPixelOutput(frame, label:key) }
                try require((frame.depths != nil) == key.hasPrefix("LiveEnemyMesh-kit-") && !frame.visible.isEmpty, "invalid field frame \(key)")
                for i in frame.visible {
                    let pen = frame.lineStyle(at: i)
                    try require(pen.crease > 0 && pen.crease < pen.outer && pen.creaseOpacity < pen.opacity,
                                "lost edge hierarchy at \(key) face \(i)")
                }
                poseCount += 1
                if !exportPath.isEmpty && (h == 7 || (h == 6 && (key.contains("rust") || family != .enemy))) {
                    sample.name = key + "-\(h)"
                    try exportJSON(sample, base: d, fit: fit, geometry: d.model, projected: frame)
                }
            }
        }
    }

    var robots = RobotID.allCases.map { Sample($0) }
    robots += WorkshopReadyBuild.catalog.map { Sample("catalog-" + $0.id.rawValue, $0.blueprint) }
    robots += WorkshopShowcase.frames.map { Sample($0.id.key, $0.blueprint) }
    robots += sixPortStudies()
    if !exportPath.isEmpty { try exportGalleryFrames() }
    try checkDecoys(robots, cache: &cache)
    for rig in robots {
        let (fit, base, geometry) = try compose(rig, cache: &cache)
        let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
        for h in 0..<8 {
            let angle = Double(h) * .pi / 4
            for walk in [false, true] {
                var pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                     stridePhase: walk ? 0.18 : 0, strideWeight: walk ? 1 : 0,
                                     recoil: 0, blueprint: true)
                pose.isFitting = false
                let frame = mesh.project(pose)
                if h == 6 { try checkPixelOutput(frame, label:rig.name) }
                let pens = frame.visible.map { frame.lineStyle(at: $0) }
                try require(frame.depths != nil && !pens.isEmpty, "no projected robot \(rig.name)")
                try require(pens.allSatisfy { $0.crease < $0.outer && $0.creaseOpacity <= $0.opacity },
                            "lost robot folds \(rig.name) at heading \(h)")
                try require(pens.contains { $0.outer >= 0.80 && $0.opacity >= 0.98 },
                            "no clear primary contour on \(rig.name)")
                if h == 6 {
                    let bezel = frame.visible.filter { mesh.faces[$0].intakeRim }
                    try require(!bezel.isEmpty && bezel.allSatisfy { frame.lineStyle(at: $0).opacity >= 0.87 },
                                "unreadable rim \(rig.name)")
                }
                robotCount += 1
                if !exportPath.isEmpty && [5, 6, 7, 0].contains(h) {
                    var requested = rig
                    requested.name += "-\(h)-\(walk ? "move" : "rest")"
                    try exportJSON(requested, base: base, fit: fit, geometry: geometry, projected: frame)
                }
            }
        }
    }
    for weapon in WeaponID.allCases {
        let name = "equipment-mark-" + weapon.rawValue
        let png = catalogURL.appendingPathComponent(name + ".imageset/\(name).png")
        let data = try Data(contentsOf: png)
        try require(data.count >= 24 && data[16..<24].elementsEqual([0, 0, 0, 96, 0, 0, 0, 96]), "bad pocket icon \(name)")
    }
    try require(kitFits > 0,"no officer kits were mounted")
    print("\(kitFits) officer fittings seated through idle, gait and strike")
    print("\(actorCount) actor meshes in \(poseCount) headings, \(robotCount) robot poses, \(WeaponID.allCases.count) HUD marks")
}

/// Sample each loadout with the actual three decoy ranks and their body radii.
/// The projection stays still while the origin falls towards the marker.
private func checkDecoys(_ robots: [Sample], cache: inout [String: Asset]) throws {
    try require(DecoyLayout(bounds: .zero, radius: 10) == nil &&
                DecoyLayout(bounds: .infinite, radius: 14) == nil &&
                DecoyLayout(bounds: CGRect(x: 0, y: 0, width: 10, height: 20), radius: 0) == nil,
                "accepted invalid decoy bounds")
    var count = 0
    var spacing = CGFloat.infinity
    var radii = Set<CGFloat>()
    var placements: [String: [CGFloat]] = [:]
    for rig in robots {
        for rank in 3...5 {
            var request = rig
            guard let module = ChassisModule(part: .back, rank: rank, branch: .h) else {
                throw Failure("missing decoy emitter")
            }
            request.chassis.fit(module)
            guard let stats = request.chassis.parameters(for: .decoy) else {
                throw Failure("inactive decoy on \(rig.name)")
            }
            let radius = CGFloat(stats.number("body"))
            radii.insert(radius)
            let (fit, base, geometry) = try compose(request, cache: &cache)
            let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
            for h in 0..<8 {
                let angle = Double(h) * .pi / 4
                let pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                     stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
                let frame = mesh.project(pose)
                guard let bounds = frame.geometryBounds, let art = DecoyLayout(bounds: bounds, radius: radius) else {
                    throw Failure("decoy could not project \(rig.name)")
                }
                let x = max(abs(bounds.minX), abs(bounds.maxX)) * art.scale
                let feet = bounds.minY * art.scale + art.offset
                try require(x <= radius * 2.521 && feet >= -radius * 0.521 && feet <= radius * 0.061,
                            "decoy outside its footprint \(rig.name)")
                try require(art.scale * bounds.height >= 1.15 * radius, "decoy too small \(rig.name)")
                for tick in 0...10 {
                    let origin = 28 * (1 - CGFloat(tick) / 10) + art.offset
                    let crown = origin + bounds.maxY * art.scale
                    let barBottom = origin + art.bar - 1.6
                    spacing = min(spacing, barBottom - crown)
                    count += 1
                }
                if !exportPath.isEmpty && rank == 5 && h == 7 {
                    request.name = "decoy-" + rig.name
                    placements[request.name] = [art.scale, art.offset, art.bar, radius]
                    try exportJSON(request, base: base, fit: fit, geometry: geometry, projected: frame)
                }
            }
        }
    }
    try require(count == robots.count * 3 * 8 * 11 && radii.count == 3 && spacing >= 2.39,
                "incorrect decoy sizes or obscured health bars")
    if !exportPath.isEmpty {
        let path = URL(fileURLWithPath: exportPath).appendingPathComponent("decoy-placements.json")
        try JSONEncoder().encode(placements).write(to: path)
    }
    print("\(count) decoy landing poses, minimum bar clearance \(String(format: "%.2f", Double(spacing)))")
}

/// Share the fitted Swift data with the off-line thumbnail exporter.
/// The gallery and the icons must never maintain two lists of loadouts.
private func exportGalleryFrames() throws {
    let gallery = WorkshopShowcase.frames + WorkshopShowcase.loadedFrames
    let studies = gallery.map { Sample($0.portraitKey, $0.blueprint) } + RobotID.allCases.map(Sample.hangar)
    let states = studies.map { build -> [String: Any] in
        var parts = [String: [String: Any]](), slots = [String: [String: Any]]()
        for module in build.chassis.modules {
            var part: [String: Any] = ["rank": module.rank]
            part["branch"] = module.branch?.rawValue
            part["finish"] = module.finish?.rawValue
            part["variant"] = module.variant
            parts[module.part.rawValue] = part
        }
        for item in build.loadout.weapons {
            slots[item.slot.rawValue] = ["id": item.weapon.rawValue, "stage": item.stage]
        }
        return ["id": build.name, "base": build.robot.rawValue, "parts": parts, "slots": slots]
    }
    let output = URL(fileURLWithPath: exportPath).appendingPathComponent("gallery-frames.json")
    try JSONSerialization.data(withJSONObject: states, options: [.sortedKeys]).write(to: output)
}

/// Replay the first fitting from the actual quick sortie. These are the
/// same meshes, heading, joints and mounting stroke as the compact card.
private func checkOpeningPair(cache: inout [String: Asset]) throws {
    let battle = Battle(robot: .iskra, seed: 7, configuration: SharedSortie.configuration, armoryEnabled: true)
    for _ in 0..<2_400 {
        battle.step(seconds: 1 / 60, movement: .zero)
        if battle.snapshot.phase == .choosingUpgrade { break }
    }
    let choice = battle.snapshot
    guard choice.hud.level == 2, let current = choice.loadout, let shell = choice.chassis,
          let pair = ArmoryChoicePreview.openingPair(in: current, offers: battle.additionalMountChoices),
          let stage = WeaponFitting.preview(before: current, after: pair.loadout, at: pair.second.slot),
          stage.wakeSequence == [.armL, .armR]
    else { throw Failure("opening copy was not offered") }
    var requested = Sample(.iskra)
    requested.chassis = shell
    let angle = Double(pair.heading) * .pi / 4
    var last: RobotLoadout?
    var prepared: (LiveMixedHeroFit, Asset, Geometry, Hero.Mesh)?
    var signatures = Set<Int>(), pulses = Set<MountSlot>()
    let steps = Int(ceil(stage.duration * 60))
    for i in 0...steps {
        var phase = stage
        phase.advance(seconds: min(stage.duration, Double(i) / 60))
        requested.loadout = phase.loadout
        requested.name = String(format: "pair-%03d", i)
        if last != requested.loadout {
            let (fit, base, geometry) = try compose(requested, cache: &cache)
            prepared = (fit, base, geometry, try renderMesh(geometry, base: base, label: fit.renderKey))
            last = requested.loadout
        }
        guard let (fit, base, geometry, mesh) = prepared else { throw Failure("no preview rig") }
        var pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                             stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
        if !phase.isComplete {
            HeroAttachmentMotion.install(phase, on: &pose,
                                         scale: ChassisGait.modelScale(robot: .iskra, formScale: shell.form.scale),
                                         heavyArms: shell.hasBranch(.arms, .a))
        }
        for slot in stage.wakeSequence where phase.wake(at: slot) != nil { pulses.insert(slot) }
        let frame = mesh.project(pose)
        try require(frame.depths != nil && !frame.visible.isEmpty && frame.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite },
                    "missing preview frame \(i)")
        try require(requiredMarkers(requested).isSubset(of: frame.sockets.keys), "missing preview socket \(i)")
        if (0.39...0.86).contains(phase.progress) {
            guard let gun = frame.sockets["armL"], let center = frame.sockets["core"],
                  gun.x > center.x + CGFloat(mesh.scale * 10)
            else { throw Failure("opening tool obscures the turbine on frame \(i)") }
        }
        signatures.insert(Int(frame.vertices.reduce(0.0) { $0 + Double($1.x) * 2.8 + Double($1.y) } * 100))
        if !exportPath.isEmpty {
            try exportJSON(requested, base: base, fit: fit, geometry: geometry, projected: frame)
        }
    }
    try require(signatures.count >= steps / 2 && pulses == [.armL, .armR] && last == pair.loadout,
                "incomplete preview \(signatures.count) / \(pulses)")
    try require(battle.snapshot == choice, "preview changed the battle")
    print("\(steps + 1) paired fitting frames at 60 Hz, \(signatures.count) poses, both sockets activated")
}


/// A turntable can fit while a partly built machine loses both shoulders.
/// Use the same camera as the home screen and the full-rack reveal. Include
/// the frame on either side of the swap, even at a 30 Hz display cadence.
private func checkRigFraming(_ entry: WorkshopShowcase, mesh: Hero.Mesh) throws -> (Int, CGFloat) {
    var bounds = CGRect.null, poses = 0, clearance = CGFloat.infinity
    let tour = HangarShowcase()
    func pose(_ heading: Double) -> Hero.Pose {
        Hero.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                  stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
    }
    for i in 0..<8 {
        guard let held = mesh.project(pose(Double(i) * .pi / 4)).geometryBounds else { throw Failure("empty turntable") }
        bounds = bounds.union(held)
    }
    let sizes: [CGSize] = [.init(width: 288, height: 210), .init(width: 362, height: 338),
                           .init(width: 398, height: 318), .init(width: 664, height: 390)]
    let low = min(0, bounds.minY), high = max(0, bounds.maxY)
    let phases = [0.13,0.22,0.29,0.32,0.35,0.37,0.39,0.41,0.4299,0.43,0.45,
                  0.461,0.48,0.50,0.51,0.514,0.52,0.533,0.54,0.57,0.60,0.64,0.68,0.74,0.78,0.83,0.90,0.97]
    var worst = ""

    for home in [true, false] {
        let angles: [Double] = home ? [-1.70, -1.32, -0.94] : (0..<8).map { Double($0) * .pi / 4 }
        for start in angles {
            var shapes = Set<Int>()
            for phase in phases where home || phase >= RigAssembly.swap {
                var moving = pose(start)
                let framing: CGFloat
                if home {
                    let f = tour.frame(at: HangarShowcase.hold + phase*HangarShowcase.change)
                    let sample = HangarStagePose(frame:f, heading:start, moving:true)
                    sample.apply(to: &moving, scale:mesh.scale)
                    framing = CGFloat(0.95 - 0.31*f.spread)
                } else {
                    let time = (phase-RigAssembly.swap)/(1-RigAssembly.swap)*RigAssembly.unveiling
                    let sample = WorkshopModuleSample(subject:.reactor, time:time, reduceMotion:false,
                                                       fullRack:entry.blueprint.loadout, assembling:true)
                    moving = pose(sample.inspectionHeading(from:start))
                    moving.isFitting = true
                    sample.apply(to:&moving, scale:mesh.scale)
                    framing = CGFloat(sample.rackFraming)
                }
                let view = mesh.project(moving)
                guard let rig = moving.rig, let box = view.geometryBounds,
                      let hub = view.sockets["reactor"], let rim = view.sockets["reactorRim"] else {
                    throw Failure("missing assembly or turbine \(entry.portraitKey) \(phase) \(start)")
                }
                if phase == RigAssembly.swap {
                    try require((18...180).contains(view.visible.count), "isolated hub displaced or incomplete")
                }
                shapes.insert(view.visible.count)
                for size in sizes {
                    let x = size.width/2
                    let h = (x - 12) / max(1,-bounds.minX,bounds.maxX)
                    let scale = min(h,(size.height-30)/max(1,high-low))*framing
                    let y = (size.height-(high+low)*scale)/2
                    let camera = rig.framing(canvas:size, origin:CGPoint(x:x,y:y), scale:scale, hub:hub, rim:rim)
                    let a = camera.origin.x, b = camera.origin.y, k = camera.scale
                    let gap = min(a + box.minX*k, size.width-a-box.maxX*k,
                                  b + box.minY*k, size.height-b-box.maxY*k)
                    if gap < clearance {
                        worst = "\(home ? "hangar" : "case") \(size.width) at \(phase) facing \(start)"
                        clearance = gap
                    }
                    if phase == RigAssembly.swap {
                        try require(k*hypot(hub.x-rim.x,hub.y-rim.y) > 4, "unreadable turbine")
                        try require(abs(a+hub.x*k-x) < 0.05 && abs(b+hub.y*k-size.height/2) < 0.05, "turbine jump")
                    }
                }
                poses += 1
            }
            try require(shapes.count >= 6, "unmoving showcase")
        }
    }
    try require(clearance > 0, "assembly crop \(entry.portraitKey) \(worst), margin \(clearance)")
    return (poses, clearance)
}

private func checkRackFraming(_ entry: WorkshopShowcase, mesh: Hero.Mesh) throws -> (Int, CGFloat) {
    var bounds = CGRect.null, poses = 0, clearance = CGFloat.infinity
    let startAngles = (0..<8).map { Double($0) * .pi / 4 }
    func pose(_ heading: Double) -> Hero.Pose {
        Hero.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                  stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
    }
    for start in startAngles {
        guard let held = mesh.project(pose(start)).geometryBounds else { throw Failure("empty turntable") }
        bounds = bounds.union(held)
    }
    // Same 8-way fitting bounds, margins and camera travel as WorkshopAssemblyScene.
    let sizes: [CGSize] = [.init(width: 288, height: 210), .init(width: 358, height: 270),
                           .init(width: 398, height: 318), .init(width: 664, height: 390)]
    let low = min(0, bounds.minY), high = max(0, bounds.maxY)
    let rack = entry.blueprint.loadout
    for start in startAngles {
        for step in 0...27 {
            let time = Double(step) / 10
            let sample = WorkshopModuleSample(subject: .reactor, time: time, reduceMotion: false, fullRack: rack)
            var moving = pose(sample.inspectionHeading(from: start))
            moving.isFitting = true
            sample.apply(to: &moving, scale: mesh.scale)
            let frame = mesh.project(moving)
            if step == 0 {
                try require(moving.portMaterials.count == 6 && moving.portMaterials.values.allSatisfy({ $0 < 0.001 }),
                            "an assembled item appeared before casting")
            } else if step == 1 || step == 5 || step == 8 {
                let slots: [MountSlot] = step == 1 ? [.chest, .back] : step == 5 ? [.armL, .armR] : [.shL, .shR]
                for slot in slots {
                    let key = (slot == .armL || slot == .armR ? "tool_" : "slot_") + slot.rawValue
                    try require(moving.portStrokes[key]?.target == .tool(slot) && moving.attachmentOffsets[key] != nil,
                                "no latch motion for " + key)
                }
            } else if step >= 19 {
                try require(moving.portMaterials.isEmpty && moving.portStrokes.isEmpty && moving.attachmentOffsets.isEmpty
                             && sample.rackFraming == 1 && frame.faces.allSatisfy({ !$0.casting }), "unseated payload")
            }
            guard let box = frame.geometryBounds else { throw Failure("vanished frame") }
            for size in sizes {
                let x = size.width / 2
                let h = (x - 12) / max(1, -bounds.minX, bounds.maxX)
                let scale = min(h, (size.height - 30) / max(1, high - low)) * CGFloat(sample.rackFraming)
                let y = (size.height - (high + low) * scale) / 2
                let gap = min(x + box.minX * scale, x - box.maxX * scale,
                              y + box.minY * scale, size.height - y - box.maxY * scale)
                clearance = min(clearance, gap)
                try require(gap >= 0, "gallery crop \(entry.portraitKey) t \(time) angle \(start) margin \(gap)")
            }
            poses += 1
        }
        let quiet = WorkshopModuleSample(subject: .reactor, time: 1.08, reduceMotion: true, fullRack: rack)
        var still = pose(start)
        quiet.apply(to: &still, scale: mesh.scale)
        try require(quiet.inspectionHeading(from: start) == start && quiet.rackFraming == 1 &&
                    still.portMaterials.isEmpty && still.portStrokes.isEmpty && still.attachmentOffsets.isEmpty,
                    "reduced motion started a fitting")
    }
    return (poses, clearance)
}

/// Test the actual extension, not only the presence of the motor name.
/// A reserved contact lives behind each shoulder. Neither one can drag
/// a payload, a socket nor the other shoulder off its axle.
private func checkInduction(cache: inout [String: Asset]) throws {
    var count = 0
    for rank in 0..<ChassisBuild.branchRank {
        var request = Sample(.razryad)
        request.chassis.fit(ChassisModule(part: .core, rank: rank)!)
        request.loadout = RobotLoadout()
        try require(request.loadout.equip(.rail, in: .back, level: 8), "missing rail")
        try require(request.loadout.equip(.rail, in: .shL, level: 8), "missing left rail")
        try require(request.loadout.equip(.missiles, in: .shR, level: 8), "missing rocket saddle")
        let (fit, base, geometry) = try compose(request, cache: &cache)
        guard let shell = geometry.components?["part_core"], let posts = shell.actuators?["reactorPosts"],
              posts.count == 36 else { throw Failure("incomplete pair of retractable contacts") }
        let points = Set(posts.flatMap { geometry.faces[shell.faces[$0]].indices })
        try require(points.count == 48, "electrode topology changed")
        let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
        for h in 0..<8 {
            let angle = Double(h) * .pi / 4
            var moving = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                   stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
            let rest = mesh.project(moving)
            for age in [0.0, 0.38, 0.68, 0.91, 1.99, 2.45] {
                moving.reactor = .demonstration(at: age)
                let pose = mesh.project(moving)
                let delta = points.map { pose.vertices[$0].y - rest.vertices[$0].y }
                let span = delta.max()! - delta.min()!
                try require(span < 0.0001 && points.allSatisfy {
                    abs(pose.vertices[$0].x - rest.vertices[$0].x) < 0.0001
                }, "electrodes do not share one vertical stroke")
                if age == 0.91 { try require(delta[0] > mesh.scale * 1.5, "contacts failed to extend") }
                if age == 0 || age == 2.45 { try require(abs(delta[0]) < 0.001, "contact not seated") }
                for key in ["bearing_shL", "bearing_shR", "socket_back", "socket_shL", "socket_shR"] {
                    try require(pose.sockets[key] != nil && pose.sockets[key] == rest.sockets[key], "moving saddle " + key)
                }
                count += 1
            }
        }
    }
    print("\(count) synchronized contact poses with two rails and a rocket rack")
}

/// A turntable pass with the gallery ignition followed by a moving pose.
/// Use actual practice battles for the auxiliary barrels and stabilizer.
func checkShowcase(cache: inout [String: Asset]) throws {
    func ease(_ x: Double) -> Double {
        let v = min(1, max(0, x))
        return v * v * (3 - 2 * v)
    }
    for h in 0..<8 {
        let start = Double(h) * .pi / 4
        for time in [0.0, 0.94, ReactorMotion.cycle + WorkshopModuleSample.onset] {
            let quiet = WorkshopModuleSample(subject: .reactor, time: time, reduceMotion: true)
            let live = WorkshopModuleSample(subject: .reactor, time: time, reduceMotion: false)
            try require(quiet.inspectionHeading(from: start) == start, "reduced motion changed heading")
            let turned = live.inspectionHeading(from: start)
            if time == 0.94 {
                try require(abs(cos(turned + 1.32) - 1) < 1e-8, "could not face the turbine")
            } else {
                try require(abs(turned - start) < 1e-8, "did not return to selected heading")
            }
        }
    }
    func lamp(at time:Double, quiet:Bool) -> Hero.Pose {
        let demo = WorkshopModuleSample(subject:.reactor, time:time, reduceMotion:quiet, assembling:true)
        var pose = Hero.Pose(torsoHeading:0, legsHeading:0, headHeading:0, stridePhase:0,
                             strideWeight:0, recoil:0, blueprint:true)
        demo.apply(to:&pose, scale:1)
        return pose
    }
    let lit = lamp(at:1.08,quiet:true)
    try require(lit.reactor.output > 0.92 && lit.reactor.wheel == 0 && lit.rig == nil &&
                lit.assemblyStroke == nil, "reduced-motion light switch is dark or moving")
    let handoff = RigAssembly.unveiling
    let final = lamp(at:handoff,quiet:false).reactor
    for tick in [30.0,60.0,120.0] {
        let prior = lamp(at:handoff-1/tick,quiet:false).reactor
        try require(abs(prior.wheel - final.wheel) < 0.01 && abs(prior.open - final.open) < 0.03 &&
                    abs(prior.output - final.output) < 0.04, "blade jump at final seat")
    }
    var unveiling = 0, reserveRig = CGFloat.infinity
    for entry in WorkshopShowcase.frames + WorkshopShowcase.loadedFrames + WorkshopShowcase.kits {
        let request = Sample(entry.portraitKey, entry.blueprint)
        let (fit, base, geometry) = try compose(request, cache: &cache)
        let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
        let (count, gap) = try checkRigFraming(entry, mesh:mesh)
        unveiling += count
        reserveRig = min(reserveRig, gap)
    }
    print("\(unveiling) assembly views in four viewports, minimum edge clearance \(String(format: "%.2f", Double(reserveRig))) pt")
    var rigs = Set<String>(), total = 0, exhaust = 0
    var rackFrames = 0, margin = CGFloat.infinity
    var reserve = Double.infinity
    for entry in WorkshopShowcase.frames + WorkshopShowcase.loadedFrames {
        var request = Sample(entry.portraitKey, entry.blueprint)
        let required = requiredMarkers(request)
        let (fit, base, geometry) = try compose(request, cache: &cache)
        let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
        rigs.insert(fit.renderKey)
        if entry.hasFullRack {
            let (count, gap) = try checkRackFraming(entry, mesh: mesh)
            rackFrames += count
            margin = min(margin, gap)
        }
        let jets = geometry.decals.indices.filter { geometry.decals[$0].role == .turbinePlume }
        if request.chassis.hasBranch(.legs, .e) {
            try require(jets.count == 2, "missing two-stage exhaust \(entry.portraitKey)")
        }
        let practice = Battle(map: entry.map, robot: request.robot, seed: 126,
                              startingLoadout: request.loadout, sandbox: true, startingChassis: request.chassis)
        var initial: CGPoint?, excursion = 0.0
        for frame in 0..<180 {
            let time = Double(frame) / 30
            let age = time - 3
            let turn = sin(.pi * ease(age / 3))
            let pace = ease(age / 0.35) * (1 - ease((age - 2.25) / 0.50))
            let start = -1.08
            let sample = WorkshopModuleSample(subject: .reactor, time: time, reduceMotion: false,
                                               fullRack: entry.hasFullRack ? request.loadout : nil)
            let direction = frame < 90 ? sample.inspectionHeading(from: start) : start - 0.94 * turn
            let walk = max(0, age) * 1.24
            var pose = Hero.Pose(torsoHeading: direction, legsHeading: direction + 0.09 * turn,
                                 headHeading: direction - 0.14 * turn, stridePhase: walk, strideWeight: pace,
                                 recoil: 0, blueprint: true)
            if frame < 90 {
                pose.isFitting = true
                sample.apply(to: &pose, scale: mesh.scale)
            } else {
                for _ in 0..<2 { practice.step(seconds: 1.0 / 60, movement: .init(x: pace, y: 0)) }
                let state = practice.snapshot
                pose.auxiliaryGuns = state.chassisGuns
                pose.reactorBrace = state.chassisBraceProgress
                pose.reactor = .active(time: age, charge: state.hud.overdriveProgress, impact: 0, boost: 0)
                if request.chassis.hasBranch(.legs, .a) { pose.mixedTreadPhase = walk * 2 }
            }
            let view = mesh.project(pose)
            try require(required.isSubset(of: view.sockets.keys) && !view.visible.isEmpty,
                        "lost mount \(entry.portraitKey)/\(frame)")
            try require(view.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "non-finite vertex \(frame)")
            guard let center = view.sockets["reactor"], let shoulder = view.sockets["reactorSlideR"] else {
                throw Failure("unpowered \(entry.portraitKey)")
            }
            let port = CGPoint(x: shoulder.x - center.x, y: shoulder.y - center.y)
            if let initial {
                if frame < 90 { excursion = max(excursion,hypot(initial.x - port.x, initial.y - port.y)) }
            } else { initial = port }
            if let index = jets.first {
                let points = geometry.decals[index].points
                let mouth = view.vertices[points[0]], control = view.vertices[points[1]]
                let end = mouth.y + 0.65 * (control.y - mouth.y)
                // Measure only solid geometry. Free light vertices must not
                // make their own plume look occluded.
                let rim = view.visible.flatMap { geometry.faces[$0].indices }.map { view.vertices[$0].y }.min()!
                reserve = min(reserve, rim - end)
                try require(view.accents[index].alpha > 0 && rim > end + 5,
                            "exhaust hidden by nozzle \(entry.portraitKey)/\(frame) gap \(rim-end)")
                exhaust += 1
            }
            if !exportPath.isEmpty, !entry.hasFullRack || frame < 90 {
                request.name = entry.portraitKey + "-" + String(format: "%03d",frame)
                try exportJSON(request, base: base, fit: fit, geometry: geometry, projected: view)
            }
            total += 1
        }
        try require(excursion > 0.5, "no shoulder travel \(entry.portraitKey)")
    }
    try require(rackFrames == 1344, "incomplete rack study")
    print("\(rackFrames) six-mount poses in four viewports, minimum edge clearance \(String(format: "%.2f", Double(margin))) pt")
    try require(rigs.count == 12 && exhaust == 360, "incomplete frame catalogue")
    print("\(rigs.count) editable frames, \(total) poses with six sockets, \(exhaust) jets with reach ≥ \(String(format: "%.2f",reserve))")
}

/// Render the six actual choices from the hangar, including the empty
/// hands of a random starter. The second half follows a manual turntable.
func checkStarterMotion(cache: inout [String: Asset]) throws {
    var count = 0
    for robot in RobotID.allCases {
        var request = Sample.hangar(robot)
        let (fit, base, geometry) = try compose(request, cache: &cache)
        let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
        let required = requiredMarkers(request)
        var first: [CGPoint]?
        var sides = Set<Int>()
        for frame in 0..<180 {
            let time = Double(frame) / 30
            let demo = WorkshopModuleSample(subject: .reactor, time: time, reduceMotion: false)
            let t = min(1.0, max(0.0, (time - 2.45) / 3.42))
            let turn = 2 * Double.pi * (t - sin(2 * Double.pi * t) / (2 * Double.pi))
            let angle = demo.inspectionHeading(from: -.pi / 4) + turn
            var pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                 stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
            pose.isFitting = true
            demo.apply(to: &pose, scale: mesh.scale)
            let model = mesh.project(pose)
            guard let box = model.geometryBounds else { throw Failure("empty starter \(robot)") }
            try require(box.width > 18 && box.height > 18 && required.isSubset(of: model.sockets.keys),
                        "missing starter geometry \(robot) at frame \(frame)")
            try require(model.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "invalid starter point")
            if frame == 0 { first = model.vertices }
            if frame == 179, let first {
                let drift = zip(first, model.vertices).map { hypot($1.x - $0.x, $1.y - $0.y) }.max() ?? 1
                try require(drift < 0.001, "turntable did not settle \(robot)")
            }
            sides.insert(Int((turn * 4 / .pi).rounded()) % 8)
            if !exportPath.isEmpty {
                request.name = "starter-" + robot.rawValue + "-" + String(format: "%03d", frame)
                try exportJSON(request, base: base, fit: fit, geometry: geometry, projected: model)
            }
            count += 1
        }
        try require(sides.count == 8, "missing sides \(robot)")
    }
    print("\(count) starter poses over \(RobotID.allCases.count) complete turns with the correct starting equipment")
}

// No UIKit dependency. Exercise the game depth pass on the same buffers as
// the mutable texture callback, including partially occluded drive housings.
private func checkIntersectingPlates() throws {
    typealias Canvas = LiveDepthCanvas
    typealias Point = Canvas.Point
    let points:[Point] = [Point(1,1,1),Point(11,1,1),Point(11,8,1),Point(1,8,1),
                          Point(1,1,3),Point(11,1,-1),Point(11,8,-1),Point(1,8,3)]
    try withUnsafeTemporaryAllocation(of:Canvas.Sample.self,capacity:120) { scratch in
        try withUnsafeTemporaryAllocation(of:Canvas.Pixel.self,capacity:120) { pixels in
            let sorted = Canvas(pixels:pixels,plane:.init(start:nil,count:0),width:12,height:10,
                                density:1,points:points,sortedOnly:true)
            pixels.initialize(repeating:.zero)
            sorted.fill([0,1,2,3],face:0,ink:Canvas.RGBA(20,40,60,1),opacity:1)
            sorted.fill([4,5,6,7],face:1,ink:Canvas.RGBA(0,200,30,1),opacity:0.5,overlay:true)
            try require(pixels[38] == Canvas.Pixel(10,120,45,255),"inlay differs on the compact path")
            sorted.line(Point(1,3,0),Point(11,3,0),face:1,ink:Canvas.RGBA(255,235,0,1),diameter:2,opacity:1,add:true)
            sorted.glow(Point(2,3,0),x:Point(3,0,0),y:Point(0,3,0),face:1,ink:Canvas.RGBA(255,255,255,1),
                        opacity:1,kind:.bulb,clip:false)
            try require(pixels[38] == Canvas.Pixel(repeating:255),"bloom failed to saturate cleanly")
            for reverse in [true,false] {
                scratch.initialize(repeating:.init())
                pixels.initialize(repeating:.zero)
                let c = Canvas(pixels:pixels,plane:scratch,width:12,height:10,density:1,points:points,sortedOnly:false)
                for side in reverse ? [0,1] : [1,0] {
                    let color = side == 0 ? Canvas.RGBA(255,0,0,1):Canvas.RGBA(0,0,255,1)
                    c.fill(Array((side*4)..<(side*4+4)),face:side,ink:color,opacity:1)
                }
                try require(pixels[38] == Canvas.Pixel(0,0,255,255) && pixels[45] == Canvas.Pixel(255,0,0,255),
                            "depth-order regression at crossing")
                c.line(Point(-1000,3,-5),Point(1000,3,-5),face:2,ink:Canvas.RGBA(255,255,255,1),
                       diameter:2.1,opacity:1)
                try require(pixels[38].y==0 && pixels[45].y==0,"rear seam crossed front plate")
                c.glow(Point(2,3,-5),x:Point(3,0,0),y:Point(0,3,0),face:2,ink:Canvas.RGBA(255,255,255,1),
                       opacity:1,kind:.bulb,clip:true)
                try require(pixels[38].y==0,"occluded light visible through front plate")
            }
        }
    }
}

private func checkPixelOutput(_ frame: Hero.ProjectedFrame, label: String) throws {
    let n=80
    let rect = frame.geometryBounds ?? frame.mesh.bounds
    var buffer=Data(count:n*n*4)
    let inked = buffer.withUnsafeMutableBytes { (bytes:UnsafeMutableRawBufferPointer) -> Bool in
        guard let address=bytes.baseAddress,
              frame.paintFacets(address,width:n,height:n,bounds:rect) else { return false }
        let count = bytes.bindMemory(to:SIMD4<UInt8>.self).reduce(0) { partial, pixel in
            partial + (pixel.w > 127 ? 1:0)
        }
        return count>12 && count<n*n
    }
    try require(inked,"no usable facet texture for \(label)")
}


/// Exercise the real segmented mesh, not a nominal weapon size. A six-port
/// heavy frame can be much wider than its counterpart in the empty hangar.
func checkInstallation(cache: inout [String: Asset]) throws {
    let slim = Sample(.iskra)
    let rigs = [slim] + sixPortStudies()
    var total = 0
    var samples = 0
    var worst: (ratio: Double, label: String) = (0, "")
    var outside = 0
    var unpainted = 0
    for i in rigs.indices {
        for weapon in WeaponID.allCases {
            for slot in MountSlot.allCases where weapon.canMount(in: slot) {
                var stages = (i == 0 ? [1, 4, 7, 8, 11] : [7]).map { ($0, EvolutionID?.none) }
                stages += weapon.evolutions.map { (Armory.campaignLevelLimit, Optional($0)) }
                for (level, evolution) in stages {
                    var requested = rigs[i]
                    if requested.loadout[slot] != nil { _ = requested.loadout.remove(at: slot) }
                    let prior = requested.loadout
                    guard let gear = EquippedWeapon(weapon:weapon, slot:slot, level:level, evolution:evolution),
                          let applied = RobotLoadout(weapons: prior.weapons + [gear]),
                          let stage = WeaponFitting(before: prior, after: applied, weapon: weapon,
                                                    slot: slot, quiet: false) else { continue }
                    requested.loadout = applied
                    requested.isolate = slot
                    let (fit, base, geometry) = try compose(requested, cache: &cache)
                    let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
                    let scale = ChassisGait.modelScale(robot:requested.robot, formScale:requested.chassis.form.scale)
                    let name = "\(requested.name)/\(weapon.rawValue)-\(slot.rawValue)-\(evolution?.rawValue ?? String(level))"
                    total += 1
                    for fraction in [0.35, 0.41, 0.465, 0.56, 0.64, 0.71, 0.84] {
                        var phase = stage
                        phase.advance(seconds: phase.duration * fraction, cinematic: true)
                        let angle = phase.heading(from: -1.67)
                        var pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                             stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
                        HeroAttachmentMotion.install(phase, on: &pose, scale: scale,
                                                     heavyArms: requested.chassis.hasBranch(.arms,.a))
                        let frame = mesh.project(pose)
                        if fraction >= 0.64 {
                            let key = slot.rawValue
                            var ports = BattleArmoryPresentation.requiredLiveSockets(for:applied)
                            switch weapon {
                            case .missiles:
                                let n = evolution == .skyguard ? 2 : [1,2,2,3][gear.stage-1]
                                for tube in 0..<n {
                                    ports.insert(key+"Cup"+String(tube))
                                    ports.insert(key+"Nose"+String(tube))
                                }
                            case .saw: ports.insert(key+"SawEdge")
                            case .flamer where evolution == nil && level >= 8: ports.insert(key+"Rear")
                            default: break
                            }
                            for port in ports {
                                guard let v = frame.sockets[port],v.x.isFinite,v.y.isFinite else {
                                    throw Failure("missing ignition port \(port) for \(name)")
                                }
                            }
                        }
                        guard let bounds = frame.geometryBounds else { throw Failure("empty assembly for \(name)") }
                        let margin = ceil(pose.attachmentMargin / 4) * 4
                        let canvas = mesh.canvas(for: nil).insetBy(dx: -margin, dy: -margin)
                        if !canvas.contains(bounds) {
                            if unpainted < 3 { print("clipped surface \(name) at \(fraction)") }
                            unpainted += 1
                        }
                        let focusX = scale * phase.lateralFocus
                        let x = max(bounds.maxX-focusX, focusX-bounds.minX)
                        let yBase: Double = switch slot {
                        case .shL, .shR: 35
                        case .back: 33
                        default: 28
                        }
                        let focusY = yBase * requested.robot.prototype.buildScale * requested.chassis.form.scale * phase.focus
                        let y = max(bounds.maxY-focusY, focusY-bounds.minY)
                        var ratio = 0.0
                        for (width, height) in [(400.0, 407.0), (400.0, 574.0), (809.0, 392.0)] {
                            let zoom = HeroAttachmentMotion.installationZoom(phase, chassis:requested.chassis,
                                                   scale:scale, width:width, height:height)
                            ratio = max(ratio, x * zoom * 2 / width, y * zoom * 2 / height)
                        }
                        if ratio > worst.ratio { worst = (ratio,"\(name) at \(fraction)") }
                        if ratio > 0.975 {
                            if outside < 12 { print("insufficient margin \(name) at \(fraction), occupancy \(ratio)") }
                            outside += 1
                        }
                        samples += 1
                    }
                }
            }
        }
    }
    print("\(total) installations, \(samples) poses, widest \(worst.label) \(worst.ratio), \(outside) cropped, \(unpainted) canvas")
    try require(total > 100 && outside == 0 && unpainted == 0, "installation outside frame")
}

/// Inspect the pose that reaches the depth buffer, including the drive
/// donor, wrist casings and fingers. Use the actual projection inverse,
/// without granting a pass to an occluded hand.
private func checkTrackGuard(cache: inout [String:Asset]) throws {
    let families = ChassisPart.arms.chassisDefinition.branches
        .filter { $0.id.current(for: .arms) == $0.id }.map { Optional($0.id) }
    var checks = 0, tightest = Double.infinity, tightAt = ""
    for family in [nil] + families {
        for rank in (family == nil ? 0...2 : 3...5) {
            var sample = Sample(.goliath)
            sample.name = "treads/" + (family?.rawValue ?? "base") + String(rank)
            sample.chassis.fit(ChassisModule(part:.legs, rank:5, branch:.a)!)
            sample.chassis.fit(ChassisModule(part:.arms, rank:rank, branch:family)!)
            sample.loadout = RobotLoadout()
            let (_, base, geometry) = try compose(sample, cache:&cache)
            let mesh = try renderMesh(geometry, base:base, label:sample.name)
            guard let parts = geometry.components, let drive = parts["part_legs"]?.vertices,
                  let left = parts["slot_armL"]?.vertices, let right = parts["slot_armR"]?.vertices,
                  geometry.idle.sockets["trackL"] != nil, !left.isEmpty, !right.isEmpty, !drive.isEmpty
            else { throw Failure("incomplete track guard study \(sample.name)") }
            if family == nil && rank == 0 {
                let strips = geometry.decals.filter { $0.role == .trackSeam }
                try require(strips.count >= 28,"missing track seam coverage")
                func band(_ t:Double) -> [CGPoint] {
                    var p = Hero.Pose(torsoHeading: -1.02, legsHeading: -1.02, headHeading: -1.02,
                                      stridePhase:0,strideWeight:1,recoil:0,blueprint:true)
                    p.mixedTreadPhase=t
                    let projection = mesh.project(p)
                    return strips.flatMap { $0.points.map { projection.vertices[$0] } }
                }
                let reverse = band(-0.25), forward = band(0.75), contact = band(0.25)
                for k in reverse.indices {
                    let p = reverse[k], q = forward[k]
                    try require(p.x.isFinite && p.y.isFinite && hypot(p.x-q.x,p.y-q.y)<0.0001,
                                "tread wrap at sample \(k)")
                }
                let travelled = forward.indices.filter {
                    let p = forward[$0], q = contact[$0]
                    return hypot(p.x-q.x,p.y-q.y)>0.1
                }
                try require(travelled.count >= 18,"tread frozen in travel")
                print("\(strips.count) tread decals, \(travelled.count) moving corners, reverse and forward match")
            }
            for n in 0...12 {
                let pose = Hero.Pose(torsoHeading: -.pi/2, legsHeading: -.pi/2, headHeading: -.pi/2,
                                     stridePhase: Double(n)/12, strideWeight:n == 12 ? 0:1, recoil:0, blueprint:true)
                let frame = mesh.project(pose)
                guard let depth = frame.depths else { throw Failure("no depth") }
                func z(_ i:Int) -> Double {
                    (Double(frame.vertices[i].y)*mesh.screenCosine + depth[i]*mesh.screenSine)/mesh.scale
                }
                let roof = drive.map(z).max()!
                for side in [left,right] {
                    let gap = side.map(z).min()! - roof
                    if gap < tightest { tightest = gap; tightAt = sample.name + " " + String(n) }
                    checks += 1
                }
            }
        }
    }
    try require(tightest > 0.18, "track/arm clearance \(tightest) at \(tightAt)")
    print("\(checks) unarmed track poses, clearance \(tightest) at \(tightAt)")
}

/// Every recovered drive is a native extension of the current links. Check
/// its face adjacency, lock and seals without trusting the menu-camera angle.
private func checkRetrofits(cache: inout [String:Asset]) throws {
    let study = WorkshopShowcase.frames + WorkshopShowcase.loadedFrames + WorkshopShowcase.kits
    var samples = 0, poses = 0
    for preset in study {
        var variant = Sample(preset.id.key,preset.blueprint)
        var keys = Set<String>()
        for choice in 0..<6 {
            switch choice {
            case 0:variant.chassis.hammerDrive = .legs
            case 1:variant.chassis.hammerDrive = .arms
            case 2:variant.chassis.snakeDrive = .back
            case 3:variant.chassis.snakeDrive = .legs
            case 4:variant.chassis.spiderDrive = .back
            default:variant.chassis.spiderDrive = .legs
            }
            let (fit, base, rig) = try compose(variant,cache:&cache)
            let label = "drive \(choice) on " + variant.name
            try require(!fit.isStock && keys.insert(fit.renderKey).inserted, "stale key for " + label)
            let mesh = try renderMesh(rig,base:base,label:label)
            guard let sleeves = rig.sleeves, sleeves.count >= 3 else { throw Failure("drive was not built on " + label) }
            let marker = choice == 0 || choice == 3 || choice == 5 ? "hipDrive":"armDrive"
            let required = requiredMarkers(variant).union([marker])
            try checkGeometry(rig,sample:variant,required:required)
            let ids = sleeves.flatMap { $0.faces }
            try require(Set(ids).count == ids.count, "shared plates on " + label)
            for i in ids {
                let edges = rig.faces[i].edges
                for j in stride(from:0,to:edges.count,by:3) {
                    let neighbor = edges[j+2]
                    let other = rig.faces[neighbor].edges
                    let matches = stride(from:0,to:other.count,by:3).contains { n in
                        other[n] == edges[j+1] && other[n+1] == edges[j] && other[n+2] == i
                    }
                    try require(matches, "open bevel on " + label)
                }
            }
            let seal = rig.decals.suffix(2)
            try require(seal.allSatisfy { $0.role == .shellLight && ids.contains($0.face) }, "lost illumination on " + label)
            var seen = false
            for heading in 0..<8 {
                let a = Double(heading) * .pi / 4
                var pose = Hero.Pose(torsoHeading:a,legsHeading:a+0.8,headHeading:a-0.4,
                                     stridePhase:0.18,strideWeight:1,recoil:0)
                pose.sleeveLock=0
                let before = mesh.project(pose)
                try require(ids.allSatisfy { !before.faces[$0].visible }, "plates before arrival on " + label)
                pose.sleeveLock=0.51
                let seating = mesh.project(pose)
                try require(ids.contains { seating.faces[$0].opacity < 0.1 } &&
                            ids.contains { seating.faces[$0].opacity > 0.92 }, "single step on " + label)
                pose.sleeveLock=1
                pose.sleeveLoad=0.88
                pose.sleeveSweep = choice == 3 ? 0.49 : 0
                let final = mesh.project(pose)
                try require(final.sockets[marker] != nil && final.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }
                            && ids.allSatisfy { final.faces[$0].opacity == 1 }, "failed lock on " + label)
                seen = seen || ids.contains { final.faces[$0].visible }
                poses += 3
            }
            try require(seen,"no visible side for "+label)
            samples += 1
        }
    }
    print("Boss drives: \(samples) fittings and \(poses) staged views, sealed plates and lock points")
}

/// A shoulder load can hand the rear boom to the opposite rail. Verify
/// the actual paired castings, including a rank-zero pack baked into the
/// base frame. Rotating a cooler must never swivel the gun or its cradle.
private func checkServiceRails(cache:inout [String:Asset]) throws {
    var count = 0, turns = 0
    var failures = [String]()
    for robot in RobotID.allCases {
        for rank in 0...2 {
            for mode in 0..<6 {
                var sample = Sample(robot)
                sample.chassis.fit(ChassisModule(part:.back,rank:rank)!)
                sample.loadout = RobotLoadout()
                if mode != 0 {
                    try require(sample.loadout.equip(.missiles,in:.shR,level:7), "right saddle")
                }
                if mode > 1 {
                    let gun:WeaponID = mode == 2 ? .mines : mode == 3 ? .nanites : .rail
                    try require(sample.loadout.equip(gun,in:.back,level:7),"rear payload")
                }
                if mode == 5 {
                    try require(sample.loadout.equip(.missiles,in:.shL,level:7), "left saddle")
                }
                let (fit, base, shape) = try compose(sample,cache:&cache)
                let label = "\(robot) MK-\(rank) rig \(mode)"
                let s = shape.idle.sockets
                guard let rail = s["packSocket"]?.first, let gun = s["socket_back"]?.first else {
                    throw Failure("missing service rail on "+label)
                }
                if abs(rail)<1 || rail*gun>0.0001 {
                    failures.append("\(label) [\(rail) / \(gun)]")
                }
                count += 1
                guard (robot == .iskra || robot == .goliath), rank>0 else { continue }
                guard let pack = shape.components?["part_back"], let motors = pack.actuators,
                      let rotor = motors["packWheel"], let cell = motors["packCap"],
                      !rotor.isEmpty, !cell.isEmpty else { throw Failure("no cooling rotor on "+label) }
                let layers = motors.values.flatMap { $0 }
                try require(layers.count == pack.faces.count && Set(layers).count == layers.count, "shared rotor faces on "+label)
                try require((motors["packCellL"] != nil) == (rank == 2)
                            && (motors["packCellR"] != nil) == (rank == 2), "wrong capacitors on "+label)
                let mesh = try renderMesh(shape,base:base,label:fit.renderKey)
                for h in 0..<8 {
                    let angle=Double(h) * .pi / 4
                    var pose=Hero.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                       stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
                    let before=mesh.project(pose)
                    pose.reactor.wheel += 1.4
                    let after=mesh.project(pose)
                    for key in ["packSocket","socket_back","back","coolerPivot","coolerAxis","part_back"] {
                        guard let a=before.sockets[key], let b=after.sockets[key] else { throw Failure("no "+key+" on "+label) }
                        try require(hypot(a.x-b.x,a.y-b.y)<0.0001,"rotor moved "+key+" on "+label)
                    }
                    guard let a=before.sockets["coolerTip"], let b=after.sockets["coolerTip"] else {
                        throw Failure("no blade on "+label)
                    }
                    try require(hypot(a.x-b.x,a.y-b.y)>0.1,"stationary rear fan on "+label)
                    pose.assemblyStroke = .showcase(1)
                    let shut = mesh.project(pose)
                    try require(shut.vertices == after.vertices && shut.sockets == after.sockets,
                                "closed cooler failed to return on "+label)
                    pose.assemblyStroke=AssemblyStroke(target:.module(.back),phase:0.51,swap:0.5,lock:0.84)
                    pose.attachmentOffsets=["part_back":SIMD3(-2,3,7),"slot_back":SIMD3(-2,3,7)]
                    pose.attachmentRotations=["part_back":SIMD4(0,0,1,0.28),"slot_back":SIMD4(0,0,1,0.28)]
                    let open=mesh.project(pose)
                    try require(open.sockets["coolerPivot"] != before.sockets["coolerPivot"]
                                && open.sockets["socket_back"] == before.sockets["socket_back"],
                                "rear gun travelled with rotor on "+label)
                    turns += 1
                }
            }
        }
    }
    try require(failures.isEmpty, "rear saddle and pack on one side in \(failures.count)/\(count) builds: \(failures.prefix(3))")
    print("Service rails: \(count) mounted pairs, \(turns) independent fan and shutter poses")
}
