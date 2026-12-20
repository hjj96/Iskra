// Check the pens actually used by the game. Enemy frames have no depth
// mask and still need a thinner interior line. Do not turn on the hero's
// expensive plate occlusion for each member of the horde.
func checkVisualStyle(cache: inout [String: Asset]) throws {
    let actors: [Hero.AssetFamily] = [.enemy, .hammer, .serpent, .warden, .dockkeeper, .hive, .sluice, .reaper]
    let folders = try FileManager.default.contentsOfDirectory(atPath: catalogURL.path).sorted()
    var actorCount = 0, poseCount = 0, robotCount = 0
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
            actorCount += 1
            for h in 0..<8 {
                let angle = Double(h) * .pi / 4
                let pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                     stridePhase: 0.23, strideWeight: 1, recoil: 0, blueprint: false)
                let frame = mesh.project(pose)
                try require(frame.depths == nil && !frame.visible.isEmpty, "invalid field frame \(key)")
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
                try require(view.accents[index].alpha > 0 && rim > end + 1,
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
