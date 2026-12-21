// Synthesize encoding only for the data used in a static review. Keep the
// renderer's decoder and all of its value types unchanged.
extension Hero.Group: Encodable {}
extension Geometry.Face: Encodable {}
extension Geometry.Frame: Encodable {}
extension Geometry.Decal: Encodable {}
extension Geometry.Decal.Kind: Encodable {}
extension Geometry.Decal.Role: Encodable {}

private struct Snapshot: Encodable {
    let pitch: Double
    let light: [Double]
    let projectionCenter: Double?
    let canvas: [Double]?
    let lift: Double
    let model: Model
    let projected: Projection

    struct Model: Encodable {
        let scale: Double
        let materials: [[String]]
        let faces: [Geometry.Face]
        let decals: [Geometry.Decal]
        let idle: Geometry.Frame
    }

    struct Projection: Encodable {
        let vertices: [CGPoint]
        let visible: [Int]
        let holes: [Int: [[CGPoint]]]
        let fills: [String]
        let accents: [String]
        let edgeAlpha: [Double]
        let tint: [[String]]
        let before, after: [Int]
        let ink: [[CGFloat]]
        let contact: [Double]
        let opacity: [Double]
        let trails: [[Double]]
        let beat: String?
        let strokes: [[Int]]
        let shade: [Int]
        let sockets: [String: CGPoint]
        let alpha: [CGFloat]
        let radius: [CGFloat]
    }
}

func exportJSON(_ sample: Sample, base: Asset, fit: LiveMixedHeroFit, geometry: Geometry,
                projected frame: Hero.ProjectedFrame, shot: AssemblySequence.Sample? = nil) throws {
    let model = Snapshot.Model(scale: geometry.scale, materials: geometry.materials,
                               faces: geometry.faces, decals: geometry.decals, idle: geometry.idle)
    let mask = frame.occlusion()
    // Export the effective paint. Source materials predate the use of
    // the common graphite palette on the live hero.
    let fills = zip(frame.mesh.faces, frame.faces).map { frame.mesh.materials[$0.material][$1.shade].css }
    let strokes: [[Int]] = geometry.faces.enumerated().map { id, source in
        let face = frame.faces[id]
        guard face.visible else { return [] }
        if frame.mesh.faces[id].edges.isEmpty {
            return source.indices.enumerated().flatMap { j, x in [x, source.indices[(j+1) % source.indices.count], 1] }
        }
        var result = [Int]()
        for edge in frame.mesh.faces[id].edges {
            if edge.fixedFold {
                result += [edge.start,edge.end,0]
            } else if edge.neighbor < 0 || !frame.faces[edge.neighbor].visible {
                result += [edge.start,edge.end,1]
            } else if !edge.contourOnly {
                let other = frame.faces[edge.neighbor]
                guard face.depth > other.depth || face.depth == other.depth && id >= edge.neighbor else { continue }
                let n = face.normal, p = other.normal
                guard let depths = frame.depths else {
                    if n.x*p.x + n.y*p.y + n.z*p.z <= 0.58 { result += [edge.start, edge.end, 0] }
                    continue
                }
                let a = frame.vertices[edge.start], b = frame.vertices[edge.end]
                let dx = Double(a.x-b.x), dy = Double(a.y-b.y), dz = depths[edge.start]-depths[edge.end]
                if Hero.ProjectedFrame.drawsCrease(lengthSquared: dx*dx+dy*dy+dz*dz,
                                              cosine: n.x*p.x+n.y*p.y+n.z*p.z, helmet: source.group == .head) {
                    result += [edge.start,edge.end,0]
                }
            }
        }
        return result
    }
    let view = Snapshot.Projection(vertices: frame.vertices, visible: frame.visible.filter { !mask.hidden.contains($0) },
                                   holes: mask.holes, fills: fills, accents: frame.mesh.decals.map { $0.color.css },
                                   edgeAlpha: frame.faces.map(\.edgeAlpha),
                                   tint: frame.mesh.faces.map { [$0.contour.css, $0.crease.css] },
                                   before: frame.mesh.floorDecals + frame.automaticUnder,
                                   after: frame.automaticOver + frame.mesh.foregroundDecals,
                                   ink: frame.faces.indices.map { index in
                                       let pen = frame.lineStyle(at:index)
                                       return [pen.outer,pen.crease,pen.opacity,pen.creaseOpacity]
                                   },
                                   contact: frame.faces.map(\.contact), opacity: frame.faces.map(\.opacity),
                                   trails: shot.map { sample in
                                       HeroAttachmentMotion.emissions(sample, sockets: frame.sockets, scale: geometry.scale)
                                         .map { [Double($0.start.x),Double($0.start.y),Double($0.end.x),Double($0.end.y),$0.strength] }
                                   } ?? [],
                                   beat: shot.map { String(describing:$0.beat) },
                                   strokes: strokes, shade: frame.faces.map(\.shade),
                                   sockets: frame.sockets, alpha: frame.accents.map(\.alpha), radius: frame.accents.map(\.radius))
    let snapshot = Snapshot(pitch: base.pitch, light: base.light, projectionCenter: base.projectionCenter,
                            canvas: base.canvas, lift: fit.restLift, model: model, projected: view)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let output = URL(fileURLWithPath: exportPath).appendingPathComponent(sample.name + ".json")
    try encoder.encode(snapshot).write(to: output, options: .atomic)
}

// One legal progression. A second belt gun seats on the free wrist,
// then the two real branches produce a turbine and a carousel volley.
func checkFilm(cache: inout [String: Asset]) throws {
    typealias Frame = BuildShowcaseHistory.Frame
    var shell = ChassisBuild()
    var tools = RobotLoadout()
    func record(_ elapsed: Double) -> Frame {
        let start = Battle(robot: .iskra, seed: 21, configuration: .init(evolutionRules: true),
                           startingLoadout: tools, startingChassis: shell).snapshot
        return Frame(robot: .iskra, chassis: start.chassis!, loadout: tools, elapsed: elapsed)
    }
    try require(tools.equip(.beltgun,in:.armR,level:5), "missing initial barrel")
    let start = record(0)
    try require(tools.equip(.beltgun,in:.armL,level:4), "missing mirrored barrel")
    let paired = record(41)
    shell.fit(ChassisModule(part:.legs,rank:3,branch:.e)!)
    shell.fit(ChassisModule(part:.arms,rank:2)!)
    let middle = record(91)
    shell.fit(ChassisModule(part:.arms,rank:3,branch:.c)!)
    let complete = record(132)
    try require(complete.chassis.evolutionMove == .carousel, "early family did not activate")
    try require(tools.equip(.missiles,in:.shL,level:5) && tools.equip(.missiles,in:.shR,level:5), "missing racks")
    let end = record(207)
    guard let film = AssemblySequence([start,paired,middle,complete,end]) else { throw Failure("empty timeline") }
    try require(film.cuts.map(\.target) == [.tool(.armL),.form], "wrong cut order")
    var current: Frame?
    var prepared: (LiveMixedHeroFit, Asset, Geometry, Hero.Mesh)?
    var signatures = Set<Int>(), pulses = 0, shots = 0
    var requested = Sample(.iskra)
    for i in 0..<AssemblySequence.frameCount {
        let sample = film.sample(index:i)
        requested.chassis = sample.model.chassis
        requested.loadout = sample.model.loadout
        requested.name = String(format: "movie-%03d",i)
        if current != sample.model {
            let (fit, base, geometry) = try compose(requested,cache:&cache)
            prepared = (fit,base,geometry,try renderMesh(geometry,base:base,label:fit.renderKey))
            current = sample.model
        }
        let (fit,base,geometry,mesh) = prepared!
        let pose = HeroAttachmentMotion.movie(sample,scale:mesh.scale)
        let frame = mesh.project(pose)
        let points = frame.vertices
        try require(!frame.visible.isEmpty && points.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "lost frame \(i)")
        try require(requiredMarkers(requested).isSubset(of: frame.sockets.keys), "missing film muzzle \(i)")
        if let stage = sample.installation, stage.progress >= 0.40, stage.progress < 0.62,
           let gun = frame.sockets["armL"], let core = frame.sockets["core"] {
            try require(gun.x > core.x + CGFloat(mesh.scale * 10), "left barrel obscures the reactor at frame \(i)")
        }
        if frame.faces.contains(where: { $0.contact > 0.1 }) { pulses += 1 }
        if !HeroAttachmentMotion.emissions(sample,sockets:frame.sockets,scale:mesh.scale).isEmpty { shots += 1 }
        signatures.insert(Int(points.reduce(0.0) { $0 + Double($1.x) * 2.8 + Double($1.y) } * 100))
        if !exportPath.isEmpty {
            try exportJSON(requested,base:base,fit:fit,geometry:geometry,projected:frame,shot:sample)
        }
    }
    try require(pulses >= 5 && shots >= 25 && signatures.count >= 155, "static footage \(pulses)/\(shots)/\(signatures.count)")
    print("216 projected views, \(signatures.count) unique, \(pulses) with edge pulses, \(shots) with firing")
}

/// Validate the same mechanical stroke and move together, with the six
/// mounting seats, the turntable headings and both sides of the lock.
func checkCollection(cache: inout [String: Asset]) throws {
    var count = 0
    var keys = Set<String>()
    for entry in EvolutionEntry.allCases {
        var request = Sample("recipe-" + entry.id, entry.trial)
        let (fit, base, geometry) = try compose(request, cache: &cache)
        let mesh = try renderMesh(geometry, base: base, label: fit.renderKey)
        let required = requiredMarkers(request)
        keys.insert(fit.renderKey)
        var changed = Set<Int>()
        for h in 0..<8 {
            let angle = Double(h) * .pi / 4
            var settled: [CGPoint]?
            for frame in 0...24 {
                let t = Double(frame) / 24
                var pose = Hero.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                     stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
                pose.isFitting = true
                if let move = request.chassis.evolutionMove {
                    let sample = EvolutionPose.preview(move, phase: t, origin: .zero, heading: angle, scale: mesh.scale)
                    HeroAttachmentMotion.demonstrate(sample, on: &pose)
                }
                if frame > 0 && frame < 13 {
                    pose.assemblyStroke = .showcase(0.74 + t * 0.52)
                }
                try require(mesh.supports(required, pose: pose), "missing seat \(entry.id) \(h)/\(frame)")
                let view = mesh.project(pose)
                try require(!view.visible.isEmpty && required.isSubset(of: view.sockets.keys) &&
                            view.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "lost rig \(entry.id) \(frame)")
                if frame == 0 { settled = view.vertices }
                if frame == 24 { try require(settled == view.vertices, "unseated \(entry.id) after move") }
                if !exportPath.isEmpty, h != 7, (frame == 0 || frame == 14), entry == .serpent || entry == .lancet {
                    request.name = "angle-\(entry.id)-\(h)-\(frame)"
                    try exportJSON(request, base: base, fit: fit, geometry: geometry, projected: view)
                }
                if h == 7 {
                    changed.insert(Int(view.vertices.reduce(0.0) { $0 + Double($1.x) * 2.8 + Double($1.y) } * 100))
                    if !exportPath.isEmpty && [0, 7, 14].contains(frame) {
                        request.name = "recipe-\(entry.id)-\(frame)"
                        try exportJSON(request, base: base, fit: fit, geometry: geometry, projected: view)
                    }
                }
                count += 1
            }
        }
        if !entry.secret { try require(changed.count > 4, "static recipe \(entry.id)") }
    }
    try require(keys.count == EvolutionEntry.allCases.count, "two trials have identical fitted rigs")
    print("ok \(keys.count) unique collection rigs, \(count) mechanical frames, six sockets and final seating")
}

/// Every object here is fitted through the same module catalogue as a run.
/// The card and the eight views share a camera and fixed world scale.
func checkSilhouettes(cache: inout [String:Asset]) throws {
    var rigs = RobotID.allCases.map { Sample($0) }
    for branch in ChassisPart.head.chassisDefinition.branches where branch.id == branch.id.current(for: .head) {
        for rank in [3,5] {
            var head = Sample(.iskra)
            head.chassis.fit(ChassisModule(part:.head, rank:rank, branch:branch.id)!)
            head.name = "helmet-\(branch.id.rawValue)-\(rank)"
            rigs.append(head)
        }
    }
    for rank in 3...5 {
        var rig = Sample("fan-\(rank)",EvolutionEntry.carousel.trial)
        rig.chassis.fit(ChassisModule(part:.arms, rank:rank, branch:.c)!)
        rigs.append(rig)
    }
    for stage in ["carpet","stack","single"] {
        var rig = Sample("fan-rack-" + stage, EvolutionEntry.carousel.trial)
        rig.chassis.fit(ChassisModule(part:.arms, rank:5, branch:.c)!)
        for slot in [MountSlot.shL,.shR] where stage != "single" || slot == .shL {
            let item = EquippedWeapon(weapon:.missiles,slot:slot,level:Armory.campaignLevelLimit,
                                      evolution:.carpet,variant:"second")!
            if stage == "stack" { rig.loadout.equip(.cannon,in:slot,level:7) }
            else { rig.loadout = RobotLoadout(weapons:rig.loadout.weapons + [item])! }
        }
        rigs.append(rig)
    }
    for (i,pair) in (Armory.workshopPreviewLevels.prefix(3).map { ($0,EvolutionID?.none) } +
                     WeaponID.saw.evolutions.map { (Armory.campaignLevelLimit, Optional($0)) }).enumerated() {
        var disk = Sample(.iskra)
        disk.name = "blade-\(i+1)"
        let tools = try [MountSlot.armL,.armR].map { mount -> EquippedWeapon in
            guard let item = EquippedWeapon(weapon:.saw, slot:mount, level:pair.0,evolution:pair.1) else {
                throw Failure("invalid saw \(i)")
            }
            return item
        }
        disk.loadout = RobotLoadout(weapons:tools)!
        rigs.append(disk)
    }
    var views = 0
    for var rig in rigs {
        let (fit, base, geometry) = try compose(rig,cache:&cache)
        let mesh = try renderMesh(geometry,base:base,label:fit.renderKey)
        let key = rig.name
        let must = requiredMarkers(rig)
        for h in 0..<8 {
            let angle = Double(h) * .pi / 4
            var pose = Hero.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                 stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
            pose.isFitting = true
            let view = mesh.project(pose)
            try require(!view.visible.isEmpty && must.isSubset(of:view.sockets.keys) &&
                        view.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "lost \(key) at \(h)")
            if h == 6, key.hasPrefix("fan-rack-") {
                for (id,side) in [(0,"R"),(1,"L")] {
                    let isLoaded = rig.loadout[side == "L" ? .shL : .shR] != nil
                    let hand = "auxWrist" + String(id)
                    guard let fitted = view.sockets[hand], let rest = geometry.idle.sockets[hand] else {
                        throw Failure("rack lost hand \(hand)")
                    }
                    let travel = abs(fitted.x) / mesh.scale - abs(rest[0])
                    if !isLoaded { try require(abs(travel)<0.008,"empty shoulder changed \(hand)") }
                    // The entire monofan chassis floats above its export datum.
                    // Measure vertical rail travel in the chassis frame so neither
                    // lift nor recoil can disguise a clip through the launcher.
                    guard let waist = view.sockets["waist"], let datum = geometry.idle.sockets["waist"] else {
                        throw Failure("rack lost waist \(key)")
                    }
                    let local = (fitted.y - waist.y) / mesh.scale
                    let rise = (local + (rest[1] - datum[1]) * sin(base.pitch)) / cos(base.pitch)
                        - (rest[2] - datum[2])
                    if !isLoaded {
                        try require(abs(rise-3.25)<0.02,"unloaded rail rose \(rise)")
                    }
                    if isLoaded && key != "fan-rack-stack" {
                        try require(rise > 8.5,"upper hand hidden behind launcher, height \(rise)")
                        try require(travel>3,"rocket rack still hits \(hand), travel \(travel)")
                    }
                    var active = pose
                    active.fieldMove = .carousel
                    active.fieldStrength = 1
                    let open = mesh.project(active)
                    let pin = "auxShoulder" + String(id)
                    try require(open.sockets[pin] == view.sockets[pin], "shifted axle \(pin)")
                    try require(open.sockets[hand] != fitted, "locked wrist \(hand)")
                }
            }
            if !exportPath.isEmpty && (h == 7 || key.hasPrefix("fan") || key.hasPrefix("blade")) {
                rig.name = "\(key)-\(h)"
                try exportJSON(rig,base:base,fit:fit,geometry:geometry,projected:view)
            }
            views += 1
        }
    }
    print("ok \(rigs.count) silhouettes and \(views) fitted views")
}

/// The flying blade is the actual index set from the hand. Check handedness,
/// edge alignment, flight bounds, spin, and the handoff back to the fork.
func checkThrownDiscs() throws {
    var count = 0
    for side in ["L","R"] {
        for stage in ["1","2","3","sawmill","relaySaw"] {
            let name = "tool-arm\(side)-saw-\(stage)"
            let path = catalogURL.appendingPathComponent("LiveMixedHeroMesh-\(name).dataset/LiveMixedHeroMesh.json")
            let asset = try JSONDecoder().decode(Asset.self,from:Data(contentsOf:path))
            let tool = asset.model
            guard let disk = tool.detachedSaw(), let light = Hero.Mesh.point(asset.light),
                  let mesh = Hero.Mesh(disk,pitch:asset.pitch,light:light,family:.mixedHero,
                                       referenceRadius:nil,framePeriod:nil,projectionCenter:0,canvas:[-15,-15,30,30]),
                  let rotor = tool.visibilityGroups?.first, let index = rotor.vertices,
                  let pivot = tool.idle.sockets["arm\(side)SawPivot"],
                  let axle = disk.idle.sockets["arm\(side)SawAxis"] else { throw Failure("no blade \(name)") }
            try require(abs(axle[1]) < 0.001 && abs(axle[0]) > 0.95 &&
                        abs(pivot[0]) < 0.001 && abs(pivot[2]) < 0.001, "shield orientation \(name)")
            try require(Set(index).count == disk.idle.vertices.count && disk.faces.count == rotor.faces.count &&
                        rotor.faces.count < tool.faces.count, "fork escaped \(name)")
            for (i,key) in index.sorted().enumerated() {
                let p = tool.idle.vertices[key]
                let local = disk.idle.vertices[i]
                try require(zip(zip(p,pivot),local).allSatisfy { abs(($0.0.0 - $0.0.1) - $0.1) < 0.00001 }, "detached \(name)")
            }
            var docking = FlyingSawPose.Catch()
            var tips = Set<Int>()
            for step in 0...48 {
                let t = Double(step)/48
                let turn = FlyingSawPose(heading:t*2 * .pi, dock:0.31, returning:t>0.5,left:side=="L",
                                         age:t,time:16+t,span:min(1,8*t,8*(1-t)),heavy:stage=="sawmill",
                                         quiet:false,floor:sin(asset.pitch),docking:&docking)
                if (6...42).contains(step), abs(cos(turn.heading)) >= 0.5 {
                    let profile = cos(turn.heading)*turn.wing.y - sin(turn.heading)*sin(asset.pitch)*turn.wing.x
                    try require(abs(profile) > 0.36, "lost side teeth \(name) at \(step)")
                    if abs(cos(turn.heading)) > 0.98 {
                        try require(abs(profile) > 0.93, "side projection \(name)")
                    }
                }
                if step == 0 || step == 48 {
                    try require(abs(turn.heading-0.31)<0.0001 && turn.bank == 0 &&
                                abs(sin(turn.spin-(16+t)*2.8))<0.0001, "catch \(name)")
                }
                var pose = Hero.Pose(torsoHeading:turn.heading, legsHeading:turn.heading, headHeading:turn.heading,
                                     stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
                pose.mixedSawAngle = turn.spin
                pose.sawBank = turn.bank
                let view = mesh.project(pose)
                guard let tip = view.sockets["flightTooth"] else { throw Failure("no tip \(name)") }
                try require(abs(tip.x) < 14.5 && abs(tip.y) < 14.5, "tip outside disc \(name)")
                tips.insert(Int((tip.x * 10).rounded()))
                try require(!view.visible.isEmpty && view.vertices.allSatisfy { abs($0.x)<14.5 && abs($0.y)<14.5 } &&
                            view.sockets["arm\(side)SawPivot"] == .zero, "clipped \(name) at \(step)")
                count += 1
            }
            try require(tips.count > 16, "stationary flight marker \(name)")
        }
    }
    // Cross the revolution rounding threshold and the angle seam while
    // the wrist moves. A full-turn catch has to decelerate without a jump.
    for heavy in [true,false] {
        for phase in 0...99 {
            var latch = FlyingSawPose.Catch()
            var prior: FlyingSawPose?
            for frame in 0...26 {
                let t = Double(frame)/26
                let age = 0.65 + Double(phase)*0.01 + t*FlyingSawPose.dockDuration
                let pose = FlyingSawPose(heading:-0.08+t*0.16,dock:0,returning:true,left:true,
                                         age:age,time:age+7,span:1-t,heavy:heavy,quiet:false,floor:0.41,docking:&latch)
                if let prior {
                    try require(pose.spin >= prior.spin && pose.spin - prior.spin < 0.65 &&
                                abs(pose.heading - prior.heading)<0.25, "discontinuous saw catch \(phase) / \(frame)")
                }
                if frame == 26 {
                    let end = pose.spin-(age+7)*2.8
                    try require(abs(cos(end)-1)<1e-8 && abs(pose.heading)<1e-8, "return at the wrong phase")
                }
                prior = pose
            }
        }
    }
    print("ok \(count) thrown disc poses from the 10 mounted saws and 200 continuous catches")
}

/// Continuous inspection of the high-rank fan and the saw handoff. Both
/// scenes use the shipped mesh, markers, and animation functions. The
/// projectile follows a straight test path so its bank is easy to inspect.
func checkMechanisms(cache: inout [String:Asset]) throws {
    func ramp(_ x: Double) -> Double {
        let v = min(1,max(0,x))
        return v*v*(3-2*v)
    }
    var control = Sample("control", EvolutionEntry.carousel.trial)
    control.robot = .iskra
    guard let bare = Battle(map:.rust,robot:.iskra,seed:1,configuration:.init(evolutionRules:true),startingChassis:ChassisBuild()).snapshot.chassis else { throw Failure("missing control frame") }
    control.chassis = bare
    for part in ChassisFamily.carousel.definition.requirements {
        control.chassis.fit(ChassisModule(part:part.part,rank:part.rank,branch:part.branch)!)
    }
    control.chassis.setFormAppearance(.init(family:.carousel))
    var fan = Sample("fan",EvolutionEntry.carousel.trial)
    for rank in [3,4,5] {
        let item = ChassisModule(part:.arms, rank:rank, branch:.c)!
        control.chassis.fit(item)
        let (fit, base, geometry) = try compose(control,cache:&cache)
        let mesh = try renderMesh(geometry,base:base,label:fit.renderKey)
        for h in [5,6,7,0] {
            let angle = Double(h) * .pi / 4
            var pose = Hero.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                 stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
            pose.isFitting = true
            let view = mesh.project(pose)
            try require(view.sockets["mg0"] != nil && (view.sockets["mg2"] == nil) == (rank == 3)
                        && (view.sockets["mg4"] != nil) == (rank == 5), "incorrect hands \(rank)")
            if !exportPath.isEmpty {
                control.name = "control-\(rank)-\(h)"
                try exportJSON(control,base:base,fit:fit,geometry:geometry,projected:view)
            }
        }
        fan.chassis.fit(item)
    }
    let (fanFit,fanBase,fanModel) = try compose(fan,cache:&cache)
    let arms = try renderMesh(fanModel,base:fanBase,label:fanFit.renderKey)
    let scenario = EvolutionEntry.carousel.scenario
    let range = Battle(map:scenario.map, robot:fan.robot, seed:scenario.seed,
                       configuration:.init(hybridTechniques:true,evolutionRules:true),
                       startingLoadout:fan.loadout,sandbox:true,startingChassis:fan.chassis,
                       startingPracticeScenario:scenario)
    var volleys=Set<Int>()
    var flash=0
    var idleAxles: [CGPoint]?
    for i in 0..<120 {
        let t=Double(i)/119
        let heading = -.pi/2 + 0.86 * ramp(t*1.78) - 0.58 * ramp((t-0.64)/0.36)
        var pose = Hero.Pose(torsoHeading:heading,legsHeading:heading,headHeading:heading+0.12*sin(t * 2 * .pi),
                             stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
        pose.isFitting = true
        if i < 64 {
            pose.assemblyStroke = .init(target:.module(.arms),phase:Double(i)/63,swap:0.36,lock:0.72)
        } else {
            for j in 0...1 {
                range.step(seconds:1.0/60,movement:.zero,overdrive:i==64 && j==0)
            }
            let state=range.snapshot
            pose.auxiliaryGuns=state.chassisGuns
            for gun in pose.auxiliaryGuns where gun.fire>0.8 { volleys.insert(gun.index) }
            pose.drumAngles = ["armL":Double(i-64)*0.41,"armR":Double(i-64)*0.41]
            pose.fieldMove = .carousel
            pose.fieldStrength = ramp(Double(i-64)/12) * ramp(Double(119-i)/16)
        }
        let view=arms.project(pose)
        let must=requiredMarkers(fan)
        try require(must.isSubset(of:view.sockets.keys) && view.vertices.allSatisfy {
            $0.x.isFinite && $0.y.isFinite
        }, "lost fan pose \(i)")
        if view.faces.contains(where: { $0.contact>0.15 }) { flash += 1 }
        if i==0 { idleAxles=(0..<4).map { view.sockets["auxShoulder\($0)"]! } }
        if !exportPath.isEmpty {
            fan.name=String(format:"arms-%03d",i)
            try exportJSON(fan,base:fanBase,fit:fanFit,geometry:fanModel,projected:view)
        }
    }
    try require(volleys.count == 6 && idleAxles?.count == 4 && flash>3, "missing port \(volleys) or latch \(flash)")

    var hand = Sample(.iskra)
    hand.loadout = RobotLoadout()
    hand.loadout.equip(.saw,in:.armL,level:7)
    let (fit,base,geometry) = try compose(hand,cache:&cache)
    let wrist = try renderMesh(geometry,base:base,label:fit.renderKey)
    let slot = "armL"
    let weapon = hand.loadout[.armL]!
    let name = "tool-armL-saw-\(weapon.stage)"
    guard let tool = cache[name],let rot = tool.model.detachedSaw(),let light=Hero.Mesh.point(tool.light),
          let blade=Hero.Mesh(rot,pitch:tool.pitch,light:light,family:.mixedHero,referenceRadius:nil,
                              framePeriod:nil,projectionCenter:0,canvas:[-15,-15,30,30])
    else { throw Failure("detached left rig") }
    var docking = FlyingSawPose.Catch()
    for i in 0..<120 {
        let t = Double(i)/30
        let age=max(0,t-1.42)
        let heading = -1.51 + 1.22 * ramp(t/1.29) - 0.49 * ramp((t-3.1)/0.85)
        let out = age>0 && age<1.53
        var pose = Hero.Pose(torsoHeading:heading,legsHeading:heading,headHeading:heading,
                             stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
        pose.isFitting = true
        pose.mixedSawAngle = t*2.8
        if out { pose.hiddenMountParts = [.saw(slot:slot)] }
        let view = wrist.project(pose)
        guard let pin=view.sockets[slot], let end=view.sockets["armLSawPivot"] else { throw Failure("no pivot") }
        try require(hypot(pin.x-end.x,pin.y-end.y)<0.002, "blade detached at frame \(i)")
        if !exportPath.isEmpty {
            hand.name=String(format:"carrier-%03d",i)
            try exportJSON(hand,base:base,fit:fit,geometry:geometry,projected:view)
        }
        if out {
            let returning = age>0.765
            let turn = FlyingSawPose(heading:heading+(returning ? .pi : 0),dock:heading,returning:returning,left:true,
                                     age:age,time:t,span:min(age,1.53-age)/0.13,heavy:false,quiet:false,floor:sin(tool.pitch),docking:&docking)
            var free = Hero.Pose(torsoHeading:turn.heading,legsHeading:turn.heading,headHeading:turn.heading,
                                 stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
            free.mixedSawAngle=turn.spin
            free.sawBank=turn.bank
            let disk=blade.project(free)
            try require(!disk.visible.isEmpty && disk.sockets["armLSawPivot"] == .zero,"escaped carrier \(i)")
            if !exportPath.isEmpty {
                hand.name=String(format:"disk-%03d",i)
                try exportJSON(hand,base:tool,fit:fit,geometry:rot,projected:disk)
            }
        }
    }
    print("ok 240 continuous mechanism frames, 6 live auxiliary bores, \(flash) contact frames")
}

/// A complete chest is rendered from an actual run fitting. In particular
/// this catches a carrier retaining its starter motor indices after a swap.
func checkReactors(cache: inout [String:Asset]) throws {
    var count = 0, views = 0, poses = 0
    var radii = [Int:Double]()
    for rank in 0...ChassisBuild.maxRank {
        let options: [ChassisBranchID?] = rank < ChassisBuild.branchRank ? [nil]
            : ChassisPart.core.chassisDefinition.branches.map { $0.id }
        for branch in options {
            var rig = Sample(.iskra)
            rig.chassis = ChassisBuild()
            guard let part = ChassisModule(part:.core, rank:rank, branch:branch) else {
                throw Failure("invalid reactor branch at \(rank)")
            }
            rig.chassis.fit(part)
            let label = "core-\(rank)-\(branch?.rawValue ?? "base")"
            let (fit, base, geometry) = try compose(rig,cache:&cache)
            let mesh = try renderMesh(geometry,base:base,label:fit.renderKey)
            guard let motors = geometry.components?["part_core"]?.actuators,
                  let hub = geometry.idle.sockets["reactor"],
                  let rim = geometry.idle.sockets["reactorRim"] else {
                throw Failure("unpowered \(label)")
            }
            let radius = rim[0] - hub[0]
            try require(radius > (radii[rank-1] ?? 0), "radius did not grow \(label)")
            radii[rank] = radius
            try require(motors["reactorSeat\(rank)"] != nil, "wrong well \(label)")
            guard let core = geometry.components?["part_core"] else { throw Failure("no hull \(label)") }
            var vanes = [[Int]]()
            for end in ["Upper","Lower"] {
                let key = "reactorVane"+end
                guard let group = motors[key], group.count == 8,
                      core.sockets.contains("reactorPivot"+end) else { throw Failure("no shutter \(label)/\(end)") }
                let points = group.flatMap { geometry.faces[core.faces[$0]].indices }
                vanes.append(Array(Set(points)))
                try require(vanes.last?.count == 12, "invalid vane \(label)/\(end)")
            }
            let emitters = geometry.decals.indices.filter {
                geometry.decals[$0].role == .reactorPlenum || geometry.decals[$0].role == .reactorCorona
            }
            try require(emitters.count == 2, "missing intake lighting \(label)")
            try require((motors["reactorWheel"]?.count ?? 0) == 10 * rig.chassis.reactor.blades,
                        "wrong impeller \(label)")
            for h in 0..<8 {
                let angle = Double(h) * .pi / 4
                var pose = Hero.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                     stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
                pose.isFitting = true
                let rest = mesh.project(pose)
                var test = pose
                WorkshopModuleSample(subject:.reactor,time:1.04,reduceMotion:false).apply(to:&test)
                let powered = mesh.project(test)
                // Isolate the louvers from any carriage travel. Both must
                // clear the front face before the spindle starts its lift.
                var unlock = pose
                unlock.reactor.open = 0.53
                let split = mesh.project(unlock)
                try require(split.sockets["reactorDuct"] == rest.sockets["reactorDuct"],
                            "early extraction \(label)/\(h)")
                for vane in vanes {
                    try require(vane.contains { i in
                        let p = split.vertices[i], q = rest.vertices[i]
                        return hypot(p.x-q.x,p.y-q.y) > 0.32
                    }, "stalled vane \(label)/\(h)")
                }
                try require(powered.sockets["core"] != nil && powered.sockets["core"] != rest.sockets["core"]
                    && powered.sockets["core"] == powered.sockets["reactor"], "cell \(label)/\(h)")
                try require(powered.sockets["helmetBrow"] != rest.sockets["helmetBrow"]
                    && powered.sockets["helmetChin"] != rest.sockets["helmetChin"], "mask \(label)/\(h)")
                for anchor in ["waist","neck","armSeatL","armSeatR","headOptic","reactorAxis"] {
                    try require(powered.sockets[anchor] == rest.sockets[anchor] && rest.sockets[anchor] != nil,
                                "moving mount \(anchor) at \(label)/\(h)")
                }
                for i in emitters {
                    let p = geometry.decals[i].points
                    let light = rest.accents[i].alpha
                    if h == 6 {
                        try require(light > 0 && powered.accents[i].alpha > light, "dead engine at \(label)")
                    } else if h == 2 {
                        try require(light == 0 && powered.accents[i].alpha == 0, "backlit hull \(label)")
                    }
                    let front = powered.vertices[p[0]]
                    let ray = powered.vertices[p[1]], up = powered.vertices[p[2]]
                    let area = (ray.x-front.x)*(up.y-front.y)-(ray.y-front.y)*(up.x-front.x)
                    try require(area.isFinite && (powered.accents[i].alpha == 0 || abs(area) > 0.001),
                                "singular light plane \(label)")
                }
                for anchor in ["reactorRim","reactorSlideL","reactorSlideR"] {
                    try require(powered.sockets[anchor] != rest.sockets[anchor], "fixed \(anchor) at \(label)/\(h)")
                }
                var reduced = pose
                WorkshopModuleSample(subject:.reactor,time:0.3,reduceMotion:true).apply(to:&reduced)
                let quiet = mesh.project(reduced)
                try require(quiet.vertices == rest.vertices && quiet.sockets == rest.sockets,
                            "reduced motion still moves \(label)/\(h)")
                try require(geometry.decals.indices.contains {
                    geometry.decals[$0].role == .reactorGlass && quiet.accents[$0].alpha > rest.accents[$0].alpha
                }, "missing charge \(label)/\(h)")
                test.assemblyStroke = ReactorMotion.service(at:ReactorMotion.cycle)
                test.reactor = .demonstration(at:ReactorMotion.cycle)
                try require(mesh.project(test).vertices == rest.vertices, "unseated \(label)/\(h)")
                if !exportPath.isEmpty && [5,6,7,0].contains(h) {
                    rig.name = label + "-\(h)"
                    try exportJSON(rig,base:base,fit:fit,geometry:geometry,projected:rest)
                }
                views += 1
            }
            // One continuous progression for visual review. Every cycle
            // docks completely before advancing to the next rank.
            if branch == nil || branch == .b {
                for frame in 0..<75 {
                    let t = Double(frame)/30
                    let angle = ReactorMotion.heading(from: -.pi/4,at:t)
                    var pose = Hero.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                         stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
                    pose.isFitting = true
                    pose.reactor = .demonstration(at:t)
                    pose.assemblyStroke = ReactorMotion.service(at:t)
                    let view = mesh.project(pose)
                    try require(!view.visible.isEmpty && view.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite },
                                "invalid scene \(label)/\(frame)")
                    guard let bearing = view.sockets["reactorBearing"],
                          let intake = view.sockets["reactorDuct"] else { throw Failure("missing common spindle") }
                    try require(hypot(bearing.x-intake.x,bearing.y-intake.y) < 0.001,
                                "off-centre turbine \(label)/\(frame)")
                    if !exportPath.isEmpty {
                        rig.name = "power-" + String(format:"%03d",rank*75+frame)
                        try exportJSON(rig,base:base,fit:fit,geometry:geometry,projected:view)
                    }
                    poses += 1
                }
            }
            count += 1
        }
    }
    print("ok \(count) powered hulls, \(views) headings and reduced poses, \(poses) moving frames")
}
