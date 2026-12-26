import Foundation
import IskraCore

/// Warning boundaries and charge travel are tessellated in simulation space.
/// The camera foreshortens them with the floor. A unit, a crate and a flying
/// missile all occlude the same fragments in the depth buffer.
struct Deck {
    let mesh: SpatialMesh
    private let k = SpatialAxes.stretch

    func point(_ p: Vector2, height: Float = 0.14) -> XYZ {
        SpatialAxes.floor(p, height: height)
    }

    private func ray(_ a: Float) -> XYZ { SpatialAxes.course(a) }
    private func rim(_ a: XYZ, _ b: XYZ, _ color: LightInk, _ width: Float) {
        mesh.line(a,b,color,width,bias:0.065)
    }

    func arc(_ center: XYZ, _ radius: Float, color: LightInk,
             thickness: Float = 0.9, start: Float = 0, span: Float = .pi*2) {
        guard span > 0 else { return }
        let count = max(6, min(112,Int((radius*0.093+4)*span)))
        mesh.ring(center,radius,color,width:thickness,squash:k,start:start,span:span,sides:count)
    }

    func sector(_ p: XYZ, _ r: Float, inner: Float = 0, start: Float = 0, span: Float = .pi*2,
                edge: LightInk, body: LightInk, width: Float = 1.15, charge: Float = 0) {
        guard r > 0, span > 0 else { return }
        let steps = max(7,min(112,Int((r*0.093+4)*span)))
        let inset = min(r, max(0,inner))
        var d = ray(start)
        var a = p + d*r, x = p + d*inset
        if span < 6.28 { rim(x,a,edge,width) }
        for i in 1...steps {
            d = ray(start+span*Float(i)/Float(steps))
            let b = p + d*r, y = p + d*inset
            if inset > 0 {
                mesh.quad(a,b,y,x,body,.glass)
                rim(x,y,edge,width)
            } else {
                mesh.triangle(p,a,b,body,.glass)
            }
            rim(a,b,edge,width)
            a=b
            x=y
        }
        if span < 6.28 { rim(a,x,edge,width) }
        if charge>0 && charge<1 {
            let at = r-(r-inset)*(1-charge)
            arc(p,at,color:edge.alpha(0.52),thickness:width*0.65,start:start,span:span)
        }
    }

    /// AttackShape.stripContains clips along the aim axis. Fences alone
    /// measure distance to a segment, giving them semicircular end caps.
    func strip(_ a: XYZ, _ b: XYZ, _ near: Float, _ far: Float, edge: LightInk,
               body: LightInk, width: Float = 1.15, charge: Float = 0, round: Bool = false) {
        guard a != b else { return }
        let angle = atan2((b.y-a.y)/k,b.x-a.x)
        let side = ray(angle + .pi/2)
        let u=side*(near*0.5), v=side*(far*0.5)
        mesh.quad(a-u,b-v,b+v,a+u,body,.glass)
        rim(a-u,b-v,edge,width)
        rim(a+u,b+v,edge,width)
        if round {
            for (p,r,t) in [(a,near*0.5,angle+Float.pi/2), (b,far*0.5,angle-Float.pi/2)] {
                var old=p+ray(t)*r
                for i in 1...16 {
                    let next=p+ray(t+Float(i)*(.pi/16))*r
                    mesh.triangle(p,old,next,body,.glass)
                    rim(old,next,edge,width)
                    old=next
                }
            }
        } else {
            rim(a-u,a+u,edge,width)
            rim(b-v,b+v,edge,width)
        }
        if charge>0 && charge<1 {
            let at = a+(b-a)*charge
            let n = u+(v-u)*charge
            rim(at-n,at+n,edge.alpha(0.68),width*0.8)
        }
    }

    /// The seam is safe. Clip each warning hatch to the half-disc that
    /// actually deals damage, including after the phase changes sides.
    func induction(_ plate: SupplementalInductionPlateState, reduced: Bool) {
        let p = point(plate.center)
        let r = Float(plate.radius)
        let angle = Float(atan2(plate.unsafeNormal.y, plate.unsafeNormal.x))
        let normal = ray(angle), tangent = ray(angle + .pi/2)
        let border = ink(0x86A2C0, 0.65)
        arc(p, r, color: border, thickness: 1.12)
        rim(p - tangent*r, p + tangent*r, border, 1.18)
        guard plate.phase != .idle else { return }
        let hot = plate.phase == .active
        let strength = Float(plate.progress)
        let color: UInt32 = hot ? 0xFF685A : 0xFFA45F
        let paint = ink(color, hot ? 1 : 0.95, hot ? 1.26 : 1)
        sector(p, r, start: angle - .pi/2, span: .pi, edge: paint,
               body: ink(color, hot ? 0.23 : 0.13), charge: hot || reduced ? 0 : strength)

        // Diagonal strokes in the simulation's orthonormal basis. At u=0
        // the line ends on the seam. The other end lies on the outer circle.
        let half = r * 0.70710678
        let hatch = paint.alpha(hot ? 0.78 : 0.58)
        let diagonal = (tangent + normal) * 0.70710678
        let across = (normal - tangent) * 0.70710678
        for offset in stride(from: -half + 4, to: r, by: 11) {
            let reach = sqrt(max(0, r*r - offset*offset))
            let first = max(-reach, -offset)
            if first + 2 < reach {
                let base = p + across * offset
                rim(base + diagonal * (first + 1), base + diagonal * (reach - 1), hatch, 1.22)
            }
        }
    }

    func telegraph(_ state: TelegraphState, reduced: Bool) {
        let active = state.isActive
        let strength = max(0,min(1,Float(state.progress)))
        let safe: Bool
        if case .safe=state.shape { safe=true } else { safe=false }
        let hue: UInt32 = switch state.kind {
        case .repair,.support,.variantShield: 0x4FFFB0
        case .acid,.tunnelEaterAcid,.variantAcid: 0xC2F85B
        case .cryoField,.variantIce,.twinCryo,.waterBasin: 0x72D8FF
        case .gravityWell,.shutter,.variantBlink,.web: 0xC790FF
        case .bossArrival,.hiveHatch,.brood,.hammerBay: 0xFFBD70
        case .twinFlame,.hotSeam,.hiveFire,.hotTrack,.hammerFissure: 0xFF7C3A
        default: active ? 0xFF4659 : 0xFF8152
        }
        let color = safe ? 0x54F8C0:hue
        let rim=ink(color,active ? 0.93:0.79+0.2*strength,active ? 1.24:1.04)
        let fill=ink(color,active ? 0.19 : 0.052+0.082*strength)
        let width: Float = active || state.isEliteBurst ? 1.51:1.08
        let travel: Float = active || reduced ? 0:strength
        switch state.shape {
        case let .circle(c,r),let .safe(c,r):
            sector(point(c),Float(r),edge:rim,body:fill,width:width,charge:travel)
        case let .ring(c,i,o):
            sector(point(c),Float(o),inner:Float(i),edge:rim,body:fill,width:width,charge:travel)
        case let .lane(a,b,w):
            strip(point(a),point(b),Float(w),Float(w),edge:rim,body:fill,width:width,charge:travel)
        case let .fan(a,b,n,f):
            strip(point(a),point(b),Float(n),Float(f),edge:rim,body:fill,width:width,charge:travel)
        case let .cross(c,reach,w):
            for d in [XYZ(1,0,0), XYZ(0,k,0)] {
                let v=d*Float(reach)
                strip(point(c)-v,point(c)+v,Float(w),Float(w),edge:rim,body:fill,width:width,charge:travel)
            }
        }
    }
}

final class SpatialArena {
    private var machines = SpatialMachines()
    func reset() { machines=SpatialMachines() }

    func render(_ world: BattleSnapshot, previous: BattleSnapshot, fraction: CGFloat,
                viewport: CGRect, to mesh: SpatialMesh, time: Double, clock: Double, reduced: Bool,
                priorLoot: [Int:Vector2], previousSpread: [Int:CGPoint], currentSpread: [Int:CGPoint],
                practice: Bool, briefing: SupplementalArenaHazardSnapshot? = nil) {
        let deck = Deck(mesh:mesh)
        let pilot = world.playerPosition
        let eye = SpatialAxes.screen(SpatialAxes.floor(pilot,height:24))
        let bounds=viewport.insetBy(dx:-10,dy:-10)
        func visible(_ v:Vector2,_ r:Double) -> Bool {
            let p=SpatialAxes.screen(deck.point(v))
            return bounds.insetBy(dx:-CGFloat(r),dy:-CGFloat(r)).contains(p)
        }
        func place(_ key:WorldMachine, _ p:Vector2, _ motion:WorldMachine.Motion = .init(),
                   alpha:Float=1, radius:Float=0) {
            guard visible(p,250) else {return}
            let model=machines.model(key)
            let anchor=SpatialAxes.floor(p)
            let center=SpatialAxes.screen(anchor)
            let ext=model.bounds.offsetBy(dx:center.x,dy:center.y)
            guard bounds.intersects(ext) else {return}
            // A tall object between pilot and lens becomes translucent
            // progressively, so passing a post never hides the visor.
            let outside = max(ext.minX-eye.x,eye.x-ext.maxX,ext.minY-eye.y,eye.y-ext.maxY)
            let near = min(1,max(0,(22-outside)/19))
            let front = min(1,max(0,(eye.y-ext.minY-3)/22))
            let opacity=alpha*(1-0.82*Float(near*front))
            if radius>0 {mesh.shadow(anchor,radius:radius,opacity:0.52*opacity)}
            model.emit(motion,at:anchor,opacity:opacity,to:mesh)
        }
        func objective(at pos:Vector2, sector:MapID, linked:Bool, reach:Double=34) {
            guard visible(pos,120) else { return }
            place(.beacon(sector),pos,.station(time:time,progress:linked ? 1:0,linked:linked,reduced:reduced),
                  radius:16)
            let origin=deck.point(pos)
            if !linked {
                deck.arc(origin,Float(reach),color:ink(0x71E5FF,0.64))
                if !reduced {
                    let a=Float(time.truncatingRemainder(dividingBy:120))*1.65
                    deck.arc(origin,Float(reach),color:ink(0xA3FCFF,0.95,1.3),thickness:1.38,start:a,span:1.2)
                }
            }
        }
        func supply(_ pos:Vector2) {
            if visible(pos,62) {
                let distance=hypot(pos.x-pilot.x,pos.y-pilot.y)
                place(.cache,pos,.supply(time:time,distance:distance,reduced:reduced),radius:14)
            }
        }
        func gate(_ pos:Vector2,_ w:Double,_ h:Double,_ phase:SupplementalDockShutterPhase,
                  _ t:Double,_ open:Double) {
            guard visible(pos,max(w,h)+62) else {return}
            // The metal sill is 3 units high. A floor mark at z=0 would
            // disappear underneath it. Its leaves still occlude this strip.
            let base = deck.point(pos, height: 3.09)
            let d=XYZ(Float(w),0,0)
            let c:UInt32=phase == .closed ? 0xFF4E56:0xFFB05A
            if phase != .open {
                deck.strip(base-d, base+d, Float(h*2), Float(h*2), edge:ink(c, 1, 1.15),
                           body:ink(c, 0.19), width:1.55)
                let rail = base - XYZ(0, Float(h) * SpatialAxes.stretch * 0.88, 0)
                let length = phase == .closed || reduced ? Float(1) : min(1, max(0.06, Float(t)))
                for sign: Float in [-1, 1] {
                    mesh.line(rail + d * sign, rail + d * (sign * (1-length)), ink(c, 1, 1.26), 2)
                }
            }
            place(.shutter(width:w,depth:h),pos,.gate(phase,t,secondsOpen:open,reduced:reduced))
        }
        func perimeter(_ x:Double,_ y:Double) {
            let a=Float(x), b=Float(y)*SpatialAxes.stretch
            let corners=[XYZ(-a,-b,0), XYZ(a,-b,0), XYZ(a,b,0), XYZ(-a,b,0)]
            for i in 0..<4 {
                let p=corners[i],q=corners[(i+1)%4]
                mesh.tube(p,q,1.26,ink(0x385572),sides:4,edge:ink(0x80C3EF,0.59))
            }
        }
        if practice { perimeter(WorkshopPracticeScenario.halfWidth,WorkshopPracticeScenario.halfHeight) }
        if let room=world.supplementalArena {
            let zone=world.supplementalExpeditionWorld
            if zone == nil && briefing == nil { perimeter(room.arenaHalfWidth,room.arenaHalfHeight) }
            for item in zone?.obstacles ?? room.route.obstacles {
                place(.init(item),item.position)
            }
            objective(at:room.route.beacon,sector:.orbit,linked:zone?.beaconReached ?? room.beaconReached,
                      reach:room.route.beaconReach)
            if !(zone?.cacheTaken ?? room.cacheCollected) {supply(room.route.cache)}
            for state in zone?.hazards.map(\.snapshot) ?? [briefing ?? room.hazards] {
                switch state {
                case let .inductionPlate(f):
                    guard visible(f.center,f.radius+33) else {continue}
                    place(.induction,f.center,.hazard(.press,f.phase,f.progress,reduced:reduced))
                    deck.induction(f, reduced: reduced)
                case let .dockShutters(shutters):
                    for f in shutters { gate(f.center,f.halfWidth,f.halfDepth,f.phase,f.progress,f.secondsOpen) }
                }
            }
        } else {
            for item in world.obstacles {place(.init(item),item.position)}
            if let route=world.campaignRoute {
                if route.showsGuidance || route.beaconReached {
                    objective(at:route.beacon,sector:route.sector,linked:route.beaconReached)
                }
                if !route.cacheTaken {supply(route.cache)}
            }
        }
        for f in world.dockkeeperShutters?.lanes ?? [] {
            let phase:SupplementalDockShutterPhase = switch f.state {
            case .closed:.closed
            case .open:.open
            case .warning:.warning
            }
            gate(f.center,f.halfWidth,f.halfDepth,phase,f.progress,0)
        }
        for marker in world.operation?.markers ?? [] where visible(marker.position,marker.radius+100) {
            switch marker.kind {
            case .beacon: objective(at:marker.position,sector:.orbit,linked:marker.isComplete,reach:marker.radius)
            case .cache: if !marker.isComplete {supply(marker.position)}
            case .holdZone,.raidLeader:
                if !marker.isComplete {
                    let tint:UInt32=marker.kind == .holdZone ? 0x58F4DE:0xFFAB5B
                    deck.sector(deck.point(marker.position),Float(marker.radius),edge:ink(tint,marker.isActive ? 0.94:0.44),
                                body:ink(tint,0.055))
                }
            }
        }
        if let relay=world.relay, visible(relay.position, max(120,relay.strike?.radius ?? 0)) {
            let p=deck.point(relay.position)
            let c=relay.reward.accentHex
            let a=Float(relay.opacity)
            let r=Float(relay.radius)
            place(.relay,relay.position,.station(time:time,progress:relay.progress,linked:relay.phase == .captured,
                offline:relay.phase == .offline,reduced:reduced),alpha:a,radius:18)
            deck.arc(p,r,color:ink(c,0.41*a))
            deck.arc(p,r,color:ink(c,a,1.25),thickness:1.9,start:.pi/2,span:Float(relay.progress)*2 * .pi)
            if let strike=relay.strike {
                let t=Float(strike.progress)
                deck.sector(p,Float(strike.radius),edge:ink(0xFF7C50,1-t*0.4),body:ink(0xFF8859,0.12),charge:t)
                if strike.hasImpacted && !reduced {
                    mesh.tube(p,p+XYZ(0,0,134),4,ink(0xFFEACD,1-t,1.56),end:0.55,pass:.light)
                }
            }
        }
        for hazard in world.hazards {
            let at=deck.point(hazard.position)
            let active=hazard.phase == .active
            let warning=hazard.phase == .warning
            let power=Float(hazard.progress)
            let charge = reduced || active ? 0:power
            let motion=WorldMachine.Motion.hazard(hazard.kind,hazard.phase,hazard.progress,reduced:reduced)
            if let lane=hazard.lane {
                let w=Float(lane.width+world.playerRadius)
                let start=deck.point(lane.start), end=deck.point(lane.end)
                let contact=XYZ(0,-5*SpatialAxes.stretch,18.3)
                for pos in [lane.start,lane.end] {place(.pylon,pos,motion,radius:12)}
                if active || warning {
                    let c:UInt32=active ? 0xFFA3FC:0xFFAC55
                    deck.strip(start,end,w,w,edge:ink(c),body:ink(c,0.12),charge:charge,round:true)
                    if active {
                        let s=start+contact, e=end+contact
                        mesh.tube(s,e,1.14,ink(0xFAE5FF,1,1.45),sides:5)
                        mesh.tube(s,e,3.54,ink(0xCB5BFF,0.22,1.25),sides:6,pass:.light)
                        if !reduced {
                            var prev=s
                            for n in 1...14 {
                                let f=Float(n)/14
                                let z=sin(f * .pi)*cos(Float(n*8)+Float(time*23))*5
                                let next=s+(e-s)*f+XYZ(0,0,z)
                                mesh.tube(prev,next,0.56,ink(0xFFD8FF,0.86,1.51),sides:3,pass:.light,caps:false)
                                prev=next
                            }
                        }
                    }
                }
                continue
            }
            if let flow=hazard.current {
                guard visible(hazard.position,flow.halfLength+flow.halfWidth) else {continue}
                let axis=SpatialAxes.course(Float(flow.heading))
                let side=SpatialAxes.course(Float(flow.heading)+Float.pi/2)
                let length=Float(flow.halfLength), w=Float(flow.halfWidth)*2
                let color=ink(0x55C6F9,active ? 0.9:(warning ? 0.62:0.21))
                deck.strip(at-axis*length,at+axis*length,w,w,edge:color,body:color.alpha(0.06))
                if active || warning {
                    for i in 0..<4 {
                        let f=(Float(i)*0.25+(reduced ? 0.12:Float(time)*0.38)).truncatingRemainder(dividingBy:1)
                        let tip=at+axis*((length-10)*(2*f-1))
                        let arm=side*(w*0.2)
                        for edge in [arm,-arm] {
                            mesh.line(tip-axis*9+edge,tip,color.alpha(sin(f * .pi)),1.18,bias:0.05)
                        }
                    }
                }
                continue
            }
            guard visible(hazard.position,hazard.radius+102) else {continue}
            if let key=WorldMachine(hazard.kind) {place(key,hazard.position,motion)}
            guard active || warning else {continue}
            let radius=Float(hazard.radius+(hazard.kind == .airlock ? 0:world.playerRadius*0.3))
            let ice=hazard.kind == .cryovent
            let tint:UInt32=ice ? 0x6CDAFF:(active ? 0xFF5C48:0xFFB44F)
            deck.sector(at,radius,inner:Float(hazard.innerRadius ?? 0),edge:ink(tint,0.92,1.12),
                        body:ink(tint,active ? 0.18:0.094),charge:charge)
            if active && !reduced {
                if hazard.kind == .press {
                    mesh.burst(at,radius:radius,phase:power*3.2,color:ink(0xFFB16B),count:13,upward:0.31)
                } else if ice || hazard.kind == .geyser {
                    for n in 0..<8 {
                        let step=Float(n)
                        let f=(power*2+step*0.381).truncatingRemainder(dividingBy:1)
                        let src=at+SpatialAxes.course(step*2.39)*(radius*0.44)
                        let h=sin(f * .pi)*35
                        mesh.tube(src+XYZ(0,0,3),src+XYZ(0,0,4+h),3.12,
                                  ink(tint,0.28*(1-f),1.2),end:0.14,sides:4,pass:.light)
                    }
                }
            }
        }
        for item in world.fieldCaches where visible(item.position,40) {
            let position=deck.point(item.position)
            mesh.shadow(position,radius:Float(item.radius)*0.83)
            SpatialLoot.emit(.cache,at:position,yaw:0,to:mesh)
            if item.health<item.maxHealth {
                mesh.integrity(at:position+XYZ(0,-2,25),fraction:Float(item.health/max(1,item.maxHealth)),
                               width:20,tint:ink(0x62E9FF))
            }
        }
        for item in world.pickups {
            let key=item.id
            let to=currentSpread[key] ?? .zero
            let from=previousSpread[key] ?? (priorLoot[key] == nil ? to:.zero)
            let old=priorLoot[key] ?? item.position
            let prev=SpatialAxes.floor(old)+SpatialAxes.at(from)
            let next=SpatialAxes.floor(item.position)+SpatialAxes.at(to)
            let ground=prev+(next-prev)*Float(fraction)
            guard bounds.insetBy(dx:-19,dy:-30).contains(SpatialAxes.screen(ground)) else {continue}
            let kind=FieldLootFigure(item)
            let lift=kind.pose(id:key,time:time,reduceMotion:reduced).lift
            let base=ground+XYZ(0,0,Float(lift)/SpatialAxes.c)
            let small=kind == .experience || kind == .scrap
            let span=Float(kind.side)
            mesh.shadow(base,radius:span*0.21,opacity:small ? 0.33:0.62)
            SpatialLoot.emit(kind,at:base,yaw:SpatialLoot.angle(kind,id:key,time:time,quiet:reduced),to:mesh)
            if !small {
                let p=ground+XYZ(0,0,0.17)
                mesh.disc(p,span*0.44,span*0.61,ink(kind.light,0.075),sides:12,pass:.light)
            }
        }
        for f in world.hammerCracks where clock<f.endTime {
            let progress=max(0,min(1,Float((clock-f.triggerTime)/max(0.001,f.endTime-f.triggerTime))))
            let c=ink(0xFF903F,1-progress,1.22)
            deck.strip(deck.point(f.start),deck.point(f.end),Float(f.width),Float(f.width),
                       edge:c,body:c.alpha(0.18),width:0.77)
        }
        for attack in world.telegraphs {deck.telegraph(attack,reduced:reduced)}
    }
}
