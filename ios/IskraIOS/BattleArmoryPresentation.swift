import Foundation
import IskraCore

/// A pair of tapering jets follows the actual shoulder bearings, including
/// the lift of a leap. History contains only positions that were rendered.
/// Nothing extends through an obstacle the pilot failed to clear.
struct DriveTrail {
    private struct Sample {
        let ground: XYZ
        let left: XYZ
        let right: XYZ
        let time: Double
    }

    private var path: [Sample] = []
    private var previous: Sample?
    private var driving = false
    private let lifetime = 0.19

    mutating func clear() {
        path.removeAll(keepingCapacity: true)
        previous = nil
        driving = false
    }

    mutating func sample(at ground: XYZ, left: XYZ, right: XYZ, time: Double,
                         active: Bool, color: LightInk, to mesh: SpatialMesh) {
        let now = Sample(ground: ground, left: left, right: right, time: time)
        if let prior = previous, time < prior.time || time - prior.time >= lifetime { clear() }
        defer {
            previous = now
            driving = active
        }
        if active {
            if !driving {
                path.removeAll(keepingCapacity: true)
                if let previous { path.append(previous) }
            }
            if let last = path.last {
                let step = ground - last.ground
                // Ignore double submissions at the same tick (layout and
                // pause), and rotations in place against a solid wall.
                if time > last.time && step.dot3(step) > 0.55 {
                    if path.count == 16 { path.removeFirst() }
                    path.append(now)
                }
            } else {
                path.append(now)
            }
        }
        guard !path.isEmpty else { return }
        path.removeAll { time - $0.time >= lifetime }
        guard let last = path.last, path.count > 1 else { return }
        let head = max(0, 1 - Float((time - last.time) / lifetime))
        let gain = head * head
        // Smooth a steering change over adjacent bearings. This is a
        // convex blend, so the trace never overshoots a resolved stop.
        func knot(_ i: Int) -> Sample {
            let point = path[i]
            guard i > 0, i < path.count - 1 else { return point }
            let a = path[i - 1], b = path[i + 1]
            return Sample(ground: point.ground,
                          left: point.left * 0.5 + (a.left + b.left) * 0.25,
                          right: point.right * 0.5 + (a.right + b.right) * 0.25,
                          time: point.time)
        }
        var a = path[0]
        var r: Float = 0.07
        for i in 1..<path.count {
            let b = knot(i)
            let f = max(0, 1 - Float((time - b.time) / lifetime))
            let t = min(f, Float(i) * 0.32)
            let width = 0.11 + 1.53 * t
            let shine = color.lit(1.62).alpha(gain * t * 0.72)
            func jet(_ start: XYZ, _ end: XYZ) {
                mesh.tube(start, end, r, shine, end: width, sides: 5, pass: .light, caps: false)
                mesh.line(start, end, ink(0xD5FAFF, t * gain * 0.93, 1.41), 0.57, bias: 0.055)
            }
            jet(a.left, b.left)
            jet(a.right, b.right)
            r = width
            a = b
        }
    }
}

@MainActor
final class SpatialOrdnance {
    private struct Launch {
        let path: ShotCorrection
        let longitudinal: Float

        // Reconcile the authored start/aim arc with the real port in depth.
        // Artillery follows the same tangent at launch and at the impact tick.
        func offset(_ age: Double) -> XYZ {
            let v=path.offset(at:age)
            let t=Float(max(0,1-age/max(0.001,path.duration)))
            let y=longitudinal*t*t*(3-2*t)
            let z=(Float(v.y)-y*SpatialAxes.s)/SpatialAxes.c
            return XYZ(Float(v.x),y,z)
        }
    }

    @MainActor private final class Blade {
        let rig=LiveHeroMeshPresentation(family:.mixedHero)
        var docking=FlyingSawPose.Catch()
    }

    private struct Gun:Hashable {
        let slot:MountSlot
        let port:WeaponMountPort?
    }

    private var launches=[Int:Launch]()
    private var blades=[Int:Blade]()
    private var footsteps=[(point:CGPoint,time:Double)]()
    private var driveTrail = DriveTrail()
    private var escorts=LiveEnemyMeshPresentation()
    private var outlets=[Gun:XYZ]()
    private var previousSparks=[Int:XYZ]()
    private var liveSources=[Int:XYZ]()
    private var sources=[Gun:WeaponEffectState]()
    private var frameIDs=Set<Int>()
    private let up=XYZ(0,0,1)

    func reset() {
        launches.removeAll()
        blades.removeAll()
        footsteps.removeAll()
        driveTrail.clear()
        escorts.removeAll()
        outlets.removeAll()
        previousSparks.removeAll()
        liveSources.removeAll()
        sources.removeAll()
        frameIDs.removeAll()
    }

    func footfall(at p:CGPoint,time:Double) {
        if footsteps.count>=10 {footsteps.removeFirst()}
        footsteps.append((p,time))
    }

    private func emitter(_ key:String, on hero:LiveHeroMeshPresentation) -> XYZ? {
        if let n=hero.socket3(key) {return n}
        switch key {
        case "repulsorEmitter":
            if let a=hero.socket3("repulsorL") ?? hero.socket3("repulsorCenterL"),
               let b=hero.socket3("repulsorR") ?? hero.socket3("repulsorCenterR") { return (a+b)*0.5 }
        case "lancet": return hero.socket3("armR") ?? hero.socket3("armL")
        case "cryoFieldEmitter": return hero.socket3("cryoFieldPort")
        case "mineLayerPort": return hero.socket3("mineLayerDrop")
        case "interruptPadL": return hero.socket3("interruptPadR")
        case "interruptPadR": return hero.socket3("interruptPadL")
        default: break
        }
        return nil
    }

    private func barrel(_ slot:MountSlot,_ port:WeaponMountPort?,on hero:LiveHeroMeshPresentation) -> XYZ? {
        if let source=outlets[Gun(slot:slot,port:port)] {return source}
        if case .rocket(let index)=port, let a=hero.socket3(slot.rawValue+"Nose"+String(index)) {return a}
        if let name=port?.sourceAnchor(in:slot),let p=hero.socket3(name) {return p}
        return hero.socket3(slot.rawValue)
    }

    private func orient(_ shot:ProjectileState,hero:LiveHeroMeshPresentation) -> Launch? {
        guard shot.side == .player,let start=shot.launchOrigin,shot.age<0.064 else {return nil}
        guard let port=shot.chassisEmitter.flatMap({ emitter($0,on:hero) })
                ?? shot.slot.flatMap({barrel($0,shot.mountPort,on:hero)}) else {return nil}
        var rail: ShotCorrection.Rail?
        if shot.style == .rocket,let slot=shot.slot,case .rocket(let index)=shot.mountPort {
            let base=hero.socket3(slot.rawValue+"Cup"+String(index))
            rail = .init(port:SpatialAxes.screen(port),base:base.map(SpatialAxes.screen),
                         pilot:SpatialAxes.screen(hero.origin),side:slot == .armR || slot == .shR ? -1:1)
        }
        let delta=port-SpatialAxes.floor(start)
        let shift=SpatialAxes.screen(delta)
        let progress=SpatialAxes.screen(SpatialAxes.floor(shot.position)-SpatialAxes.floor(start))
        let dx=progress.x,dy=progress.y
        let distance=dx*dx+dy*dy
        let advance=distance>0 ? Double((shift.x*dx+shift.y*dy)/distance)*shot.age:0
        let hold:Bool = switch shot.style {
        case nil,.bolt,.tracer,.shell,.disc:true
        default:false
        }
        let path=ShotCorrection(originDelta:shift,projectileOrigin:start,duration:max(0.10,advance*2),
                                holdsElevation:hold,aim:shot.projectedAim,groundScale:CGFloat(SpatialAxes.ground),rail:rail)
        return Launch(path:path,longitudinal:delta.y)
    }

    func render(_ world:BattleSnapshot,previous:BattleSnapshot,at time:Double,clock:Double,fraction:CGFloat,
                prior:[Int:ProjectileState],webs:[Int:WebGlobFlightState],effects:[WeaponEffectState],
                chassis:[ChassisEffectState],hero:LiveHeroMeshPresentation,enemies:LiveEnemyMeshPresentation,
                viewport:CGRect,quiet:Bool,to mesh:SpatialMesh) {
        let stress=world.projectiles.count+world.enemies.count+effects.count
        let fx=CombatLight(mesh:mesh,time:time,quiet:quiet,crowded:stress>92,viewport:viewport)
        let f=Float(fraction)
        frameIDs.removeAll(keepingCapacity:true)
        outlets.removeAll(keepingCapacity:true)
        escorts.beginFrame()
        for shot in world.projectiles where shot.isOrbital {
            let from=prior[shot.id] ?? shot
            let a=SpatialAxes.floor(from.position),b=SpatialAxes.floor(shot.position)
            let ground=a+(b-a)*f
            guard fx.sees(ground,margin:65) else {continue}
            let h=from.heading+atan2(sin(shot.heading-from.heading),cos(shot.heading-from.heading))*Double(f)
            let wing=shot.evolution == .wingpair,halo=shot.evolution == .halo
            let kind=wing ? "escort-pair":(halo ? "escort-halo":(shot.isOverdriveOrbital ? "escort-wasp":"escort-orbiter"))
            let bob=quiet ? 0:sin(clock*6+Double(shot.id%31)*0.7)
            let z=Float(max(7,from.altitude+(shot.altitude-from.altitude)*Double(f))+bob)/SpatialAxes.c
            let phase=clock/(LiveEnemyMeshPresentation.cyclePeriod(for:kind) ?? 0.74)+Double(shot.id%11)/11
            let p=ground+up*z
            mesh.shadow(p,radius:Float(shot.radius)*0.94,opacity:0.41)
            guard escorts.render(id:shot.id,model:kind,heading:h,stridePhase:phase,strideWeight:quiet ? 0:1,
                                 at:SpatialAxes.screen(p),depth:0,radius:shot.radius,scale:wing ? 2.08:(halo ? 1.53:1.68),
                                 height:z,in:mesh) else {continue}
            if let slot=shot.slot,let tip=escorts.socket3(named:"outlet",id:shot.id) {
                outlets[Gun(slot:slot,port:shot.mountPort)]=tip
            }
            if !quiet,let jet=escorts.socket3(named:"engine",id:shot.id) {
                let glow:UInt32=shot.isOverdriveOrbital ? 0xFFA268:0x42FFCB
                mesh.tube(jet,jet-SpatialAxes.course(Float(h)).unit*9,1.42,ink(glow,0.87,1.37),
                          end:0.09,sides:5,pass:.light)
            }
        }
        escorts.endFrame()
        for shot in world.projectiles where !shot.isOrbital {
            let key=shot.id
            if launches[key]==nil {launches[key]=orient(shot,hero:hero)}
            let launch=launches[key]
            if launch != nil || shot.sawFlight != nil {frameIDs.insert(key)}
            let earlier=prior[key]
            let a=SpatialAxes.floor(earlier?.position ?? shot.launchOrigin ?? shot.position)
            let b=SpatialAxes.floor(shot.position)
            let oldAge=earlier?.age ?? (shot.launchOrigin == nil ? shot.age:0)
            let dt=shot.age-oldAge
            let age=max(0,oldAge+dt*Double(f))
            let z0=Float(earlier?.altitude ?? 0)/SpatialAxes.c
            let z1=Float(shot.altitude)/SpatialAxes.c
            let z=z0+(z1-z0)*f
            let ground=a+(b-a)*f
            var point=ground+up*z
            var tangent=SpatialAxes.course(Float(shot.heading)).unit
            if let launch {
                point += launch.offset(age)
                if dt>0.00001 {
                    let step=min(0.001,dt*0.19)
                    let v=(b-a+up*(z1-z0))*Float(step/dt)+launch.offset(age+step)-launch.offset(age)
                    if v.magnitude>0.0001 {tangent=v.unit}
                }
            } else if shot.style == .grenade || shot.style == .rocket {
                let v=b-a+up*(z1-z0)
                if v.magnitude>0.001 {tangent=v.unit}
            }
            point.z=max(point.z,shot.side == .hostile ? max(5.5,Float(shot.radius)*1.13):2.65)
            guard fx.sees(point,margin:75) else {continue}
            if let saw=shot.sawFlight {
                flyingSaw(shot,saw,point:point,ground:ground,hero:hero,age:age,clock:clock,fx:fx)
            } else if shot.side == .hostile {
                hostile(shot,position:point,direction:tangent,age:Float(age),fx:fx)
            } else {
                projectile(shot,position:point,direction:tangent,age:Float(age),fx:fx)
            }
        }
        for state in world.webGlobFlights {
            let old=webs[state.id] ?? state
            let x=SpatialAxes.floor(old.position,height:Float(old.altitude)/SpatialAxes.c)
            let y=SpatialAxes.floor(state.position,height:Float(state.altitude)/SpatialAxes.c)
            let at=x+(y-x)*f+up*2.7
            guard fx.sees(at) else {continue}
            mesh.shadow(at,radius:5)
            mesh.gem(at,XYZ(5,5,6),ink(0x9268DD),angle:fx.now*3,edge:ink(0xFFCEFF,1,1.36))
            mesh.beacon(at+SpatialAxes.eye*4,radius:2.1,color:ink(0xFF99F9))
        }
        swarms(world,hero:hero,fx:fx)
        actions(world,hero:hero,events:effects,chassis:chassis,fx:fx)
        enemyWeapons(world,enemies:enemies,hero:hero,clock:clock,fx:fx)
        feedback(world,hero:hero,clock:clock,fx:fx)
        for id in launches.keys where !frameIDs.contains(id) { launches.removeValue(forKey:id) }
        for id in blades.keys where !frameIDs.contains(id) { blades.removeValue(forKey:id) }
    }

    private func flyingSaw(_ shot:ProjectileState,_ saw:SawFlightPresentation,point:XYZ,ground:XYZ,
                           hero:LiveHeroMeshPresentation,age:Double,clock:Double,fx:CombatLight) {
        let blade=blades[shot.id] ?? Blade()
        blades[shot.id]=blade
        let slot=shot.slot ?? .armL
        let dock=hero.socket3(slot.rawValue)
        let stage=min(4,max(1,saw.stage)), heavy=shot.evolution == .sawmill
        let name="flight-tool-"+slot.rawValue+"-saw-"+(shot.evolution?.rawValue ?? String(stage))
        let duration=FlyingSawPose.dockDuration
        var span=min(1,age/duration),at=point
        var wrist:Double?
        if let dock {
            if let seat=hero.socket3("socket_"+slot.rawValue) {
                let axis=SpatialAxes.screen(dock-seat)
                wrist=atan2(Double(axis.y)/Double(SpatialAxes.ground),Double(axis.x))
            }
            if saw.isReturning {
                let delta=ground-hero.origin
                let d=hypot(Double(delta.x),Double(delta.y/SpatialAxes.stretch))
                let approach=min(1,max(0,d-SawFlightPresentation.catchRadius)/max(1,saw.speed*duration))
                span=min(span,approach)
                at=dock+(point-dock)*Float(approach)
            }
        }
        let pose=FlyingSawPose(heading:shot.heading,dock:wrist,returning:saw.isReturning,left:slot == .armL,
                               age:age,time:clock,span:span,heavy:heavy,quiet:fx.quiet,
                               floor:Double(SpatialAxes.ground),docking:&blade.docking)
        var rigPose=LiveHeroMeshPresentation.Pose(torsoHeading:pose.heading,legsHeading:pose.heading,
                                               headHeading:pose.heading,stridePhase:0,strideWeight:0,recoil:0)
        rigPose.mixedSawAngle=pose.spin
        rigPose.sawBank=pose.bank
        let local:Float=shot.evolution == .relaySaw ? 9.5:[6.8,9.3,10.6,12.1][stage-1]
        let radius=local*hero.scale+(Float(shot.radius)*(heavy ? 1.25:1.5)-local*hero.scale)*Float(span)
        at.z=max(at.z,radius*0.84)
        blade.rig.lift=at.z
        fx.mesh.shadow(at,radius:radius*0.74)
        if blade.rig.render(model:name,pose:rigPose,at:SpatialAxes.screen(at),depth:0,scale:CGFloat(radius/local)) {
            blade.rig.emit(to:fx.mesh)
            if let tooth=blade.rig.socket3("flightTooth") {
                fx.mesh.beacon(tooth,radius:1.42,color:ink(0xFFD676,Float(span)))
            }
        }
    }

    private func swarms(_ world:BattleSnapshot,hero:LiveHeroMeshPresentation,fx:CombatLight) {
        for swarm in world.naniteSwarms {
            let tint=lightCode(swarm.evolution?.definition.colorHex ?? WeaponID.nanites.definition.colorHex)
            for i in 0..<swarm.count(reduceMotion:fx.quiet) {
                let p=swarm.particle(i,at:fx.time,groundScale:Double(SpatialAxes.ground),reduceMotion:fx.quiet)
                var local=SpatialAxes.point(p.location)
                local.y *= SpatialAxes.stretch
                local.z=max(2.4,local.z)
                var axis=SpatialAxes.point(p.tangent)
                axis.y *= SpatialAxes.stretch
                let center=hero.origin+local
                let projected=SpatialAxes.screen(local)
                let reveal=min(1,max(0,(hypot(Float(projected.x),Float(projected.y)-22)-10)/16))
                let r=Float(p.size)*0.48
                let d=axis.unit*r
                fx.mesh.tube(center-d,center+d*1.94,r,ink(tint,0.63*reveal,1.3),
                             end:0.1,sides:4,pass:.light,spin:Float(p.spin))
            }
        }
    }

    private func projectile(_ shot:ProjectileState,position p:XYZ,direction d:XYZ,age:Float,fx:CombatLight) {
        let angle=Float(shot.heading)
        let r=max(1.64,Float(shot.radius))
        let mesh=fx.mesh
        let color=shot.evolution?.definition.colorHex ?? shot.weapon?.definition.colorHex
        let tint=ink(color.map {lightCode($0)} ?? 0x37E7FF)
        let spin=fx.quiet ? 0:age*9
        switch shot.style {
        case .rocket:
            let size=min(4.4,max(2.42,r*0.68))
            let tail=p-d*size*1.52,cone=p+d*size
            let side=d.cross3(abs(d.z)>0.88 ? XYZ(0,1,0):up).unit
            let fin=d.cross3(side)
            mesh.shadow(p,radius:size,opacity:0.36)
            mesh.tube(tail,cone,size*0.89,ink(0x41586B),sides:6,edge:ink(0xCBDEEC,0.89))
            mesh.tube(cone,p+d*size*2.88,size*0.89,ink(0xFFB559,1,1.12),end:0.08,sides:6,edge:ink(0xFFE5AD))
            for n in [side,-side,fin,-fin] {
                mesh.triangle(tail+n*size*1.63,tail-d*size*0.24,tail+d*size*1.16,ink(0xC0DBED))
            }
            let delay=Float(WeaponProjectileStyle.rocketIgnitionDelay(for:shot.evolution))
            let throttle=max(0,min(1,(age-delay)/0.061))
            let reach=size*throttle*(fx.quiet ? 3.25:7.6+0.69*sin(spin*4.6))
            mesh.tube(tail,tail-d*reach,size*0.82,ink(0xFF7C27,0.93,1.6),end:0.05,sides:5,pass:.light)
            mesh.tube(tail,tail-d*reach*0.56,size*0.55,ink(0xFFF9B2,1,1.32),end:0.06,sides:5,pass:.light)
            mesh.beacon(tail,radius:size*0.78,color:ink(0xFF924F,throttle))
        case .grenade:
            let axis=(d*cos(spin)+up*sin(spin)).unit
            mesh.shadow(p,radius:r*0.91)
            mesh.tube(p-axis*r,p+axis*r,r*0.8,ink(0x374963),sides:6,edge:ink(0xD6E4EF))
            mesh.tube(p-axis*r*0.33,p+axis*r*0.33,r*0.88,tint.lit(1.29),sides:6)
            mesh.beacon(p+axis*r,radius:r*0.52,color:ink(0xFFAF4C))
        case .shell:
            let heavy=shot.evolution == .siegeSlug
            let hue=ink(heavy ? 0xFF7731:0xFFAC35)
            let reach=r*(heavy ? 1.98:1.39)
            mesh.tube(p-d*reach,p+d*r*0.54,r,ink(0xC99161),end:r*0.78,sides:6,edge:ink(0xFFE0A6))
            mesh.tube(p+d*r*0.54,p+d*reach,r*0.81,ink(0xFFF3C7,1,1.39),end:0.1,sides:6)
            mesh.tube(p-d*reach,p-d*reach*3,r*0.92,hue.alpha(0.65).lit(1.67),end:0.05,sides:5,pass:.light)
        case .tracer:
            fx.tracer(p,direction:d,reach:min(32,r*9)*min(1,age*41),radius:1.33,
                      color:ink(0xFF9E34),hot:ink(0xFFF7D6))
        case .thrown:
            mesh.gem(p,XYZ(r,r*0.81,r*1.15),ink(0x465678),angle:spin,edge:tint)
            mesh.tube(p,p-d*r*3,r*0.68,tint.alpha(0.51),end:0.08,sides:4,pass:.light)
        case .drone:
            mesh.box(p,XYZ(r,r*0.74,r*0.45),ink(0x344961),angle:angle,edge:ink(0xA8DCFF))
            mesh.beacon(p+d*r,radius:r*0.43,color:tint)
        case .triangle,.disc:
            // Compatibility for a returning volt projectile in an older save.
            let turn=fx.quiet ? 0:age*14
            let normal=XYZ(0.29*cos(turn),0.29*sin(turn),1).unit
            mesh.tube(p-normal,p+normal,r,ink(0x3D5A78),sides:6,edge:tint,spin:turn)
            mesh.ring(p+normal,r*0.68,tint.lit(1.5),width:1.21,start:turn,sides:6,normal:normal)
        case .reflect,.bolt,.none:
            let pulse=shot.evolution == .annihilator
            let glow=shot.style == .reflect ? ink(0x6CFFCD):tint
            if pulse {
                mesh.gem(p,XYZ(r,r,r*1.2),glow.lit(1.36),angle:spin,edge:ink(0xF9FFFF))
                mesh.ring(p,r*1.4,glow,width:1.16,start:spin,sides:7,normal:d)
            }
            fx.tracer(p,direction:d,reach:min(34,5.6*r)*min(1,age*21),
                      radius:min(4.4,r*0.83),color:glow,hot:ink(0xE2FCFF))
        }
    }

    private func hostile(_ shot:ProjectileState,position p:XYZ,direction d:XYZ,age:Float,fx:CombatLight) {
        let mesh=fx.mesh
        let r=max(2.63,Float(shot.radius))
        let a=fx.quiet ? Float(shot.heading):age*6.41
        let c:UInt32=shot.isSerpentVenom ? 0xB7F439:(shot.isVariantFrost ? 0x9CC8FF:0xFF3D56)
        let hot:UInt32=shot.isSerpentVenom ? 0xF5FF97:(shot.isVariantFrost ? 0xDAFBFF:0xFFB09C)
        let hue=ink(c)
        mesh.shadow(p,radius:r,opacity:0.48)
        if shot.reaperScythe != nil || shot.hostileVisual == .reaperScythe {
            let v=XYZ(0,0,r*0.18)
            for i in 0..<3 {
                let t=a+Float(i)*2.0944
                let h=SpatialAxes.north(t+0.65),n=SpatialAxes.north(t)
                let outer=p+h*r*1.34
                let center=p+n*r*0.65
                mesh.triangle(p+v,center,outer,ink(0xDA3460))
                mesh.triangle(p-v,outer,center,ink(0x782343))
                mesh.triangle(p+v,p-v,outer,ink(0xDA9899))
                mesh.line(center,outer,ink(0xFFE6C1,1,1.29),1.25)
            }
            mesh.beacon(p+v,radius:r*0.44,color:hue)
        } else if shot.hostileVisual == .needle {
            fx.tracer(p,direction:d,reach:r*4.8,radius:r*0.74,color:hue,hot:ink(0xFF9D8F))
        } else {
            // A dark solid rim keeps the projectile legible against lightning.
            // Short tails indicate its course even inside an orange volley.
            let shell=shot.hostileVisual == .coreShell || shot.hostileVisual == .lieutenantShell
            mesh.gem(p,XYZ(r*1.07,r,r*1.11),ink(0x401630),angle:a,edge:hue.lit(1.34))
            mesh.gem(p+SpatialAxes.eye*r*0.36,XYZ(repeating:r*0.86),hue.lit(1.12),angle:a)
            mesh.beacon(p+SpatialAxes.eye*r*0.89,radius:r*0.52,color:ink(hot))
            mesh.tube(p-d*r*0.3,p-d*r*(shell ? 3.3:2.4),r*0.73,hue.alpha(0.43).lit(1.24),
                      end:0.08,sides:5,pass:.light,caps:false)
            if shell {mesh.ring(p,r*1.14,ink(hot),width:0.81,start:a,sides:8,normal:d)}
        }
    }
}

extension SpatialOrdnance {
    private func actions(_ world:BattleSnapshot,hero:LiveHeroMeshPresentation,
                         events:[WeaponEffectState],chassis:[ChassisEffectState],fx:CombatLight) {
        let mesh=fx.mesh
        let live=WeaponVisualBudget.active(events,at:fx.time)
        previousSparks.removeAll(keepingCapacity:true)
        sources.removeAll(keepingCapacity:true)
        for e in live where e.kind == .beam && e.flameEmission != nil {
            let gun=Gun(slot:e.slot,port:e.mountPort)
            if let last=sources[gun],last.time>e.time {continue}
            sources[gun]=e
        }
        for event in live {
            let age=fx.time-event.time
            let t=Float(age/max(0.0001,event.duration))
            let alpha=max(0,min(1,(1-t)*1.51))
            let r=Float(event.radius)
            let hue=lightCode(event.evolution?.definition.colorHex ?? event.weapon.definition.colorHex)
            let color=ink(hue)
            let mounted=event.usesMountedOrigin || (event.kind == .beam && event.flameEmission != nil)
            let out=mounted ? barrel(event.slot,event.mountPort,on:hero):nil
            var p=out ?? SpatialAxes.floor(event.position,height:max(2,Float(event.altitude)/SpatialAxes.c))
            var q=SpatialAxes.floor(event.target,height:max(2,Float(event.targetAltitude)/SpatialAxes.c))
            if let id=event.impactProjectileID {
                if let corrected=liveSources[event.id] {
                    p=corrected
                } else if let flight=launches[id] {
                    p=SpatialAxes.floor(event.position,height:Float(event.altitude)/SpatialAxes.c)
                        + flight.offset(event.impactAge)
                }
                p.z=max(2,p.z)
                previousSparks[event.id]=p
            }
            if event.targetAltitude == 0 { q.z=event.kind == .arc ? 9:8 }
            let direction=(q-p).unit
            let heading=Float(event.heading)
            switch event.kind {
            case .shot,.triangleLaunch:
                guard fx.sees(p) else {continue}
                let width=max(1.48,min(6.23,r))
                let nozzle=direction.magnitude>0.1 ? direction:SpatialAxes.course(heading).unit
                let length=width*(1.71+1.6*alpha)
                let c=event.weapon == .beltgun || event.weapon == .cannon ? ink(0xFFAD36):color
                mesh.beacon(p,radius:width*(1.15-t*0.68),color:c.alpha(alpha))
                mesh.tube(p,p+nozzle*length,width*0.81,c.alpha(alpha).lit(1.34),end:0.03,sides:5,pass:.light)
                if event.weapon == .cannon && !fx.quiet {
                    mesh.burst(p,radius:10,phase:t,color:ink(0xFFB05E),count:4,seed:heading)
                }
            case .beam:
                if let flame=event.flameEmission {
                    let gun=Gun(slot:event.slot,port:event.mountPort)
                    guard sources[gun]?.id == event.id else {continue}
                    let elapsed=age-flame.emissionDelay
                    guard elapsed>=0 else {continue}
                    let ending=max(0,age-flame.interval)
                    let release=Float(max(0,1-ending/max(0.015,flame.lifetime)))
                    // A renewed stream inherits the pilot's nozzle, avoiding
                    // duplicate cones on the interval between damage ticks.
                    let reach=max(4,r*0.92)
                    let turning=Float(flame.angularVelocity*elapsed)
                    let v=(q-p).yaw(turning)
                    let pivot=p+v*(1-release)
                    let tag=flame.lane*7+(event.slot == .armL ? 3:1)
                    fx.flame(pivot,p+v,throat:2.24,reach:reach,opacity:release,seed:tag,pressed:event.evolution == .forgejet)
                } else if event.weapon == .cryo {
                    let hit=event.frostContact.map {SpatialAxes.floor($0,height:8)}
                    fx.frost(p,q,radius:r*0.91,opacity:alpha,seed:event.id%7)
                    if let hit {mesh.burst(hit,radius:14,phase:t,color:ink(0xA8F5FF),count:4)}
                } else if event.weapon == .flamer {
                    fx.flame(p,q,reach:r,opacity:alpha,seed:event.id%7)
                } else {
                    let width=min(6.75,max(1.19,r))
                    fx.impulse(p,q,radius:width,color:color,opacity:alpha)
                    if event.weapon == .rail && !fx.quiet {
                        let head=p+(q-p)*min(1,2.7*t)
                        mesh.ring(head,width*2.15,color.alpha(alpha),width:0.87,sides:9,normal:direction)
                    }
                }
            case .arc:
                fx.lightning(p,q,color:color,strength:alpha,seed:event.id,thickness:min(2.44,max(0.84,0.64*r)))
            case .impact,.expirySpark,.triangleCut,.triangleLatch:
                guard fx.sees(p) else {continue}
                let w=max(2.2,min(22,r))
                mesh.beacon(p,radius:max(0.61,w*0.54*alpha),color:color.alpha(alpha))
                if !fx.quiet && (!fx.crowded || event.kind == .impact) {
                    mesh.burst(p,radius:w,phase:t,color:color,count:fx.crowded ? 3:6,seed:heading)
                }
            case .blast:
                let rocket=event.weapon == .missiles
                let hot=rocket || event.weapon == .cannon || event.weapon == .grenadeLauncher
                p.z=max(p.z,min(13,r*0.19))
                fx.explosion(p,radius:r,age:t,hue:hot ? ink(0xFF8637):color,seed:event.id,
                             intensity:event.secondaryBurst ? 0.63:1,fireworks:rocket && !event.secondaryBurst)
            case .shield:
                shield(at:q,facing:heading,radius:min(33,max(13,r*0.5)),tint:color.alpha(alpha),fx:fx)
            case .warning,.guidance:
                let at=fx.deck.point(event.position)
                if event.position != event.target && (event.weapon == .rail || event.weapon == .shock) {
                    fx.deck.strip(at,fx.deck.point(event.target),r*2,r*2,edge:color.alpha(0.49),
                                  body:color.alpha(0.05),width:0.78,charge:t)
                } else {
                    fx.deck.arc(at,r,color:color.alpha(0.57),thickness:0.89)
                    fx.deck.arc(at,r*(1-t),color:color.alpha(0.41),thickness:0.67)
                }
                if let focus=event.focusRadius { fx.deck.arc(at,Float(focus),color:color.alpha(0.68)) }
            case .zone:
                let center=fx.deck.point(event.target)
                guard fx.sees(center,margin:r+38) else {continue}
                if event.weapon == .mines || event.armingDuration != nil {
                    let armed=age >= (event.armingDuration ?? 0)
                    let k=Float(min(1,age/max(0.02,min(0.27,event.armingDuration ?? 0.2))))
                    let start=SpatialAxes.floor(event.position,height:7)
                    let at=start+(center-start)*k+up*(sin(k * .pi)*17)
                    mine(at,armed:armed,tint:color,fx:fx)
                    fx.deck.arc(center,r,color:color.alpha(armed ? 0.29:0.15),thickness:0.54)
                } else {
                    field(center,radius:r,progress:t,weapon:event.weapon,tint:color,fx:fx)
                }
            case .swing:
                fx.deck.arc(fx.deck.point(event.position),max(3,r)*min(1,t*1.6),
                            color:color.alpha(alpha),thickness:1.75,start:heading-0.8,span:1.6)
            }
        }
        swap(&previousSparks,&liveSources)
        for evt in chassis {
            let t=Float((fx.time-evt.time)/max(0.0001,evt.duration))
            guard t>=0 && t<1 else {continue}
            let color=ink(lightCode(evt.colorHex)), k=min(1,(1-t)*1.6)
            let p=evt.emitter.flatMap {emitter($0,on:hero)} ?? SpatialAxes.floor(evt.position,height:6)
            let q=SpatialAxes.floor(evt.target,height:9)
            let base=fx.deck.point(evt.target == evt.position ? evt.position:evt.target)
            let r=Float(evt.radius)
            switch evt.kind {
            case .arc: fx.lightning(p,q,color:color,strength:k,seed:evt.id)
            case .beam:
                fx.impulse(p,q,radius:max(1.31,min(4.2,r)),color:color,opacity:k)
                mesh.beacon(p,radius:max(1.2,min(3,r)),color:color.alpha(k))
            case .shot,.triangleLaunch:
                mesh.beacon(p,radius:max(1.8,r*0.8),color:color.alpha(k))
            case .swing:
                fx.deck.arc(fx.deck.point(evt.position),r*min(1,t*1.5),color:color.alpha(k),
                            thickness:1.47,start:Float(evt.heading)-0.84,span:1.68)
            case .warning,.zone,.guidance:
                if evt.mechanic == .mineLayer {mine(base,armed:t>0.09,tint:color,fx:fx)}
                else if evt.mechanic == .cryoField {
                    field(base,radius:r,progress:t,weapon:.cryo,tint:color,fx:fx)
                } else {
                    fx.deck.arc(base,evt.mechanic == .radarPulse ? r*t:r,color:color.alpha(k*0.68),thickness:0.94)
                }
            case .shield: shield(at:q,facing:Float(evt.heading),radius:min(28,max(r,10)),tint:color.alpha(k),fx:fx)
            case .blast:
                fx.explosion(p,radius:r,age:t,hue:color,seed:evt.id)
            case .impact,.expirySpark,.triangleCut,.triangleLatch:
                if !fx.quiet {mesh.burst(p,radius:min(21,r),phase:t,color:color,count:6)}
                mesh.beacon(p,radius:min(4,r)*k,color:color.alpha(k))
            }
        }
        for aim in world.siegeAims {
            let a=fx.deck.point(aim.origin),b=fx.deck.point(aim.target)
            let d=b-a
            let hue=ink(0xFFCD84,aim.isLocked ? 0.82:0.51)
            mesh.line(a,a+d*Float(aim.progress),hue,0.83,bias:0.07)
            fx.deck.arc(b,7.3,color:hue)
        }
        if let target=world.skyguardTargetLock, let enemy=world.enemies.first(where:{$0.id==target.targetID}) {
            let p=fx.deck.point(enemy.position)
            for i in 0..<4 {
                fx.deck.arc(p,Float(enemy.radius)+6,color:ink(0xFFC368,0.89),thickness:1.33,
                            start:Float(i)*Float.pi/2+0.2,span:0.51)
            }
        }
    }

    private func mine(_ base:XYZ,armed:Bool,tint:LightInk,fx:CombatLight) {
        let c=armed ? tint.lit(1.2):ink(0x88A8D9,0.88)
        fx.mesh.shadow(base,radius:7)
        fx.mesh.tube(base,base+up*4.4,6.42,ink(0x354A65),end:4.7,sides:6,edge:ink(0xA3C4DB))
        fx.mesh.tube(base+up*4.36,base+up*5.45,3.54,c,end:3,sides:6)
        fx.mesh.beacon(base+up*5.61,radius:1.44,color:c.alpha(0.7))
    }

    private func field(_ p:XYZ,radius r:Float,progress t:Float,weapon:WeaponID,tint:LightInk,fx:CombatLight) {
        let k=min(1,4.6*(1-t))
        let mesh=fx.mesh
        let active=weapon == .shock || weapon == .magnet
        let radius=active ? r*min(1,t*1.5):r
        fx.deck.arc(p,radius,color:tint.alpha(k*(active ? 0.82:0.49)),thickness:active ? 1.56:0.84)
        if weapon == .gravity {
            let well=p+up*6
            mesh.gem(well,XYZ(8,9,7),ink(0x161834),angle:fx.now,edge:tint)
            for i in 0..<3 {
                let t=fx.now*2.6+Float(i)*2.09
                fx.deck.arc(p,r*0.68,color:tint.alpha(k*0.82),thickness:1.13,start:t,span:0.93)
                mesh.tube(p+SpatialAxes.course(t)*r*0.67,well,1.3,tint.alpha(k*0.56),end:0.08,sides:3,pass:.light)
            }
        } else if weapon == .cryo || weapon == .nanites {
            let count=fx.crowded ? 6:11
            for n in 0..<count {
                let a=Float(n)*2.39996
                let base=p+SpatialAxes.course(a)*(r*(0.39+0.52*abs(cos(3.82*a))))
                let h=2+5*abs(cos(fx.now*2.8+a))
                mesh.gem(base+up*0.69*h,XYZ(1.9,1.9,h),tint.alpha(0.53*k),angle:a,pass:.light)
            }
        }
    }

    private func shield(at p:XYZ,facing angle:Float,radius r:Float,tint:LightInk,fx:CombatLight) {
        let axis=SpatialAxes.north(angle),side=XYZ(-axis.y,axis.x,0)
        let h=up*r*0.68
        let mid=p+up*max(0,0.7*r-p.z)
        for sign:Float in [-1,1] {
            let w=side*(r*0.83*sign)
            let edge=mid+w-axis*4
            fx.mesh.quad(mid-h,mid+h,edge+h*0.68,edge-h*0.68,tint.alpha(0.17),.glass)
            for level:Float in [-1,1] {
                fx.mesh.tube(mid+h*level,edge+h*(0.68*level),0.73,tint.lit(1.36),sides:4,pass:.light)
            }
            fx.mesh.tube(edge-h*0.68,edge+h*0.68,0.82,tint,sides:4,pass:.light)
        }
    }
}

extension SpatialOrdnance {
    private func enemyWeapons(_ world:BattleSnapshot,enemies:LiveEnemyMeshPresentation,
                              hero:LiveHeroMeshPresentation,clock:Double,fx:CombatLight) {
        let mesh=fx.mesh
        for attack in world.telegraphs where attack.isActive {
            switch (attack.kind,attack.shape) {
            case let (.twinFlame,.fan(a,b,_,w)):
                let owner=world.enemies.first { $0.workshopBoss?.role == .twinLeader }
                let port=owner.flatMap { enemies.socket3(named:"muzzle",id:$0.id) }
                let start=port ?? SpatialAxes.floor(a,height:Float(WorkshopTwinWeapon.flame.muzzleHeight))
                fx.flame(start,SpatialAxes.floor(b,height:11),throat:4,reach:Float(w*0.49),opacity:0.91,boss:true)
            case let (.twinCryo,.lane(a,b,w)):
                let owner=world.enemies.first { $0.workshopBoss?.role == .twinPartner }
                let port=owner.flatMap { enemies.socket3(named:"muzzle",id:$0.id) }
                let start=port ?? SpatialAxes.floor(a,height:Float(WorkshopTwinWeapon.cryo.muzzleHeight))
                fx.frost(start,SpatialAxes.floor(b,height:12),radius:Float(w*0.42),opacity:0.86,seed:4,boss:true)
            case let (.coreRay,.lane(a,b,w)),let (.liveRail,.lane(a,b,w)):
                if world.hiveCoreSweep?.rays.contains(where:{$0.id==attack.id}) == true {continue}
                if world.orbitWardenBeam?.id == attack.id {continue}
                let p=SpatialAxes.floor(a,height:13),q=SpatialAxes.floor(b,height:13)
                fx.impulse(p,q,radius:min(7,Float(w*0.33)),color:ink(0xFF4158),opacity:0.83)
            case let (.acid,.circle(c,r)),let (.tunnelEaterAcid,.circle(c,r)),let (.variantAcid,.circle(c,r)):
                let p=fx.deck.point(c)
                guard fx.sees(p,margin:Float(r)+5),!fx.quiet else {continue}
                for n in 0..<(fx.crowded ? 2:5) {
                    let t=abs(fx.now*1.17+Float(n)*0.37).truncatingRemainder(dividingBy:1)
                    let axis=SpatialAxes.course(Float(n*8+attack.id%47))
                    let q=p+axis*(Float(r)*0.57)+up*(t*10)
                    mesh.gem(q,XYZ(1.7,1.7,2.4),ink(0xD5F753,(1-t)*0.64),angle:t,pass:.light)
                }
            default: break
            }
        }
        if let pulse=world.orbitWardenPulse, pulse.lensCharge>0 {
            let at=SpatialAxes.floor(pulse.portGround,height:Float(pulse.portHeight))
            mesh.beacon(at,radius:Float(3+4*pulse.lensCharge),color:ink(0xFF9B64,Float(pulse.lensCharge)))
        }
        if let beam=world.orbitWardenBeam {
            let p=SpatialAxes.floor(beam.origin,height:Float(beam.portHeight))
            let q=SpatialAxes.floor(beam.end,height:9)
            fx.impulse(p,q,radius:min(8,Float(beam.width*0.37)),color:ink(0xFF6644),opacity:0.91)
            mesh.beacon(p,radius:6,color:ink(0xFF632B))
        }
        if let sweep=world.hiveCoreSweep {
            for ray in sweep.rays {
                let p=enemies.socket3(named:"eye",id:sweep.ownerID) ?? SpatialAxes.floor(ray.origin,height:18)
                fx.impulse(p,SpatialAxes.floor(ray.end,height:11),radius:Float(max(2.4,sweep.opticalWidth*0.41)),
                           color:ink(0xFC366F),opacity:0.81)
            }
        }
        if let halo=world.hiveCoreShieldHalo {
            let at=SpatialAxes.floor(halo.center,height:13)
            for i in 0..<4 {
                fx.deck.arc(at,Float(halo.radius),color:ink(0xEF80EE,0.65),thickness:1.04,
                            start:Float(i)*Float.pi/2+fx.now,span:1.09)
            }
        }
        for link in world.coreShieldLinks {
            let a=SpatialAxes.floor(link.hostPosition,height:17)
            let b=SpatialAxes.floor(link.nodePosition,height:11)
            let hot=link.hitFlashRemaining>0
            let c=ink(hot ? 0xFFE9E9:0xFF689D)
            mesh.tube(a,b,hot ? 1.68:0.72,c.alpha(0.69),sides:5,pass:.light)
            mesh.beacon(b,radius:3.31,color:c)
        }
        if let net=world.hiveSpiderTether {
            let a=SpatialAxes.floor(net.anchor,height:3),b=hero.origin+up*17
            let v=b-a
            let wiggle=sin(Float(clock-net.attachedAt)*22)
            let dip=max(0,Float(net.slackRadius)-hypot(v.x,v.y/SpatialAxes.stretch))
            var x=a
            for i in 1...8 {
                let f=Float(i)/8
                var next=a+v*f
                next.z=max(0.81,next.z-sin(f * .pi)*min(15,dip*0.45))
                mesh.tube(x,next,0.93,ink(0xB4FF84,0.86,1.27),sides:5,pass:.light)
                if i%2==1 {
                    mesh.gem(next,XYZ(2,2,2.43),ink(0xA8E3B0,0.47+0.25*wiggle),pass:.light)
                }
                x=next
            }
            fx.deck.arc(fx.deck.point(net.anchor),Float(net.slackRadius),color:ink(0xB0F695,0.59))
        }
        if let well=world.hiveSerpentOutlet {
            let base=fx.deck.point(well.center)
            let r=Float(well.radius)
            fx.deck.arc(base,r,color:ink(0xDBFC72,0.77))
            fx.deck.arc(base,r*Float(1-well.progress),color:ink(0xC0FF6B,0.66))
            if well.isActive {mesh.beacon(base+up*2,radius:6,color:ink(0xCBFF68))}
        }
        if let drain=world.hiveSerpentDrainPulse {
            let t=Float((clock-drain.startedAt)/drain.trailDuration)
            if t>=0 && t<1 {
                let b=SpatialAxes.floor(drain.bossPosition,height:17)
                for trail in drain.trails.prefix(20) {
                    let a=SpatialAxes.floor(trail.origin,height:6)
                    let at=a+(b-a)*t+up*(12*sin(t * .pi))
                    fx.tracer(at,direction:b-a,reach:10,radius:2.2,color:ink(0xA7E559),hot:ink(0xE2FFB2))
                }
            }
        }
        if let cull=world.hiveBroodCullPulse {
            let t=Float((clock-cull.startedAt)/0.38)
            if t>=0 && t<1 {
                for hit in cull.impacts {
                    fx.explosion(SpatialAxes.floor(hit.position,height:7),radius:Float(hit.radius),
                                 age:t,hue:ink(0xC4FF84),seed:hit.id)
                }
            }
        }
        if !fx.quiet {
            for ghost in world.hiveReaperDashGhosts+world.orbitReaperDashGhosts {
                let at=SpatialAxes.floor(ghost.position,height:10)
                let d=SpatialAxes.course(Float(ghost.heading)).unit
                let side=d.cross3(up)*Float(ghost.radius*0.55)
                for wing in [side,-side] {
                    mesh.tube(at+wing,at+wing-d*19,2.35,ink(0xFF5072,0.34),end:0.03,sides:4,pass:.light)
                }
            }
        }
    }

    private func feedback(_ world:BattleSnapshot,hero:LiveHeroMeshPresentation,clock:Double,fx:CombatLight) {
        let mesh=fx.mesh
        for e in world.visualEvents {
            let p=SpatialAxes.floor(e.position,height:max(3,Float(e.altitude)/SpatialAxes.c))
            let r=max(6,Float(e.radius))
            let age=Float(fx.time-e.time)
            guard age>=0 && age<0.7 && fx.sees(p,margin:r+47) else { continue }
            switch e.kind {
            case .playerHit:
                mesh.burst(hero.origin+up*21,radius:23,phase:age/0.21,color:ink(0xFF694C),seed:Float(e.heading))
            case .enemyBreak:
                fx.explosion(p+up*5,radius:min(44,r*1.36),age:age/0.29,hue:ink(0xFF793D),seed:e.id)
            case .bossBreak,.hiveCoreNodeBreak:
                fx.explosion(p+up*11,radius:r*1.25,age:age/0.63,hue:ink(0xFF944B),seed:e.id,fireworks:true)
            case .matriarchLand,.dockkeeperShutterClose,.tunnelEaterLunge:
                let t=age/0.41
                fx.deck.arc(fx.deck.point(e.position),r*(0.62+0.61*t),
                            color:ink(0xFFA878,1-t),thickness:1.48)
                if !fx.quiet {mesh.burst(p,radius:r,phase:t,color:ink(0xFFB271),count:11)}
            case .reaperDash,.reaperSwing:
                let t=age/0.31
                mesh.ring(p+up*9,r,ink(0xFF605D,1-t,1.3),width:2.64,squash:1.39,
                          start:Float(e.heading)-0.97+t*0.7,span:1.46,sides:16)
            case .hiveSpiderTetherAttached,.hiveSpiderTetherBroken:
                mesh.burst(p,radius:r,phase:age/0.27,color:ink(0xB3FF76))
            case .wardenPulseCharge,.wardenPulseFire,.hiveBayOpened,.hiveBayLaunch,.rustHiveBayDeparture,
                 .matriarchTakeoff,.dockkeeperShutterCharge:
                if !fx.quiet { mesh.burst(p,radius:min(33,r),phase:age/0.33,color:ink(0xFFBD78),count:7) }
            }
        }
        for event in world.prototypeOverdriveEffects {
            let t=Float((fx.time-event.time)/max(0.001,event.duration))
            guard t>=0,t<1 else {continue}
            let p=SpatialAxes.floor(event.position,height:12),q=SpatialAxes.floor(event.target,height:9)
            let r=Float(event.radius)
            let c=ink(lightCode(event.colorHex))
            switch event.kind {
            case .lightning:fx.lightning(p,q,color:c,strength:1-t,seed:event.id,thickness:1.61)
            case .fire: fx.flame(p,q,reach:r,opacity:1-t,seed:event.id)
            case .wave: fx.deck.arc(fx.deck.point(event.position),r*t,color:c.alpha(1-t),thickness:1.9)
            case .impact: fx.explosion(p,radius:r,age:t,hue:c,seed:event.id)
            case .timeDial:
                let base=fx.deck.point(event.position)
                let alt=ink(event.secondaryColorHex.map {lightCode($0)} ?? 0xE6F7FF)
                fx.deck.arc(base,r,color:c.alpha(1-t))
                for i in 0..<12 {
                    let v=SpatialAxes.course(Float(i)*Float.pi/6)
                    mesh.tube(base+v*r*0.88,base+v*r,0.91,alt.alpha(1-t),sides:4,pass:.light)
                }
            }
        }
        for link in world.weaponLinkPulses {
            let t=Float((fx.time-link.time)/max(0.001,link.duration))
            let color=link.link?.colorHex ?? link.technique?.colorHex ?? "BDEFFF"
            if t>=0,t<1 {
                mesh.burst(SpatialAxes.floor(link.position,height:6),radius:18,phase:t,
                           color:ink(lightCode(color)),count:6,seed:Float(link.id%37))
            }
        }
        for e in world.statusReactions {
            let t=Float((fx.time-e.impactTime)/max(0.001,e.duration))
            guard t>=0,t<1 else {continue}
            let p=SpatialAxes.floor(e.origin,height:9)
            let c=ink(lightCode(e.reaction.colorHex))
            if let pool=e.poolRadius {fx.deck.arc(fx.deck.point(e.origin),Float(pool),color:c.alpha(1-t))}
            switch e.reaction {
            case .plasma,.short,.superconductor:
                for hit in e.targetPoints.prefix(fx.crowded ? 4:8) {
                    fx.lightning(p,SpatialAxes.floor(hit,height:9),color:c,strength:1-t,seed:e.id)
                }
            case .thermite,.thermo,.brittle:
                fx.explosion(p,radius:Float(e.radius),age:t,hue:c,seed:e.id,intensity:0.74)
            }
        }
        for item in world.editionEvents {
            let t=Float((fx.time-item.visualTime)/0.38)
            if t>=0 && t<1 {mesh.burst(SpatialAxes.floor(item.position,height:13),radius:26,phase:t,color:ink(0xFFCA72))}
        }
    }
}

extension SpatialOrdnance {
    func feature(hero:LiveHeroMeshPresentation,at position:CGPoint,snapshot:BattleSnapshot,
                 time:Double,clock:Double,split:PhaseBlinkSplit?,progress:Double,quiet:Bool,
                 fitting:WeaponFitting?,installation:ChassisAssembly?,installationTime:Double?,
                 demonstration:EvolutionPose?,to mesh:SpatialMesh) {
        let fx=CombatLight(mesh:mesh,time:time,quiet:quiet,crowded:false,viewport:.infinite)
        let at=SpatialAxes.at(position)
        let scale=max(0.69,hero.scale)
        let c=ink(snapshot.isOverdriven ? 0xFFA769:0x57DBFF)
        let radius:Float=20*scale
        let casting=at+up*max(0,hero.origin.z)
        mesh.shadow(casting,radius:radius,opacity:0.87)
        mesh.disc(at+up*0.13,radius*1.67,radius*2.15,c.alpha(0.055),sides:22,pass:.light)
        footsteps.removeAll { time-$0.time > 0.39 || time<$0.time }
        if !quiet && fitting == nil && installation == nil {
            for foot in footsteps {
                let t=Float((time-foot.time)/0.39)
                let p=SpatialAxes.at(foot.point)+up*0.19
                fx.deck.arc(p,3+6*t,color:c.alpha(0.34*(1-t)),thickness:0.54)
            }
            let left = hero.socket3("jL") ?? hero.socket3("socket_shL")
            let right = hero.socket3("jR") ?? hero.socket3("socket_shR")
            if let left, let right {
                let active = split != nil || snapshot.isDashPoseActive || snapshot.spiderLeap != nil
                driveTrail.sample(at: at, left: left, right: right, time: time, active: active,
                                  color: c, to: mesh)
            } else {
                driveTrail.clear()
            }
            if let split {
                let origin = SpatialAxes.floor(split.origin)
                let t = min(1, max(0, Float(progress / PhaseBlinkSplit.duration)))
                // Keep the third trace low and confined to the completed
                // distance, even if a beacon cuts the movement short.
                let dest = split.isThrust ? at : SpatialAxes.floor(split.pose(for: .core, elapsed: progress).position)
                let tail = origin + (dest - origin) * max(0, 2.1 * t - 1.11)
                if (dest - tail).magnitude > 1.2 {
                    mesh.tube(tail + up * 2, dest + up * 6, 0.12, c.alpha(0.58 * (1-t)).lit(1.43),
                              end: 1.58, sides: 5, pass: .light)
                    mesh.burst(origin, radius: 19, phase: t, color: c.alpha(0.74), count: 6, upward: 0.22)
                }
            }
            // Blink leaves a few hollow silhouettes, a leap only the jets.
            // These samples are born on the visual clock, which can run
            // ahead of gameplay after a transformation.
            for item in snapshot.dashAfterimages.suffix(3) where item.kind == .phaseBlink {
                let age = Float((time - item.startedAt) / max(0.001, item.duration))
                guard age >= 0, age < 1 else { continue }
                let base = SpatialAxes.floor(item.position)
                let alpha = Float(item.opacity) * (1-age)
                for edge in hero.shape.edges where edge.start.w > 0.67 && edge.color.w > 0.68 {
                    let a = edge.a * hero.scale
                    let b = edge.b * hero.scale
                    guard (b-a).magnitude > 4 else { continue }
                    mesh.line(base + a, base + b, c.alpha(0.42 * alpha), 0.56)
                }
            }
        } else {
            driveTrail.clear()
        }
        if let fitting {startup(fitting,hero:hero,fx:fx)}
        if let stage=installation {
            let time=installationTime ?? stage.elapsed
            let t=Float((time-stage.commitTime)/(stage.compact ? 0.16:0.38))
            if t>=0 && t<1 {
                let keys:[String] = switch stage.kind {
                case .form: ["part_core","part_legs","part_head","socket_armL","socket_armR"]
                case .module(.head): ["part_head"]
                case .module(.back): ["part_back"]
                case .module(.core): ["part_core","reactor"]
                case .module(.arms): ["socket_armL","socket_armR"]
                case .module(.legs): ["part_legs"]
                }
                for name in keys {
                    guard let anchor=hero.socket3(name) else {continue}
                    mesh.beacon(anchor,radius:3.76*scale,color:c.alpha((1-t)*0.63))
                    if !quiet {mesh.burst(anchor,radius:14*scale,phase:t,color:c,count:6,upward:0.24)}
                }
                fx.deck.arc(at+up*0.23,radius*(1.12+t),color:c.alpha((1-t)*0.62),thickness:1.13)
            }
        }
        if let move=demonstration {
            let p=SpatialAxes.floor(move.origin,height:0.32),q=SpatialAxes.floor(move.target,height:9)
            let k=min(1,max(0,Float(move.strength)))
            let glow=c.alpha(k)
            switch move.move {
            case .lancet:
                let muzzle=emitter("lancet",on:hero) ?? hero.origin+up*24
                fx.impulse(muzzle,q,radius:3.16,color:c,opacity:k)
            case .carousel,.fort,.lighthouse:
                let span=Float(move.move == .fort ? 1:0.47)*Float.pi
                for i in 0...1 {
                    fx.deck.arc(p,42*scale,color:glow,thickness:1.54,
                                start:Float(move.heading)+Float(i)*Float.pi,span:span)
                }
            case .interceptor:
                mesh.tube(p+up*8,q,0.15,glow,end:2.1,sides:5,pass:.light)
            case .serpent:
                var a=p
                for segment in move.tailTrail {
                    let b=SpatialAxes.floor(segment,height:3)
                    mesh.tube(a,b,0.95,ink(0x9DE591,k*0.61),sides:5,pass:.light)
                    a=b
                }
            case .trapper:
                if let web=move.web {
                    let a=SpatialAxes.floor(web.start,height:1),b=SpatialAxes.floor(web.end,height:1)
                    fx.deck.strip(a,b,Float(web.radius)*2,Float(web.radius)*2,edge:glow,body:glow.alpha(0.12),round:true)
                }
            }
            for hit in move.marks {
                mesh.beacon(SpatialAxes.floor(hit,height:7),radius:3,color:glow)
            }
        }
    }

    func startup(_ stage:WeaponFitting,hero:LiveHeroMeshPresentation,fx:CombatLight) {
        guard !stage.quiet else {return}
        let slot=stage.mount.slot
        let mesh=fx.mesh
        let hue=lightCode(stage.mount.evolution?.definition.colorHex ?? stage.mount.weapon.definition.colorHex)
        let color=ink(hue)
        let root=hero.socket3("socket_"+slot.rawValue) ?? hero.origin+up*24
        let at=hero.socket3(slot.rawValue) ?? root
        let v=at-root
        let axis=v.magnitude>0.01 ? v.unit:XYZ(0,-1,0)
        let k=Float(stage.guideOpacity)
        if k>0.001,stage.replacesPayload {
            let tip=hero.socket3("slot_"+slot.rawValue) ?? at
            if (tip-root).magnitude>1.8 {
                mesh.tube(root,tip,0.22,ink(0xA8E5FF,0.61*k),sides:5,pass:.light)
                mesh.ring(root,3.8,ink(0x9BEFFF,0.7*k),width:0.47,sides:8,normal:axis)
            }
        }
        let lock=Float((stage.progress-0.516)/0.126)
        if lock>0 && lock<1 {
            mesh.burst(root,radius:10,phase:lock,color:ink(0xE2F8FF),count:7,upward:0.15)
        }
        for item in stage.wakeSequence {
            guard let pulse=stage.wake(at:item),let tip=hero.socket3(item.rawValue) else { continue }
            let brightness=Float(pulse.brightness)
            mesh.beacon(tip,radius:1.76,color:color.alpha(brightness))
        }
        guard let test=stage.startup else {return}
        let phase=Float(test.progress),power=Float(test.brightness),size=Float(test.scale)
        let r=max(0.81,size*hero.scale)
        let extent=at+axis*(r*(4+9*power))
        switch test.signature {
        case .arc:
            fx.lightning(root,at,color:color,strength:power,seed:7,thickness:0.73,fork:false)
        case .fire:
            fx.flame(at,extent,throat:r*1.3,reach:r*2.52,opacity:power)
        case .ice:
            fx.frost(at,extent,radius:1.27*r,opacity:power,seed:17)
        case .recoil,.plasma:
            mesh.tube(at,extent,1.34*r,color.alpha(power).lit(1.6),end:0.03,sides:6,pass:.light)
        case .salvo:
            for i in 0..<4 {
                if let tip=hero.socket3(slot.rawValue+"Nose"+String(i)) {
                    mesh.beacon(tip,radius:1.23*r,color:ink(0xFFAD5C,power))
                }
            }
        case .field,.cutter:
            mesh.ring(at,5*r,color.alpha(power),width:0.71,start:Float(test.rotation),
                      span:1.37*Float.pi,sides:17,normal:axis)
        case .swarm:
            mesh.burst(at,radius:7*r,phase:phase,color:color,count:6)
        }
        mesh.beacon(at,radius:r*1.76,color:color.alpha(power))
    }
}
