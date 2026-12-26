import Foundation
import IskraCore

/// The reference book uses the same component keys, rotor axes and recoil
/// timing as the workshop. An expanded row requests a single animated pass.
extension SpatialCatalog {
    static func ability(_ entry: AbilityIndexEntry, reveal: SpatialReveal = .rest) -> SpatialMesh? {
        switch entry.artwork {
        case .branch(let part, let branch, let rank):
            let variant = entry.rarity.flatMap { rarity in
                part.chassisDefinition.branch(branch)?.variants.first { $0.rarity == rarity }?.id
            }
            return component(part, branch: branch, rank: rank, variant: variant, reveal: reveal)
        case .weaponEdition(let id, let variant):
            return weapon(id, stage: Armory.stage(at: id.definition.variantMinimumLevel ?? 1),
                          variant: variant, reveal: reveal)
        case nil:
            if let key = entry.iconName { return symbol(key, reveal: reveal) }
        }

        let name = entry.id.split(separator: "/", maxSplits: 1)
        guard name.count == 2 else { return nil }
        let id = String(name[1])
        switch name[0] {
        case "link":
            guard let link = WeaponLink(rawValue: id), link.weapons.count == 2 else { return nil }
            return paired(weapon(link.weapons[0], stage: 2, reveal: reveal),
                          weapon(link.weapons[1], stage: 2, reveal: reveal), reveal: reveal)
        case "technique":
            guard let technique = ProgressionMap.techniques.first(where: { $0.id.rawValue == id }) else { return nil }
            let module: SpatialMesh?
            if case .branch(let part, let branch) = technique.module {
                module = component(part, branch: branch, rank: 4, variant: nil, reveal: reveal)
            } else if technique.technique == .fireTail {
                let profile = LiveMixedHeroFit.Retrofit.snakeLegs.applied(to: ChassisBuild(robot: .iskra))
                let fit = LiveMixedHeroFit.match(robot: .iskra, chassis: profile, loadout: nil)
                module = fit.flatMap { drive($0, reveal: reveal) }
            } else { return nil }
            return paired(module, weapon(technique.weapon, stage: 3, reveal: reveal), reveal: reveal)
        case "reaction":
            guard let pair = StatusReaction(rawValue: id) else { return nil }
            return AbilityHardware.reaction(pair, reveal: reveal)
        case "form":
            guard let form = ChassisForm.allCases.first(where: { $0.code == id }) else { return nil }
            var build = ChassisBuild(robot: .iskra)
            build.setWorkshopForm(form)
            return hero(.iskra, build: build, reveal: reveal)
        case "family":
            guard let family = ChassisFamily(rawValue: id) else { return nil }
            return form(family, path: .a, reveal: reveal)
        case "maneuver":
            if id == "dash" { return AbilityHardware.thruster(reveal) }
            if id == "overdrive" { return AbilityHardware.turbine(reveal) }
            return nil
        case "overdrive":
            guard let owner = RobotID.allCases.first(where: { $0.prototype.overdrive.id.rawValue == id }) else { return nil }
            return hero(owner, build: owner.prototype.startingChassis,
                        loadout: owner.prototype.hangarLoadout, reveal: reveal)
        case "upgrade":
            guard let upgrade = PermanentUpgradeID(rawValue: id) else { return nil }
            return AbilityHardware.permanent(upgrade, reveal: reveal)
        default:
            return nil
        }
    }

    private static func component(_ part: ChassisPart, branch: ChassisBranchID, rank: Int,
                                  variant: String?, reveal: SpatialReveal) -> SpatialMesh? {
        guard let item = ChassisModule(part: part, rank: rank, branch: branch, variant: variant),
              let donor = LiveMixedHeroFit.portrait(robot: .iskra, module: item) else { return nil }
        let heading = part == .back ? 3 : 7
        let view = donor.hasPrefix("run-armL-") ? 4 - heading : heading
        let angle = Double(view) * .pi / 4 + reveal.yaw
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: angle, legsHeading: angle,
            headHeading: angle + reveal.scan, stridePhase: reveal.t == 1 ? 0 : reveal.travel,
            strideWeight: reveal.beat, recoil: 0, blueprint: true)
        pose.reactor = reveal.turbine
        pose.helmetSignal = reveal.beat
        pose.radarSweep = 4 * reveal.scan
        if part == .legs && branch == .a { pose.mixedTreadPhase = reveal.travel }
        if part == .legs && branch == .g {
            pose.mixedTailJoints = SerpentineTail.rest(heading: angle, scale: 1, time: reveal.travel * 0.6)
                .map { SIMD2($0.x, $0.y * Double(SpatialAxes.ground)) }
        }
        if part == .arms && branch == .b { pose.feedAngle = 2 * .pi * (reveal.travel - 1) }
        return LiveHeroMeshPresentation.partPortrait(donor, pose: pose)?.volume
    }

    /// Keep both members of a recipe visible down to a single inventory
    /// slot. They sit on opposite ends of a short bevelled connector.
    private static func paired(_ left: SpatialMesh?, _ right: SpatialMesh?,
                               reveal: SpatialReveal) -> SpatialMesh? {
        guard let left, let right, !left.isEmpty, !right.isEmpty else { return nil }
        let out = SpatialMesh()
        let distance = 10 + 3 * Float(1 - reveal.travel)
        let a = XYZ(-distance, 3.2, 8.8)
        let b = XYZ(distance, -3.2, -8.8)
        out.tube(a, b, 1.65, ink(0x364559), sides: 6, edge: ink(0x8FAFC6))
        out.gem(.zero, XYZ(2.4, 2.4, 3.4), ink(0x60DEFF, 1, 1.22), angle: Float(reveal.yaw))
        for (mesh, center) in [(left, a), (right, b)] {
            let rect = mesh.bounds
            guard rect.width > 0, rect.height > 0 else { return nil }
            let size = Float(22 / max(rect.width, rect.height))
            let base = mesh.solids.map { $0.p.z }
            let pivot = SpatialAxes.at(CGPoint(x: rect.midX, y: rect.midY),
                                       lift: ((base.min() ?? 0) + (base.max() ?? 0)) * 0.5)
            out.merge(mesh, at: center - pivot * size, scale: size)
        }
        return out
    }
}

/// Compact, closed solids for upgrades without an equipable donor. Use
/// coarse mechanisms that still have a recognisable outline in a 42 pt cell.
private enum AbilityHardware {
    static let rim = ink(0xDCEBF9)
    static let plate = ink(0x52667F)
    static let housing = ink(0x28394F)
    static let glass = ink(0x78E5FF, 1, 1.19)
    static let vertical = XYZ(0, 0, 1)
    static let face = XYZ(0.35, -1, 0.12).unit

    static func rotating(_ raw: SpatialMesh, _ pose: SpatialReveal) -> SpatialMesh {
        guard pose.yaw != 0 else { return raw }
        let mesh = SpatialMesh()
        mesh.merge(raw, at: .zero, angle: Float(pose.yaw))
        return mesh
    }

    static func thruster(_ reveal: SpatialReveal) -> SpatialMesh {
        let mesh = SpatialMesh()
        let z = vertical
        mesh.tube(z*5, z*10, 4.7, plate, end: 3.3, sides: 8, edge: rim)
        mesh.tube(z*5, -z*2, 3.7, housing, end: 6.4, sides: 8, edge: rim)
        mesh.tube(-z*2, -z*3, 5.2, glass, end: 4.7, sides: 8)
        mesh.tube(-z*3, -z * (12 + Float(reveal.beat) * 5), 3.9, glass,
                  end: 0.2, sides: 6, edge: ink(0xCBF7FF))
        for x: Float in [-7, 7] {
            let base = XYZ(x, 0, 1)
            mesh.tube(base, base - z*7, 0.82, ink(0x9FE8FF), end: 0.11, sides: 4)
        }
        return rotating(mesh, reveal)
    }

    static func turbine(_ reveal: SpatialReveal) -> SpatialMesh {
        let out = SpatialMesh()
        let d = face, v = d.cross3(vertical).unit
        let u = d.cross3(v)
        out.tube(-d*4, .zero, 9.5, plate, end: 10, sides: 10, edge: rim)
        out.tube(.zero, d*0.6, 8.5, housing, sides: 10, edge: rim)
        for i in 0..<8 {
            let a = Float(i) * .pi / 4 + Float(reveal.turbine.wheel)
            let radial = v*cos(a) + u*sin(a)
            let tangent = v*(-sin(a)) + u*cos(a)
            let start = radial*2.7 + d
            let end = radial*7.4 + tangent*1.7 + d
            out.tube(start, end, 0.63, ink(0xB6CFEB), end: 1.5, sides: 4)
        }
        out.tube(d*0.7, d*3.1, 3, glass, end: 1.85, sides: 8, edge: ink(0xF5FFFF))
        return rotating(out, reveal)
    }


    static func reaction(_ id: StatusReaction, reveal: SpatialReveal) -> SpatialMesh {
        let out = SpatialMesh()
        let z = vertical
        let lift = Float(reveal.beat)
        out.tube(-z*3, .zero, 10.1, housing, end: 9.4, sides: 8, edge: rim)
        out.tube(.zero, z*0.8, 8.3, plate, sides: 8)
        // The two sockets carry the actual ingredients of the reaction.
        for (i, status) in id.statuses.enumerated() {
            let at = XYZ(i == 0 ? -4.7 : 4.7, 0, 1)
            out.tube(at, at+z*2, 3.38, housing, sides: 6, edge: rim)
            let root = at+z*2
            switch status {
            case .burn:
                let end = root + XYZ(1.7,0,12 + lift*3)
                out.tube(root, root + z*6, 2.8, ink(0xFF8532), end: 3.5, sides: 5)
                out.tube(root + z*6, end, 3.55, ink(0xFF5C27), end: 0.1, sides: 5)
                out.gem(root+XYZ(-0.2,-2.8,3.8), XYZ(1.5,1.3,4.1), ink(0xFFDC74,1,1.22))
            case .chill, .frost, .frozen:
                out.gem(root + z*(6 + lift), XYZ(3.55,3.35,7), ink(0x66D9FF),
                        angle: 0.43, edge: ink(0xD5FBFF))
                out.gem(root + XYZ(2.6,-1.25,2.4), XYZ(1.6,1.35,4), ink(0xA7F2FF), angle: 0.39)
            case .corrode:
                let seam = root+z*(4.2 + lift)
                out.tube(root, seam, 1.65, ink(0x91E952), end: 3.4, sides: 7)
                out.tube(seam, seam+z*5.9, 3.4, ink(0xB7F451), end: 0.35, sides: 7)
                out.gem(seam+XYZ(2.6, 0, 7.3), XYZ(1.35, 1.35, 1.73), ink(0xDCFF9A))
            case .shock:
                let points: [XYZ] = [root, root+XYZ(2.1,0,6.6), root+XYZ(-2.2,0,6.5), root+XYZ(1.3,0,13+lift)]
                for (a,b) in zip(points,points.dropFirst()) {
                    out.tube(a,b,1.55,ink(0xAE9CFF,1,1.24),end:0.94,sides:5,edge:ink(0xE2E2FF))
                }
            }
        }
        let charge = ink(lightCode(id.colorHex), 1, 1.25)
        out.gem(XYZ(0, -9.1, -1.25), XYZ(2.4,1.24,1.71), charge, angle: .pi/4)
        return rotating(out, reveal)
    }

    @MainActor static func permanent(_ id: PermanentUpgradeID, reveal: SpatialReveal) -> SpatialMesh? {
        let out = SpatialMesh()
        let z = vertical, d = face
        let t = Float(reveal.beat)
        switch id {
        case .hp:
            return rotating(SpatialUpgrade.armour.build(), reveal)
        case .might:
            return rotating(SpatialUpgrade.arsenal.build(), reveal)
        case .armor:
            for i in -1...1 {
                let base = z * Float(i) * (4.72 + t)
                out.tube(base - z*1.35, base + z*1.35, 10, i == 0 ? housing : plate,
                         end: 9.4, sides: 6, edge: rim, spin: .pi/6)
            }
        case .regen:
            return rotating(SpatialCatalog.pickup(.repair), reveal)
        case .speed:
            return rotating(SpatialUpgrade.servos.build(), reveal)
        case .cdr:
            let radiator = XYZ(0,0,8)
            out.tube(-radiator,radiator,3.9,housing,sides:8,edge:rim)
            for i in -2...2 {
                let center = z * (Float(i) * 3.3)
                out.tube(center,center + z*1.1,7.8,plate,sides:8,edge:rim)
            }
            out.tube(z*8,z*9.5,3.45,glass,sides:8)
        case .area:
            return rotating(SpatialUpgrade.area.build(), reveal)
        case .dur:
            let p = XYZ(0,0,8)
            out.tube(-p, .zero, 5.86, plate, end: 1.4, sides: 6, edge: rim)
            out.tube(.zero, p, 1.4, plate, end: 5.86, sides: 6, edge: rim)
            out.gem(.zero,XYZ(2.63,2.63,3.22),glass,edge:rim)
            out.tube(p, p+z*1.2, 6.46, housing, sides: 6, edge: rim)
            out.tube(-p,-p-z*1.2,6.46, housing, sides: 6, edge: rim)
        case .magnet:
            return weapon(.magnet, rank: 2, reveal: reveal)
        case .growth:
            let center = z * (2 + 2*t)
            for i in 0..<4 {
                let a = Float(i) * .pi / 2 + 0.24
                let p = SpatialAxes.north(a)*10 + z * (i.isMultiple(of:2) ? 5 : -5)
                out.tube(center,p,1.1,plate,sides:4,edge:rim)
                out.gem(p,XYZ(repeating:3),glass,angle:a)
            }
            out.gem(center,XYZ(repeating:6),housing,edge:rim)
        case .luck:
            out.box(.zero,XYZ(repeating:7.7),plate,angle:0.43,edge:rim)
            for i in -1...1 {
                let x = Float(i)
                let port = XYZ(x*4.2,-7.72,x*4.2).yaw(0.43)
                out.tube(port,port+XYZ(0,-0.5,0).yaw(0.43),1.25,glass,sides:6)
            }
            out.tube(z*7.7,z*8.15,1.89,glass,sides:6)
        case .greed:
            return rotating(SpatialCatalog.pickup(.scrap), reveal)
        case .crit:
            out.tube(-d*7,d*2,7.2,housing,end:8.84,sides:10,edge:rim)
            out.tube(d*2,d*3.4,6.73,plate,sides:10)
            out.tube(d*3.4,d*4.2,3.3,glass,sides:8)
            out.ring(d*4.1,5.46,ink(0xF5FCFF),width:0.85,sides:12,normal:d)
        case .od:
            return rotating(SpatialUpgrade.capacitor.build(), reveal)
        case .reroll:
            for side: Float in [-1,1] {
                let axis = XYZ(side,0,0)
                let start = XYZ(-side*8,0,side*4)
                out.tube(start,start+axis*11.4,2.14,plate,sides:6,edge:rim)
                out.tube(start+axis*11.4,start+axis*17,4.3,glass,end:0.18,sides:4,edge:rim)
            }
        case .banish:
            out.tube(-d*3,d,9.1,housing,sides:8,edge:rim)
            let bar = d.cross3(z).unit*6
            out.tube(d*2-bar,d*2+bar,1.74,glass,sides:4,spin:.pi/4)
        case .revive:
            for side: Float in [-1,1] {
                let p = XYZ(3.7*side, 2.95*side, 2.44*side)
                out.box(p,XYZ(5.5,2.34,6.7),housing,angle:0.3,edge:rim)
                let point = p+XYZ(0,-2.5,0).yaw(0.3)
                out.gem(point,XYZ(2.6,1.0,3.36),glass,angle:0.3)
            }
        }
        return rotating(out, reveal)
    }

    @MainActor private static func weapon(_ id: WeaponID, rank: Int, reveal: SpatialReveal) -> SpatialMesh? {
        SpatialCatalog.weapon(id, stage: rank, reveal: reveal)
    }
}
