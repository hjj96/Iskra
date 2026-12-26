import Foundation
import IskraCore

// Production solids, projected with the production camera. This command runs
// without the iOS SDK. Metal shading and presentation are checked on device.
typealias Motion = WorldMachine.Motion
let output = CommandLine.arguments.dropFirst(2).first ?? ""
var failures = Set<String>()
var faceCount = 0, poseCount = 0
func check(_ condition: Bool, _ why: @autoclosure () -> String) {
    if !condition { failures.insert(why()) }
}

func validate(_ rig: WorldMachine.Rig, _ name: String) {
    let box = rig.envelope
    check(!box.isNull && box.width > 0 && box.height > 0, name+" empty envelope")
    if let spindle=rig.spindle {
        check(rig.pieces.indices.contains(spindle) && rig.symmetry > 1, name+" invalid spindle")
        let part=rig.pieces[spindle]
        let all=part.facets.flatMap(\.vertices)
        check(all.contains(where: { abs($0.x)+abs($0.y) > 0.1 }),name+" zero-size rotor")
        let smallTurn=rig.period / 257
        let a=all.max { hypot($0.x,$0.y) < hypot($1.x,$1.y) }!
        let p=WorldMachine.V(a.x*cos(smallTurn)-a.y*sin(smallTurn),a.x*sin(smallTurn)+a.y*cos(smallTurn),a.z)
        check(p != a && abs(hypot(p.x,p.y)-hypot(a.x,a.y)) < 1e-5,name+" rotor step")
    }
    check(rig.pieces.count <= 14, name+" excess layers")
    for (i,p) in rig.pieces.enumerated() {
        check(!p.facets.isEmpty, name+" empty layer \(i)")
        for (f,face) in p.facets.enumerated() {
            faceCount += 1
            let key = "\(name) layer \(i) facet \(f)"
            check(WorldMachine.palette.indices.contains(face.tone) &&
                  WorldMachine.palette.indices.contains(face.rim), key+" ink")
            let a = face.points
            var area = 0.0
            for (j,u) in a.enumerated() {
                let v = a[(j+1) % a.count]
                area += u.x*v.y-v.x*u.y
            }
            check(a.count >= 3 && area.isFinite && abs(area) > 0.00001, key+" degenerate face")
        }
        let bounds = WorldMachine.bounds(p.facets.map(\.points))
        let relaxed = box.insetBy(dx:-1e-5,dy:-1e-5)
        for t in 0...8 {
            let state = Motion(stroke:Double(t)/8,release:1-Double(t)/8,power:t%2 == 0 ? 1 : 0)
            let pos = p.position(state)
            let rect = bounds.offsetBy(dx:pos.x,dy:pos.y)
            check(rect.minX >= relaxed.minX && rect.maxX <= relaxed.maxX &&
                  rect.minY >= relaxed.minY && rect.maxY <= relaxed.maxY, "\(name) layer \(i) escaped travel")
        }
    }
}

func verifyMotion() {
    for kind in [BattleHazardKind.press,.geyser,.cryovent,.airlock,.fence] {
        let model = WorldMachine(kind)!.makeRig()
        func sample(_ phase: BattleHazardPhase, _ t: Double, _ reduce: Bool = false) -> Motion {
            .hazard(kind,phase,t,reduced:reduce)
        }
        for (a,b) in [(BattleHazardPhase.idle,BattleHazardPhase.warning),(.warning,.active),(.active,.idle)] {
            let before = sample(a,1), after = sample(b,0)
            let label = "\(kind) \(a) to \(b)"
            let delta=(before.turn-after.turn)/model.period
            check(abs(delta-delta.rounded()) < 1e-7,label+" skipped blade")
            for p in model.pieces {
                let x = p.position(before), y = p.position(after)
                check(hypot(x.x-y.x,x.y-y.y) < 0.001,label+" discontinuity")
            }
            check(sample(a,0,true) == sample(a,1,true),label+" reduced motion")
        }
        for i in 0...240 {
            let u = Double(i)/240
            for phase in [BattleHazardPhase.idle,.warning,.active] {
                let state = sample(phase,u)
                let valid = [state.stroke,state.release,state.power,state.lamp].allSatisfy {
                    $0.isFinite && $0 >= -1e-6 && $0 <= 1.00001
                }
                check(valid,"\(kind) \(phase) outside actuator range")
                if kind == .press && phase == .warning && i < 240 {
                    check(state.stroke > 0,"press landed before contact")
                }
                poseCount += 1
            }
        }
        if kind == .press {
            let ram = model.pieces.filter { $0.stroke.z == 29 && !$0.lamp }
            let bottom = ram.flatMap(\.facets).flatMap(\.vertices).map(\.z).min()
            check(bottom == 7 && sample(.active,0).stroke == 0,"ram above anvil at hit")
            check(sample(.warning,0.8).stroke == 1,"missing press anticipation")
        }
    }
    check(Motion.station(time:0,progress:0.2,linked:false,reduced:true) ==
          Motion.station(time:2,progress:0.9,linked:false,reduced:true),"mast reduced motion")
    check(Motion.supply(time:0,distance:0,reduced:true) ==
          Motion.supply(time:3,distance:93,reduced:true),"supply reduced motion")
    check(Motion.gate(.open,0,secondsOpen:0,reduced:false).stroke == 1 &&
          Motion.gate(.open,0,secondsOpen:0.21,reduced:false).stroke == 0,"gate release")
}

let list: [(String,WorldMachine)] = [
("press",.press),("vent",.vent),("geyser",.geyser),("airlock",.airlock),("pylon",.pylon),("induction",.induction),
("shutter",.shutter(width:52,depth:16)),("relay",.relay),("cache",.cache)] + MapID.allCases.map { ("beacon-"+$0.rawValue, .beacon($0)) }
let missions = MapID.allCases.map { map in (map, Battle(map:map, seed:112, startingOperation:map == .spillway ? .distributor : nil).snapshot) }
var missionFrames = [(String,WorldMachine)]()
for (map, snapshot) in missions {
    for o in snapshot.obstacles { missionFrames.append(("\(map.rawValue)-\(o.id)-\(o.kind.rawValue)",WorldMachine(o))) }
}
var extras = [(String,WorldMachine)]()
var generated = Set<WorldMachine>()
for sector in SupplementalSectorID.allCases {
    for o in sector.definition.route.obstacles {
        extras.append(("\(sector.rawValue)-\(o.id)-\(o.kind.rawValue)", WorldMachine(o)))
    }
    var arena = SupplementalExpeditionWorld(sector:sector)
    for x in -2...2 {
        for y in -2...2 {
            _ = arena.advance(to:0,playerPosition:Vector2(x:Double(x*570),y:Double(y*570)),playerRadius:15)
            for o in arena.snapshot.obstacles { generated.insert(WorldMachine(o)) }
        }
    }
}

verifyMotion()
let all = list + missionFrames + extras
let kinds = Set((all.map(\.1) + generated).compactMap { item -> WorldMachine.Structure? in
    if case .structure(let name,_) = item { return name }
    return nil
})
check(kinds == Set(WorldMachine.Structure.allCases),"missing scenery style")
check(missionFrames.count == 29 && !generated.isEmpty,"missing map or expedition fixtures")
for (name,model) in all { validate(model.makeRig(),name) }
for (n,model) in generated.enumerated() { validate(model.makeRig(),"generated-\(n)") }
func part(_ p: WorldMachine.Piece)->[String:Any]{
    func coord(_ v: WorldMachine.V)->[Double] { [v.x,v.y,v.z] }
    let faces = p.facets.map { f -> [String:Any] in
        ["t":f.tone,"r":f.rim,"w":f.width,"xyz":f.vertices.map(coord),"pts":f.points.map { [Double($0.x),Double($0.y)] }]
    }
    return ["move":coord(p.stroke),"shift":coord(p.release),"rise":coord(p.power),"bulb":p.lamp,"faces":faces]
}

func motion(_ m: Motion) -> [String: Double] {
    ["stroke":m.stroke, "release":m.release, "turn":m.turn, "lamp":m.lamp, "power":m.power]
}

// Use the actual encounter offsets and phase durations, including a full
// dock cycle, rather than a second animation clock for the comparison reel.
var tracks = [String:[[String: Double]]]()
let duration = 8*30
for (map,_) in missions where map != .spillway {
    let battle = Battle(map:map, seed:112)
    var phases = Set<BattleHazardPhase>()
    for _ in 0..<duration {
        if let h = battle.snapshot.hazards.first(where: { $0.id == 1 }) {
            phases.insert(h.phase)
            let state = Motion.hazard(h.kind,h.phase,h.progress,reduced:false)
            tracks[h.kind.rawValue,default:[]].append(motion(state))
        }
        battle.step(seconds:1.0/60,movement:.zero)
        battle.step(seconds:1.0/60,movement:.zero)
    }
    check(phases.count == 3,"\(map) missing phase")
}
var dock = SupplementalArenaHazards(sector:.dock)
for i in 0..<duration {
    let time = Double(i)/30
    if case .dockShutters(let shutters) = dock.advance(to:time).snapshot, let s = shutters.first {
        let state = Motion.gate(s.phase,s.progress,secondsOpen:s.secondsOpen,reduced:false)
        tracks["shutter",default:[]].append(motion(state))
        if s.phase == .closed { check(state.stroke == 1,"closed gate leaves gap") }
        if s.phase == .open && s.secondsOpen > 0.21 { check(state.stroke == 0,"gate stuck after opening") }
    }
    let progress = min(1,max(0,(time-0.65)/1.45))
    let mast = Motion.station(time:time,progress:progress,linked:progress >= 1,reduced:false)
    tracks["station",default:[]].append(motion(mast))
    let distance = 55.0 + 42*cos(time*1.6)
    tracks["supply",default:[]].append(motion(.supply(time:time,distance:distance,reduced:false)))
}
check(tracks.count == 8 && tracks.values.allSatisfy { $0.count == duration },"incomplete footage")
if !failures.isEmpty {
    for failure in failures.sorted().prefix(24) { print("FAIL",failure) }
    exit(1)
}
print("\(list.count) machines, \(missionFrames.count) sector fixtures, \(extras.count) route fixtures, \(generated.count) procedural shapes")
print("\(kinds.count) scenery types, \(faceCount) faces, \(poseCount) phase poses, \(duration*tracks.count) motion samples")
if !output.isEmpty {
    var results: [String:Any] = ["timeline":tracks,"fps":30]
    for (name,model) in all {
        let r = model.makeRig()
        results[name] = ["parts":r.pieces.map(part),"period":r.period,
                         "axis":r.spindle ?? -1] as [String:Any]
    }
    results["palette"] = WorldMachine.palette.map { Int($0) }
    let file = URL(fileURLWithPath:output).appendingPathComponent("rigs.json")
    try JSONSerialization.data(withJSONObject:results, options:[.sortedKeys]).write(to:file)
}
