import Foundation
import IskraCore
import SpriteKit
import UIKit

@MainActor
final class WorkshopBossModel: SKNode {
    private typealias Block = WorkshopBossMesh.Block
    private typealias Finish = WorkshopBossMesh.Finish

    private typealias V = SIMD3<Double>

    private struct Pose: Equatable {
        let gait: DuelStride.Pose
        let action: DuelWeaponAction
        let detached: Bool
        let reflection: ArmorLight
        let stroke: CGFloat

        var opening: Double { gait.opening }
    }

    private struct DetachedArmPose: Equatable {
        let heading: Double
        let stroke: CGFloat
        let drive: BreakerDrive
        let light: ArmorLight
        let quiet: Bool
    }

    @MainActor private final class Plume: SKNode {
        let light = SKSpriteNode(texture:DetonationArt.bloom)
        let flame = SKShapeNode()
        let core = SKShapeNode()

        override init() {
            super.init()
            light.color = .iskra(0xFF5C26)
            light.blendMode = .add
            light.colorBlendFactor = 1
            addChild(light)
            for jet in [flame,core] {
                jet.lineWidth = 0
                jet.blendMode = .add
                addChild(jet)
            }
            core.zPosition = 0.0002
            flame.zPosition = 0.0001
            flame.fillColor = .iskra(0xFA5021)
            core.fillColor = .iskra(0xFFFFB8)
            name = "breaker-punch-jet"
        }
        required init?(coder: NSCoder) { nil }

        func apply(_ arm: WorkshopBossPartPresentation, offset: CGPoint, scale: CGFloat, quiet: Bool) {
            let burner = arm.drive
            let energy = CGFloat(burner.exhaust)
            isHidden = energy <= 0.001
            guard !isHidden else { return }
            let x = -CGFloat(cos(arm.heading)), y = -CGFloat(sin(arm.heading))
            let stagger: CGFloat = quiet ? 0.57 : 0.5+0.5*sin(arm.drive.progress*34)
            // Back cap of the folded motor is at -3.6 - 22.4.
            position = CGPoint(x:offset.x+26*x,y:offset.y+26*y*scale)
            let reach = (quiet ? 17:26+10*stagger)*energy
            let breadth = 4.5*energy
            func point(_ q: CGFloat, _ side: CGFloat) -> CGPoint {
                CGPoint(x:q*reach*x-y*breadth*side,y:(q*reach*y+x*breadth*side)*scale)
            }
            func tail(_ w: CGFloat, _ t: CGFloat) -> CGPath {
                let p = CGMutablePath()
                p.move(to:point(-0.15,-w))
                p.addLine(to:point(0.18*t,-1.34*w))
                p.addLine(to:point(t,0))
                p.addLine(to:point(0.35*t,0.83*w))
                p.addLine(to:point(-0.15,w))
                p.closeSubpath()
                return p
            }
            flame.path = tail(1.34,1)
            core.path = tail(0.82,0.75)
            light.position = point(0.18,0)
            light.size = CGSize(width:reach*2.7,height:reach*1.6)
            light.zRotation = atan2(y*scale,x)
            light.alpha = 0.78*energy
            alpha = energy
        }
    }


    private let role: WorkshopBossRole
    private let groundScale: CGFloat
    private let body: WorkshopBossMesh
    private var jets = [Int:Plume]()
    private var strikes = [Int:DetonationArt]()
    private var arms: [Int: WorkshopBossMesh] = [:]
    private var armPoses: [Int: DetachedArmPose] = [:]
    private var armShadows: [Int: SKShapeNode] = [:]
    private var drive = DuelStride()
    private var impact = ArmorImpact()
    private var lastPose: Pose?

    init(role: WorkshopBossRole, groundScale: CGFloat) {
        self.role = role
        self.groundScale = groundScale
        body = WorkshopBossMesh(groundScale: groundScale, twin: role != .breaker)
        super.init()
        switch role {
        case .twinLeader: name = "workshop-boss-twin-leader"
        case .twinPartner: name = "workshop-boss-twin-partner"
        case .breaker: name = "workshop-boss-breaker"
        }
        addChild(body)
    }

    required init?(coder: NSCoder) { nil }

    func wreckPieces() -> [BossWreckPiece] {
        guard !isHidden else { return [] }
        var pieces = body.wreckPieces(origin: position, depth: zPosition, alpha: alpha, limit: 24)
        for side in arms.keys.sorted() {
            guard let arm = arms[side], !arm.isHidden else { continue }
            pieces += arm.wreckPieces(origin: position, depth: zPosition, alpha: alpha, limit: 1)
        }
        return pieces
    }

    func apply(heading: Double, pose: WorkshopBossPresentation, vulnerable: Bool, reduceMotion: Bool,
               pilot: CGPoint, stroke: CGFloat, time: Double, health: Double, maximum: Double, light: ArmorLight, bearing: Vector2,
               depth: (CGPoint) -> CGFloat) {
        let progress = min(1, max(0, pose.progress))
        let wide = role == .breaker
        let gait = drive.sample(at:time, position:Vector2(x:position.x,y:position.y/groundScale),
                                heading:heading,stage:pose.stage,progress:progress,
                                exposed:vulnerable,wide:wide,quiet:reduceMotion)
        let reflection = impact.sample(light:light,at:time,health:health,maximum:maximum,
                                       towardsPilot:bearing,quiet:reduceMotion)
        let action = DuelWeaponAction(weapon:role == .twinPartner ? .cryo:.flame,
                                      stage:pose.stage,progress:progress,vent:pose.residualHeat,
                                      reduceMotion:reduceMotion)
        let current = Pose(gait:gait,action:action,detached:!pose.parts.isEmpty,reflection:reflection,stroke:stroke)
        if current != lastPose {
            let blocks = wide ? Self.breaker(current) : Self.twin(current, leader:role == .twinLeader)
            body.draw(blocks,heading:gait.heading,stroke:stroke,light:reflection,heat:action.heat)
            lastPose = current
        }
        for shadow in armShadows.values { shadow.isHidden = true }
        for arm in arms.values { arm.isHidden = true }
        for jet in jets.values { jet.isHidden = true }
        for strike in strikes.values { strike.isHidden = true }
        for part in pose.parts {
            let mesh: WorkshopBossMesh
            if let cached = arms[part.side] {
                mesh = cached
            } else {
                mesh = WorkshopBossMesh(groundScale: groundScale, arm:true)
                mesh.name = "workshop-breaker-arm-\(part.side)"
                arms[part.side] = mesh
                addChild(mesh)
            }
            let ground = CGPoint(x: part.position.x, y: CGFloat(part.position.y) * groundScale)
            let local = CGPoint(x: ground.x - position.x, y: ground.y - position.y)
            mesh.position = CGPoint(x: local.x, y: local.y + CGFloat(part.height * 0.9))
            // Keep the arm's relative face order at its socket and transition to
            // its own ground depth once it has visibly cleared the rest of the rig.
            let socket = CGFloat(Double(part.side) * 36)
            let seat = CGPoint(x: socket * sin(heading), y: -socket * cos(heading) * groundScale)
            let clearance = min(1, hypot(local.x - seat.x, local.y - seat.y) / 16)
            let localDepth = (-local.y / groundScale * 0.68 + CGFloat(part.height) * 0.74) * 0.000002
            mesh.zPosition = localDepth + (depth(ground) - zPosition - localDepth) * clearance
            let head = CGPoint(x:pilot.x-position.x, y:pilot.y-position.y+29)
            if hypot(mesh.position.x-head.x,mesh.position.y-head.y) < 38 {
                // A fist crossing the pilot keeps its ground hit, but the
                // visor must not disappear behind the returning engine.
                mesh.zPosition = min(mesh.zPosition,depth(pilot)-zPosition-0.017)
            }
            mesh.isHidden = false
            if let strike = part.drive.contact {
                let flash = strikes[part.side] ?? DetonationArt()
                if strikes[part.side] == nil {
                    strikes[part.side] = flash
                    flash.zPosition = -0.78
                    addChild(flash)
                }
                let center = CGPoint(x:strike.position.x-position.x,
                                     y:strike.position.y*groundScale-position.y)
                flash.isHidden = false
                flash.sample(.shell,at:center,radius:25,floor:groundScale,life:CGFloat(strike.fraction),
                             seed:81+part.side*8,angle:part.heading,quiet:reduceMotion,
                             crowded:true,exposure:0.87,wave:false)
            }
            let armPose = DetachedArmPose(heading:part.heading,stroke:stroke,drive:part.drive,
                                          light:reflection,quiet:reduceMotion)
            if armPoses[part.side] != armPose {
                mesh.draw(Self.breakerArm(side:Double(part.side),drive:part.drive,quiet:reduceMotion),
                          heading:part.heading,stroke:stroke,light:reflection,heat:part.drive.charge)
                armPoses[part.side] = armPose
            }
            if part.drive.exhaust > 0 {
                let jet = jets[part.side] ?? Plume()
                if jets[part.side] == nil {
                    jets[part.side] = jet
                    // Off the floor, below the pilots and both gauntlets.
                    jet.zPosition = -0.75
                    addChild(jet)
                }
                jet.apply(part,offset:mesh.position,scale:groundScale,quiet:reduceMotion)
            }
            drawArmShadow(side: part.side, at: local, groundDepth: depth(ground))
        }
    }

    private func drawArmShadow(side: Int, at position: CGPoint, groundDepth: CGFloat) {
        let shadow: SKShapeNode
        if let cached = armShadows[side] {
            shadow = cached
        } else {
            shadow = SKShapeNode(ellipseOf: CGSize(width: 26, height: 11))
            shadow.fillColor = UIColor.black.withAlphaComponent(0.45)
            shadow.lineWidth = 0
            armShadows[side] = shadow
            addChild(shadow)
        }
        shadow.position = position
        shadow.zPosition = groundDepth - zPosition - 0.0007
        shadow.isHidden = false
    }

    private static func plate(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>, _ z: ClosedRange<Double>,
                              _ finish: Finish, bevel: Double = 3, taper: Double = 0) -> Block {
        Block(across: x, forward: y, height: z, bevel: bevel, finish: finish, taper: taper)
    }

    private static func feet(wide: Bool, pose: Pose) -> [Block] {
        let spread = wide ? 17.5 : 11.6
        let toe = wide ? 10.5 : 7.6
        let shin = wide ? 20.0 : 17.2
        var feet = [Block]()
        for side in [-1.0,1.0] {
            let foot = pose.gait.foot(side)
            let x = side*spread
            let bias = wide ? 0 : side * (pose.action.preload*4.4 + pose.action.tilt*2.7)
            let boot = V(x + foot.x,bias + foot.y,foot.z)
            let joint = V(x + foot.x*0.43,4 + boot.y*0.38 + foot.z*0.85,shin + foot.z*0.30)
            let h = V(x*0.84,0,shin+6)
            let ankle = boot + V(0,-1.2,4.2)
            let tilt = -0.095*foot.z*pose.gait.step*side
            feet.append(plate(-toe...toe,-9...14,0...6,.graphite,bevel:3.2,taper:0.65)
                .hinge(pitch:tilt,travel:boot))
            feet.append(plate((-toe+0.4)...(toe-0.4),1...15.5,2.1...8.1,.steel,bevel:2.6,taper:1)
                .hinge(pitch:tilt,travel:boot))
            feet.append(link(ankle,joint,radius:wide ? 6.7:4.7,finish:.joint))
            let guardWidth = toe-1.6
            feet.append(plate(-guardWidth...guardWidth,0...8,(-shin*0.62)...2.0,.graphite,bevel:2.6,
                              taper:1.0).hinge(pitch:atan2(ankle.y-joint.y,joint.z-ankle.z),
                                                bank:atan2(joint.x-ankle.x,joint.z-ankle.z),travel:joint))
            feet.append(link(joint,h,radius:wide ? 6.9:4.9,finish:.joint))
        }
        return feet
    }

    private static func link(_ a: V, _ b: V, radius: Double, finish: Finish) -> Block {
        let delta = b-a
        let length = max(0.5,sqrt(delta.x*delta.x + delta.y*delta.y + delta.z*delta.z))
        return plate(-radius...radius,-radius...radius,-2...(length+2),finish,bevel:radius*0.52)
            .hinge(pitch:asin(min(1,max(-1,-delta.y/length))),bank:atan2(delta.x,delta.z),travel:a)
    }

    private static func twin(_ pose: Pose, leader: Bool) -> [Block] {
        let weapon: WorkshopTwinWeapon = leader ? .flame : .cryo
        let armor: Finish = leader ? .ochre : .slate
        let optic: Finish = leader ? .amberLens : .mintLens
        let action = pose.action
        let step = pose.gait.step
        let idle = pose.gait.idle
        let twist = 0.116*step + (leader ? -1.0:1.0)*(0.082*action.preload-0.11*action.recoil)
        let level = -0.37*abs(pose.gait.lift) + 0.88*idle - 1.9*action.pressure
        let recoil = -action.recoil*3 - pose.reflection.pitch*75
        let lean = action.tilt * (leader ? 4.6 : 3.6) + recoil
        let chest = leader ? 21.3 : 18.5
        let helmet = leader ? 13.2 : 11.0
        let root = V(0,0,26)
        let weight = V(step*2.1,lean,level)
        let pitch = -action.tilt*0.066 - step*0.046 + pose.reflection.pitch*0.73
        let bank = -step*0.077
        func carried(_ block: Block) -> Block {
            block.hinge(at:root,pitch:pitch,bank:bank,yaw:twist,travel:weight)
        }
        var pieces = feet(wide:false,pose:pose)
        pieces.append(plate(-14...14,-8...9,17...24.5,.graphite,bevel:3.5,taper:1.3))
        pieces.append(link(V(0,0,20),V(weight.x,lean*0.8,31+level),radius:7.6,finish:.joint))

        // Narrow waist, offset waist bearing and one tapered chest block.
        pieces.append(carried(plate(-chest...chest,-13...12,27...49,.graphite,bevel:4.2,taper:2.6)
            .hinge(at:V(0,0,38),pitch:.pi)))
        pieces.append(carried(plate(-7...7,-8...8,47...55,.joint,bevel:2.3)))
        let open = pose.opening
        pieces.append(carried(.collar(center:V(0,11.4,38),radius:9.1,length:5.8,sides:8,angle:0,
                                      finish:.joint,taper:1.0)))
        pieces.append(carried(.collar(center:V(0,16.9,38),radius:6.5,length:1.3,sides:8,angle:open*0.97,
                                      finish:open > 0.15 ? .exposed : .steel,taper:0.1)))
        // The burner has a broad recessed slit. The narrow ice optic is
        // protected by a pair of tall split cheeks.
        let z = leader ? 60.5 : 62.0
        let headRoot = V(0,0,z)
        func head(_ block: Block) -> Block {
            carried(block.hinge(at:headRoot,pitch:0.11*action.preload-0.04*idle,
                                yaw:-twist+0.072*idle*(1-action.pressure),
                                travel:V(0,1.7*action.preload,-action.pressure+0.46*idle)))
        }
        pieces.append(head(plate(-helmet...helmet,-11...11,(z-8.5)...(z+9.4),.graphite,
                                 bevel:3.6,taper:leader ? 2.4:3.2)))
        pieces.append(head(plate((-helmet+0.9)...(helmet-0.9),7...12.5,(z-5.8)...(z+3.1),.joint,bevel:1.3)))
        if leader {
            pieces.append(head(plate(-10.6...10.6,11.6...13.3,(z-3.1)...(z+1.6),optic,bevel:0.8)))
        } else {
            pieces.append(head(.collar(center:V(0,12.3,z-1.6),radius:4.6,length:1.5,sides:6,
                                       angle:0,finish:optic,taper:0.2)))
            for side in [-1.0,1.0] {
                pieces.append(head(plate(-2...2,-9.6...7.0,-6.8...10.0,.slate,bevel:1.4,taper:0.7)
                    .hinge(pitch:0.26,bank:side*0.13,travel:V(side*10.4,0,z))))
            }
        }

        for side in [-1.0,1.0] {
            // The two doors rotate outward about different pins, uncovering
            // the driven shaft only for the actual vulnerability window.
            let half = leader ? 8.5 : 7.1
            let center = side*(half+2.6)
            let gate = plate(-half...half,-3.6...4.1,-9...10.4,armor,bevel:2.8,taper:1.15)
                .hinge(bank:side*(0.29+0.20*open),yaw:-side*open*0.5,
                       travel:V(center+side*7.7*open,15.2,39.7+1.6*open))
            pieces.append(carried(gate))
            let tool = side*weapon.muzzleAcross > 0
            let x = tool ? weapon.muzzleAcross : side*(chest+5.9)
            let shoulder = V(x+weight.x,lean*0.42+x*twist,44+level-x*bank)
            let elbow: V
            if tool {
                elbow = V(x,1+action.slide,weapon.muzzleHeight)
            } else {
                elbow = V(x+side*2.2,lean*0.52-6.2*action.preload+side*step*6,28+level)
            }
            pieces.append(link(shoulder,elbow,radius:5.1,finish:.graphite))
            pieces.append(plate(-8...8,-8...7,-7...6,.joint,bevel:4).hinge(travel:shoulder))
            let cap = leader ? 11.3 : 9.3
            let width = tool ? cap : cap-1.1
            let roll = side*(leader ? -0.18:0.14) - side*action.pressure*0.22
            pieces.append(plate(-width...width,-12.4...10.5,-1.8...10.4,armor,bevel:3.4,taper:3.3)
                .hinge(pitch:action.preload*0.12-0.05,bank:roll,travel:shoulder))
            if tool {
                pieces += weaponPieces(weapon,action:action)
            } else {
                let bearing = -0.26 - action.preload*0.74 - idle*0.10
                let wrist = V(x+side*1.1,elbow.y+16*cos(bearing),elbow.z+16*sin(bearing))
                pieces.append(plate(-6.6...6.6,-6.2...6.2,-4.7...5.7,.joint,bevel:3.4).hinge(travel:elbow))
                pieces.append(plate(-6.5...6.5,1.3...14.6,-5.7...5.2,.steel,bevel:2.7,taper:0.9)
                    .hinge(pitch:bearing,bank:0.14*side,travel:elbow))
                pieces.append(plate(-4.9...4.9,-2...5.3,-4.8...4.8,.graphite,bevel:1.4)
                    .hinge(pitch:bearing,travel:wrist))
            }
        }
        return pieces
    }


    private static func weaponPieces(_ weapon: WorkshopTwinWeapon, action: DuelWeaponAction) -> [Block] {
        let pivot = V(weapon.muzzleAcross,1,weapon.muzzleHeight)
        return receiver(weapon,action:action).map {
            $0.hinge(at:pivot,pitch:action.pitch,travel:V(0,action.slide,0))
        }
    }

    private static func receiver(_ weapon: WorkshopTwinWeapon, action: DuelWeaponAction) -> [Block] {
        let charge = action.pressure
        let x = weapon.muzzleAcross
        let y = weapon.muzzleForward
        let z = weapon.muzzleHeight
        let lit = charge >= 0.31
        // The elbow seats the receiver. Its forward end and the nozzle aperture share the firing axis.
        let cradle = plate((x - 6.7)...(x + 6.7), -4...13, (z - 7)...(z + 6), .joint, bevel: 2.8)
        if weapon == .flame {
            let jacket: Finish = lit ? .chargedEmber : .ember
            let tank = x + 3.4
            let lift = 1.94*charge + 1.65*action.pulse
            let ram = action.recoil*4.3
            return [
                cradle,
                // One thick tank and a single saddle make the fuel feed visible at combat scale.
                plate((tank - 8.3)...(tank + 8.3), -16 ... -1, (z - 7.0)...(z + 13.0), .ochre, bevel: 4.1, taper: 2.4),
                plate((tank - 6.0)...(tank + 6.0), -11...5, (z + 7)...(z + 11), .steel, bevel: 2.5),
                plate((x - 7.8)...(x + 7.8), 3...(y - 10), (z - 6)...(z + 5.0), .graphite, bevel: 3.3),
                plate((x - 11.5)...(x + 11.5), (y - 19)...(y - 5), (z + 4.0 + lift)...(z + 10.2 + lift),
                      jacket, bevel: 3.4, taper: 2.0).hinge(travel:V(0,-ram,0)),
                plate((x - 10.8)...(x + 10.8), (y - 16)...(y - 5), (z - 9)...(z - 4.3), .steel, bevel: 2.8)
                    .hinge(travel:V(0,-ram*0.68,-charge*1.6))
            ] + nozzle(x: x, y: y, z: z, halfWidth: 10.6, halfHeight: 7.5, ventHalfWidth: 6.6, ventHalfHeight: 3.6,
                       rim: jacket, optic: lit ? .amberLens : .joint)
        }
        let collar: Finish = lit ? .chargedSlate : .slate
        let cover = 3.8*charge + 0.75*action.pulse - 4.2*action.recoil
        return [
            cradle,
            plate((x - 5.6)...(x + 5.6), 7...(y - 5), (z - 5.0)...(z + 4.7), .steel, bevel: 2.3),
            // The dark cradle stays under the exposed cold cell as the two shoes slide apart.
            plate((x - 7.5)...(x + 7.5), (y - 34)...(y - 13), (z + 2.0)...(z + 7.2), .graphite, bevel: 3.1),
            plate((x - 5.0)...(x + 5.0), (y - 29)...(y - 17), (z + 5.5)...(z + 10.0),
                  lit ? .mintLens : .slate, bevel: 2.1, taper: 1.6),
            plate((x - 7.9)...(x + 7.9), (y - 33 - cover)...(y - 27 - cover), (z - 5.8)...(z + 10.5),
                  .slate, bevel: 2.3),
            plate((x - 7.0)...(x + 7.0), (y - 19 + cover)...(y - 13 + cover), (z - 6.0)...(z + 9.5),
                  collar, bevel: 2.4),
            plate((x - 6.4)...(x + 6.4), (y - 10)...(y - 4.5), (z - 5.9)...(z + 5.8), .graphite, bevel: 2.2)
        ] + nozzle(x: x, y: y, z: z, halfWidth: 5.1, halfHeight: 4.4, ventHalfWidth: 2.6, ventHalfHeight: 2.0,
                   rim: collar, optic: lit ? .mintLens : .joint)
    }

    private static func nozzle(x: Double, y: Double, z: Double, halfWidth: Double, halfHeight: Double,
                               ventHalfWidth: Double, ventHalfHeight: Double, rim: Finish, optic: Finish) -> [Block] {
        let sleeve = (y - 6.2)...y
        let across = (x - halfWidth)...(x + halfWidth)
        let ventZ = (z - ventHalfHeight)...(z + ventHalfHeight)
        return [
            plate(across, sleeve, (z + ventHalfHeight)...(z + halfHeight), rim, bevel: 1.45),
            plate(across, sleeve, (z - halfHeight)...(z - ventHalfHeight), .steel, bevel: 1.35),
            plate((x - halfWidth)...(x - ventHalfWidth), sleeve, ventZ, .graphite, bevel: 1.15),
            plate((x + ventHalfWidth)...(x + halfWidth), sleeve, ventZ, .graphite, bevel: 1.15),
            plate((x - ventHalfWidth)...(x + ventHalfWidth), (y - 4.5)...(y - 3.0), ventZ, optic, bevel: 0.85)
        ]
    }

    private static func breaker(_ pose: Pose) -> [Block] {
        let open = pose.opening
        let cycle = pose.action
        let step = pose.gait.step
        let underLoad = pose.detached ? cycle.pressure : 0
        let release = pose.detached ? cycle.recoil : 0
        let settle = pose.gait.idle-abs(pose.gait.lift)*0.46 - 3.2*underLoad
        let displacement = V(step*1.1,underLoad*3.1-release*4.8,settle)
        let waist = V(0,0,29)
        func carried(_ block: Block) -> Block {
            block.hinge(at:waist,pitch:-0.085*underLoad+0.12*release+pose.reflection.pitch,
                        bank:-step*0.058,yaw:step*0.094,travel:displacement)
        }
        var pieces = feet(wide:true,pose:pose)
        // The shoulder rack stays on the lower frame. It is the same origin
        // used by WorkshopBossPattern at capture and release.
        pieces.append(plate(-24...24,-14...14,21...31,.graphite,bevel:4.7,taper:2))
        pieces.append(plate(-35...35,-9...10,27...36,.joint,bevel:3))
        pieces.append(carried(plate(-32...32,-17...17,33...65,.graphite,bevel:5.5,taper:3.9)
            .hinge(at:V(0,0,49),pitch:.pi)))
        pieces.append(carried(plate(-12...12,-8...11,61...71,.joint,bevel:3)))
        let head = V(0,2,75)
        pieces.append(carried(plate(-17...17,-12...13,66...85,.steel,bevel:5.2,taper:3.5)))
        pieces.append(carried(plate(-15...15,9...15,67...79,.joint,bevel:2.5)))
        pieces.append(carried(plate(-11...11,14...16.6,72...76,.amberLens,bevel:0.9)))
        pieces.append(carried(plate(-3.2...3.2,14...16.8,68.5...73,.amberLens,bevel:0.8)))
        pieces.append(carried(plate(-15.8...15.8,5...16,77...82.4,.graphite,bevel:2.1,taper:1)
            .hinge(at:head,pitch:-0.12*underLoad)))
        pieces.append(carried(.collar(center:V(0,15.2,48),radius:14.5,length:6,sides:10,angle:0,
                                      finish:.steel,taper:1.6)))
        pieces.append(carried(.collar(center:V(0,20.7,48),radius:11.4,length:2,sides:10,angle:-0.46*open,
                                      finish:.joint,taper:0)))
        pieces.append(carried(.collar(center:V(0,22.4,48),radius:7.6,length:1.1,sides:6,angle:open*1.9,
                                      finish:open>0.22 ? .exposed:.ember,taper:1)))
        for side in [-1.0,1.0] {
            let seat = V(side*33,0,31)
            pieces.append(plate(-6.3...6.3,-10...10,-9...11,.steel,bevel:3.8,taper:1.4)
                .hinge(travel:seat))
            pieces.append(.collar(center:seat+V(0,9,0),radius:5.9,length:3.6,sides:6,angle:0,
                                  finish:.joint,taper:1.1))
            pieces.append(.collar(center:seat+V(0,12.4,0),radius:3.4,length:1.3,sides:6,angle:0,
                                  finish:pose.detached ? .amberLens:.graphite,taper:0.2))

            // Two heavy doors slide to the sides and turn to present their
            // narrow edge, leaving the boss's drive unobstructed.
            let door = plate(-13.1...13.1,-5.7...5.7,-13.6...14.7,.ember,bevel:3.8,taper:2.2)
                .hinge(bank:side*(0.175+open*0.12),yaw:-side*open*0.69,
                       travel:V(side*(16.0+open*12.2),21.7-open*4.8,49+open*3))
            pieces.append(carried(door))
            let guardPlate = plate(-11.5...11.5,-11...11,0...9.6,.steel,bevel:3.3,taper:2.2)
                .hinge(bank:side*(0.24+open*0.31),travel:V(side*(23+4*open),-1,59))
            pieces.append(carried(guardPlate))
            if !pose.detached {
                pieces += breakerArm(side:side,drive:.init(),quiet:true).map {
                    $0.hinge(travel:V(side*36,0,31))
                }
            }
        }
        return pieces
    }

    private static func breakerArm(side: Double, drive: BreakerDrive, quiet: Bool) -> [Block] {
        let fold = drive.fold
        let roll = drive.motorRoll(side:Int(side),quiet:quiet)
        let sideOffset = side*5.2*(1-fold)
        let z = -7.5*(1-fold)
        let y = drive.extensionLength
        let pressure = drive.preload
        let lit = drive.charge > 0.13
        let powered: Finish = lit ? .chargedEmber : .ember
        var pieces = [Block]()
        let bearing = V(sideOffset,0,z)
        pieces.append(plate(-6...6,-7.0...7.0,-6.5...6.5,.joint,bevel:3.7)
            .hinge(travel:V(sideOffset*0.5,-fold*7.0,z*0.42)))
        func motor(_ block: Block) -> Block {
            block.hinge(pitch:drive.motorPitch)
                .hinge(bank:roll,travel:V(sideOffset,-fold*3.6,0))
        }
        pieces.append(motor(plate(-11.7...11.7,-10.7...10.7,-2.5...17.8,powered,bevel:3.4,taper:1.6)))
        pieces.append(motor(plate(-8.1...8.1,-7.7...7.7,15...21.5,.graphite,bevel:3.4,taper:1.6)))
        pieces.append(motor(plate(-5.4...5.4,-5.2...5.2,21...22.4,lit ? .amberLens:.joint,bevel:2.9)))
        let torque = -side*0.15*(1-fold)+roll*0.28
        func glove(_ block: Block) -> Block {
            block.hinge(bank:torque,travel:bearing)
        }
        pieces.append(glove(plate(-7...7,-4...(y-6.1),-6.6...6.6,.joint,bevel:3.6)))
        pieces.append(glove(plate(-10...10,(y-25)...(y-14.9),-8.3...8.3,.steel,bevel:3.1,taper:1)))
        pieces.append(glove(plate(-13...13,(y-19.8)...(y-3.1),-10.1...10.1,powered,bevel:3.6,taper:2)
            .hinge(travel:V(0,-pressure*4.7,0))))
        pieces.append(glove(plate(-8.9...8.9,(y-10.5)...(y-2.0),-7.5...7.5,lit ? .chargedOchre:.joint,
                                    bevel:1.7,taper:0.6)))
        for knuckle in [-1.0,1.0] {
            let x = knuckle*(5.2+pressure*2.7)
            pieces.append(glove(plate((x-4.6)...(x+4.6),(y-6)...y,-7.6...7.6,.steel,bevel:1.8,taper:0.5)))
        }
        return pieces
    }
}

@MainActor
private final class WorkshopBossMesh: SKNode {
    typealias Point = SIMD3<Double>

    enum Finish: Sendable {
        case joint, graphite, steel, ochre, slate, ember, amberLens, mintLens, exposed
        case chargedOchre, chargedSlate, chargedEmber

        // The hull stays matte. The final color is reserved for the lit fold in the metal or an aperture.
        var tones: (shadow: UInt32, light: UInt32, ridge: UInt32) {
            switch self {
            case .joint: (0x060B16, 0x223147, 0x7793AE)
            case .graphite: (0x0F1627, 0x4C6181, 0xD6E4FF)
            case .steel: (0x16243A, 0x748DAF, 0xE5F4FF)
            case .ochre: (0x541623, 0xDA4833, 0xFFD8B2)
            case .slate: (0x0F2245, 0x3774A5, 0xB4F7FF)
            case .ember: (0x49142B, 0xC93D49, 0xFFD5C9)
            case .chargedOchre: (0x902821, 0xF47D2A, 0xFFF2C8)
            case .chargedSlate: (0x10385F, 0x42ABD8, 0xE6FFFF)
            case .chargedEmber: (0x8B1D21, 0xF45D2C, 0xFFE1B1)
            case .amberLens: (0xFF9953, 0xFFF3B5, 0xFFFFEB)
            case .mintLens: (0x499AF4, 0x85F7FF, 0xE0FFFF)
            case .exposed: (0xA8E7FF, 0xEEFFFF, 0xFFFFFF)
            }
        }

        var isSignal: Bool {
            switch self {
            case .amberLens, .mintLens, .exposed: true
            default: false
            }
        }

        var isCharged: Bool {
            switch self {
            case .chargedOchre, .chargedSlate, .chargedEmber: true
            default: false
            }
        }
    }

    struct Block: Sendable {
        let lower: [Point]
        let upper: [Point]
        let shoulder: [Point]?
        let finish: Finish

        init(across: ClosedRange<Double>, forward: ClosedRange<Double>, height: ClosedRange<Double>,
             bevel: Double, finish: Finish, taper: Double = 0) {
            let x0 = across.lowerBound, x1 = across.upperBound
            let y0 = forward.lowerBound, y1 = forward.upperBound
            let inset = min(bevel, (x1 - x0) / 3, (y1 - y0) / 3)
            let footprint = [(x0 + inset, y0), (x1 - inset, y0), (x1, y0 + inset), (x1, y1 - inset),
                             (x1 - inset, y1), (x0 + inset, y1), (x0, y1 - inset), (x0, y0 + inset)]
            let chamfer = min(bevel, (x1 - x0) * 0.17, (y1 - y0) * 0.18, (height.upperBound - height.lowerBound) * 0.26)
            self.init(footprint: footprint, height: height, chamfer: chamfer, taper: taper, finish: finish)
        }

        private init(footprint: [(Double, Double)], height: ClosedRange<Double>, chamfer: Double,
                     taper: Double = 0, finish: Finish) {
            self.finish = finish
            lower = footprint.map { Point($0.0, $0.1, height.lowerBound) }
            let hasChamfer = chamfer >= 1.15 && finish != .joint && !finish.isSignal
            if hasChamfer || taper > 0 {
                let minX = footprint.map { $0.0 }.min()!, maxX = footprint.map { $0.0 }.max()!
                let minY = footprint.map { $0.1 }.min()!, maxY = footprint.map { $0.1 }.max()!
                let centerX = (minX + maxX) / 2, centerY = (minY + maxY) / 2
                func ring(inset: Double, at z: Double) -> [Point] {
                    let xFactor = max(0.35, 1 - 2 * inset / (maxX - minX))
                    let yFactor = max(0.35, 1 - 2 * inset / (maxY - minY))
                    return footprint.map {
                        Point(centerX + ($0.0 - centerX) * xFactor,
                              centerY + ($0.1 - centerY) * yFactor, z)
                    }
                }
                shoulder = hasChamfer ? ring(inset: taper, at: height.upperBound - chamfer) : nil
                upper = ring(inset: taper + (hasChamfer ? chamfer : 0), at: height.upperBound)
            } else {
                shoulder = nil
                upper = footprint.map { Point($0.0, $0.1, height.upperBound) }
            }
        }

        private init(lower: [Point], upper: [Point], shoulder: [Point]?, finish: Finish) {
            self.lower = lower
            self.upper = upper
            self.shoulder = shoulder
            self.finish = finish
        }

        // Every point of a casting, including its chamfer, follows the same hinge.
        // Y is the firing direction, Z is height and X is across the chassis.
        func hinge(at p: Point = .zero, pitch: Double = 0, bank: Double = 0, yaw: Double = 0,
                   travel: Point = .zero) -> Block {
            if pitch == 0, bank == 0, yaw == 0, travel == .zero { return self }
            let a = cos(pitch), b = sin(pitch), c = cos(bank), d = sin(bank)
            let e = cos(yaw), f = sin(yaw)
            let i = Point(c*e,c*f,-d)
            let j = Point(b*d*e-a*f,b*d*f+a*e,b*c)
            let k = Point(a*d*e+b*f,a*d*f-b*e,a*c)
            let base = p + travel - i*p.x - j*p.y - k*p.z
            func move(_ q: Point) -> Point { base + i*q.x + j*q.y + k*q.z }
            return Block(lower: lower.map(move), upper: upper.map(move),
                         shoulder: shoulder?.map(move), finish: finish)
        }

        static func collar(center: Point, radius: Double, length: Double, sides: Int, angle: Double,
                           finish: Finish, taper: Double) -> Block {
            let footprint = (0..<sides).map { i in
                let t = (Double(i) + 0.5) * 2 * .pi / Double(sides) + angle
                return (cos(t) * radius, sin(t) * radius)
            }
            return Block(footprint: footprint, height: 0...length, chamfer: 0, taper: taper, finish: finish)
                .hinge(pitch: -.pi / 2, travel: center)
        }
    }

    private typealias Canvas = LiveDepthCanvas
    private typealias P = Canvas.Point
    private typealias Ink = Canvas.RGBA

    private enum Side: Sendable { case sole, cap, slope, wall }

    private struct Facet: Sendable {
        let vertices: [Int]
        let normal: P
        let paint: Ink
        let ridge: Ink
        let finish: Finish
        let side: Side
        let depth: Float
    }

    private struct Fold: Sendable {
        let a: Int
        let b: Int
        let face: Int
        var adjacent: Int = -1
    }

    private struct Emitter: Sendable {
        let center: P
        let axis: P
        let other: P
        let color: Ink
        let face: Int
        let intensity: Float
    }

    // One world-space 3D assembly per moving actor. Build a single depth pass
    // for the whole body, including overlapping fingers, lenses and sliding doors.
    private struct Frame: Sendable {
        var points = [P]()
        var faces = [Facet]()
        var edges = [Fold]()
        var lights = [Emitter]()
        var castings = [Range<Int>]()
        let stroke: Float
        let density: Float
        let bounds: CGRect

        private static func tint(_ hex: UInt32) -> Ink {
            Ink(Float((hex >> 16) & 255), Float((hex >> 8) & 255), Float(hex & 255), 1)
        }

        init(_ blocks: [Block], heading: Double, groundScale: Double, density: Float,
             bounds: CGRect, stroke: CGFloat, light: ArmorLight, pressure: Double) {
            self.stroke = Float(stroke)
            self.density = density
            self.bounds = bounds
            let sn = sin(heading), cs = cos(heading)
            let key = Point(-0.49,-0.51,0.706)
            let offset = P(-Float(bounds.minX)*density-0.5, -Float(bounds.minY)*density-0.5, 0)
            let ground = Float(groundScale)
            let glow = Float(pressure)
            var positions = [Point]()
            positions.reserveCapacity(blocks.count*24)
            points.reserveCapacity(blocks.count*24)
            faces.reserveCapacity(blocks.count*9)
            edges.reserveCapacity(blocks.count*25)
            castings.reserveCapacity(blocks.count)
            func append(_ polygon: [Point]) -> Int {
                let start = positions.count
                for p in polygon {
                    let x = p.x*sn + p.y*cs
                    let y = p.y*sn - p.x*cs
                    let z = p.z
                    positions.append(Point(x,y,z))
                    let v = P(Float(x)*density, (Float(y)*ground+Float(z)*0.9)*density,
                              Float(z)*ground - Float(y)*0.9)
                    points.append(v + offset)
                }
                return start
            }

            // An edge belongs to at most two panels on one casting. An absent
            // neighbour means the edge turns away from the camera.
            // The ring indices are local to a casting. The first edge acts
            // as its generation stamp, so there is no per-part hash table.
            let span = max(1, (blocks.map { $0.upper.count }.max() ?? 0)*3)
            var folds = [Int](repeating: -1, count: span*span)
            for block in blocks {
                let firstEdge = edges.count
                let first = faces.count
                let lower = append(block.lower), upper = append(block.upper)
                let wall = block.shoulder.map(append) ?? upper
                let count = block.upper.count
                let finish = block.finish
                let palette = finish.tones
                let low = Self.tint(palette.shadow)
                let high = Self.tint(palette.light)
                let edge = Self.tint(palette.ridge)
                var window = 0.0
                var beacon: Emitter?
                func emit(_ polygon: [Int], _ side: Side) {
                    let a = positions[polygon[0]]
                    let i = positions[polygon[1]]-a
                    let j = positions[polygon.last!]-a
                    let n = Point(i.y*j.z-i.z*j.y, i.z*j.x-i.x*j.z, i.x*j.y-i.y*j.x)
                    let area = n.z*groundScale-n.y*0.9
                    guard area > 0.003 else { return }
                    let nn = n / sqrt(n.x*n.x + n.y*n.y + n.z*n.z)
                    let diffuse = max(0,min(1,nn.x*key.x + nn.y*key.y + nn.z*key.z))
                    let brightness = Float(finish.isSignal ? 0.86 + diffuse*0.14 : 0.045 + 0.955*diffuse)
                    var paint = low + (high-low)*brightness
                    if side == .slope {
                        let amount = Float(max(0,(diffuse-0.37)/0.63)) * (finish.isCharged ? 0.46 : 0.23)
                        paint += (edge-paint)*amount
                    }
                    if !finish.isSignal && light.power > 0.001 {
                        let color = Ink(Float(light.tint.x),Float(light.tint.y),Float(light.tint.z),0)
                        paint += color*(Float(light.exposure(on:nn))*188)
                    }
                    let id = faces.count
                    var center = P.zero
                    var last = polygon.last!
                    for next in polygon {
                        center += points[next]
                        let key = (min(last,next)-lower)*span + max(last,next)-lower
                        let index = folds[key]
                        if index >= firstEdge {
                            edges[index].adjacent = id
                        } else {
                            folds[key] = edges.count
                            edges.append(.init(a: last, b: next, face: id))
                        }
                        last = next
                    }
                    center /= Float(polygon.count)
                    faces.append(Facet(vertices:polygon,normal:P(nn),paint:paint,ridge:edge,
                                       finish:finish,side:side,depth:center.z))
                    if finish.isSignal && area > window {
                        window = area
                        // Only the foremost visible face of one solid emits light.
                        // Extend its local long axis through the socket in depth.
                        let along = points[polygon[1]]-points[polygon[0]]
                        let across = points[polygon.last!]-points[polygon[0]]
                        let v = along.x*along.x+along.y*along.y > across.x*across.x+across.y*across.y ? along : across
                        let span = max(0.1,hypot(v.x,v.y))
                        let u = v/span
                        let r = max(7*density,min(16*density,span*0.78+5*density))
                        let color: Ink = finish == .amberLens ? Ink(255,87,20,1)
                            : finish == .exposed ? Ink(135,232,255,1) : Ink(15,176,255,1)
                        let power: Float = finish == .exposed ? 0.76 : 0.56+glow*0.24
                        beacon = Emitter(center:center,axis:u*r,other:P(-u.y,u.x,0)*(r*0.64),
                                         color:color,face:id,intensity:power)
                    }
                }
                emit(Array(upper..<(upper+count)),.cap)
                emit(Array((lower..<(lower+count)).reversed()),.sole)
                for i in 0..<count {
                    let j = (i+1)%count
                    emit([lower+i,lower+j,wall+j,wall+i],.wall)
                    if upper != wall { emit([wall+i,wall+j,upper+j,upper+i],.slope) }
                }
                if let beacon { lights.append(beacon) }
                if faces.count > first { castings.append(first..<faces.count) }
            }
        }

        func paint(into pixels: UnsafeMutableRawPointer, width: Int, height: Int) {
            let count = width*height
            let out = UnsafeMutableBufferPointer(start:pixels.bindMemory(to:Canvas.Pixel.self,capacity:count),
                                                 count:count)
            out.initialize(repeating:.zero)
            withUnsafeTemporaryAllocation(of:Canvas.Sample.self,capacity:count) { plane in
                plane.initialize(repeating:Canvas.Sample())
                let canvas = Canvas(pixels:out,plane:plane,width:width,height:height,
                                    density:density,points:points,sortedOnly:false)
                for (id,face) in faces.enumerated() {
                    canvas.fill(face.vertices,face:id,ink:face.paint,opacity:1)
                }
                for edge in edges {
                    let face = faces[edge.face]
                    let a = points[edge.a], b = points[edge.b]
                    let aperture = face.finish.isSignal
                    let joint = face.finish == .joint
                    let charged = face.finish.isCharged
                    let thickness: Float
                    let alpha: Float
                    if edge.adjacent < 0 {
                        thickness = joint ? 0.80 : (charged ? 1.16 : 1.02)
                        alpha = joint ? 0.52 : 0.95
                    } else {
                        let next = faces[edge.adjacent]
                        let ab = face.normal*next.normal
                        let strength = max(0,1-(ab.x+ab.y+ab.z))
                        if strength < 0.04 || (face.side == .slope && next.side == .slope) { continue }
                        let lip = face.side == .cap || next.side == .cap
                        if !lip && max(abs(a.x-b.x),abs(a.y-b.y)) < 4*density { continue }
                        thickness = lip ? 0.78 : 0.62
                        alpha = aperture ? 0.88 : (joint ? 0.20 : (lip ? 0.73 : 0.30+0.18*strength))
                    }
                    canvas.line(a,b,face:edge.face,adjacent:edge.adjacent,ink:face.ridge,
                                diameter:stroke*thickness,opacity:alpha)
                }
                for v in lights {
                    let i = Int(v.center.x.rounded()), j = Int(v.center.y.rounded())
                    guard i>=0,j>=0,i<width,j<height else { continue }
                    let item = plane[j*width+i]
                    if item.owner != Int32(v.face) && item.z > v.center.z+0.9 { continue }
                    canvas.glow(v.center,x:v.axis,y:v.other,face:v.face,ink:v.color,
                                opacity:v.intensity,kind:.bulb,clip:false)
                }
            }
        }
    }

    // Keep projection and edge construction in the texture update, like
    // the pilot. If SpriteKit coalesces frames, an outdated pose does no
    // geometry work. All values here are independent of the scene graph.
    private struct Request: Sendable {
        let blocks: [Block]
        let heading: Double
        let groundScale: Double
        let density: Float
        let bounds: CGRect
        let stroke: CGFloat
        let light: ArmorLight
        let pressure: Double

        func resolve() -> Frame {
            Frame(blocks, heading: heading, groundScale: groundScale, density: density,
                  bounds: bounds, stroke: stroke, light: light, pressure: pressure)
        }
    }

    /// The render queue can be one frame behind. Coalesce only unpainted
    /// poses while keeping the last displayed geometry for the wreck.
    private final class Mailbox: @unchecked Sendable {
        private let lock = NSLock()
        private var pending: Request?
        private var firstInFlight: Request?
        private var painted: Frame?
        func replace(_ request: Request) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            let submit = pending == nil
            pending = request
            return submit
        }
        func take() -> Request? {
            lock.lock()
            defer { lock.unlock() }
            let request = pending
            if painted == nil { firstInFlight = request }
            pending = nil
            return request
        }
        func update(_ frame: Frame) {
            lock.lock()
            defer { lock.unlock() }
            painted = frame
            firstInFlight = nil
        }
        func snapshot() -> Frame? {
            lock.lock()
            let last = painted
            let fallback = firstInFlight ?? pending
            lock.unlock()
            return last ?? fallback?.resolve()
        }
    }

    private let groundScale: Double
    private let density: Float = 2.5
    private let bounds: CGRect
    private let surface: SKMutableTexture
    private let mailbox = Mailbox()

    init(groundScale: CGFloat, arm: Bool = false, twin: Bool = false) {
        self.groundScale = Double(groundScale)
        // Maximum projected reach, including planted feet, the full
        // weapon swing, vent doors, recoil and the luminous spill.
        let bounds = arm ? CGRect(x:-46,y:-50,width:92,height:94)
            : twin ? CGRect(x:-64,y:-36,width:128,height:126)
            : CGRect(x:-72,y:-44,width:144,height:146)
        self.bounds = bounds
        surface = SKMutableTexture(size:CGSize(width:bounds.width * CGFloat(density),
                                              height:bounds.height * CGFloat(density)))
        surface.filteringMode = .linear
        super.init()
        let node = SKSpriteNode(texture:surface, color:.clear, size:bounds.size)
        node.anchorPoint = CGPoint(x:-bounds.minX/bounds.width,y:-bounds.minY/bounds.height)
        node.name = arm ? "duel-arm-3d" : "duel-chassis-3d"
        addChild(node)
    }

    required init?(coder: NSCoder) { nil }

    func draw(_ blocks: [Block], heading: Double, stroke: CGFloat, light: ArmorLight, heat: Double = 0) {
        guard heading.isFinite else { return }
        let width = Int(bounds.width*CGFloat(density)), height = Int(bounds.height*CGFloat(density))
        let request = Request(blocks: blocks, heading: heading, groundScale: groundScale,
                              density: density, bounds: bounds, stroke: stroke, light: light, pressure: heat)
        guard mailbox.replace(request) else { return }
        surface.modifyPixelData { [mailbox] pixels, count in
            guard let request = mailbox.take(), let pixels, count >= width*height*4 else { return }
            let entry = request.resolve()
            entry.paint(into:pixels,width:width,height:height)
            mailbox.update(entry)
        }
    }

    func wreckPieces(origin: CGPoint, depth: CGFloat, alpha: CGFloat, limit: Int) -> [BossWreckPiece] {
        guard !isHidden, alpha>0, limit>0, let frame = mailbox.snapshot(), !frame.castings.isEmpty else { return [] }
        let center = CGPoint(x:origin.x+position.x,y:origin.y+position.y)
        let size = (frame.castings.count+limit-1)/limit
        func color(_ v: Ink) -> CGColor {
            UIColor(red:CGFloat(min(1,v.x/255)),green:CGFloat(min(1,v.y/255)),
                    blue:CGFloat(min(1,v.z/255)),alpha:1).cgColor
        }
        return stride(from:0,to:frame.castings.count,by:size).compactMap { start in
            let last = min(start+size,frame.castings.count)-1
            let indices = frame.castings[start].lowerBound..<frame.castings[last].upperBound
            let faces = indices.sorted { frame.faces[$0].depth < frame.faces[$1].depth }.map { i in
                let facet = frame.faces[i]
                let path = CGMutablePath()
                path.addLines(between:facet.vertices.map { id in
                    let p = frame.points[id]
                    return CGPoint(x:frame.bounds.minX+CGFloat((p.x+0.5)/frame.density),
                                   y:frame.bounds.minY+CGFloat((p.y+0.5)/frame.density))
                })
                path.closeSubpath()
                return BossWreckPiece.Face(fillPath:path,fill:color(facet.paint),strokePath:path,
                                           stroke:color(facet.ridge),lineWidth:0.62,alpha:alpha*self.alpha)
            }
            return BossWreckPiece.rasterized(faces:faces,depth:depth+zPosition,origin:center)
        }
    }
}
