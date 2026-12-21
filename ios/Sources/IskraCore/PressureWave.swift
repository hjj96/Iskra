import Foundation

/// World-space fronts. The mesh, delayed hits and linked mines all sample
/// the same interval. Never compute the victim list when the piston winds up.
public enum PressureWave {
    public static func radial(_ fraction: Double) -> Double {
        let left = 1 - min(1, max(0, fraction))
        return 1 - left * left * left
    }

    public static func linear(_ fraction: Double) -> Double {
        let left = 1 - min(1, max(0, fraction))
        return 1 - left * left
    }

    /// The moving lip has square ends. Use a swept rectangle so a round
    /// hitbox cannot be skipped at 30 Hz, nor struck outside a corner.
    struct Sweep {
        let from: Double
        let to: Double
        let width: Double

        init(_ field: WeaponField, age: Double, step: Double) {
            let duration = max(0.001, field.duration)
            from = field.trigger * PressureWave.linear((age - step) / duration)
            to = field.trigger * PressureWave.linear(age / duration)
            width = field.radius
        }

        func crosses(_ relative: BattlePoint, axis: BattlePoint, radius: Double) -> Bool {
            let distance = relative.dot(axis)
            let axial = max(0, from - distance, distance - to)
            let lateral = max(0, abs(relative.dot(axis.perpendicular)) - width)
            return axial * axial + lateral * lateral <= radius * radius
        }
    }
}

extension Battle {
    func advancePressureLane(_ field: inout WeaponField, step: Double) {
        let sweep = PressureWave.Sweep(field, age: field.age, step: step)
        let axis = field.offset
        for index in units.indices {
            let unit = units[index]
            guard unit.health > 0, unit.phaseUntil <= time, !unit.isFieldCache,
                  unit.kind?.isAirborne != true, !field.hit.contains(unit.id),
                  sweep.crosses(unit.position - field.center, axis: axis, radius: unit.radius) else { continue }
            field.hit.insert(unit.id)
            guard let hit = applyWeaponDamage(field.damage, to: index, source: .weapon(.shock)) else { continue }
            shove(hit, direction: axis, force: field.knockback, stun: field.stun)
            emitWeapon(.impact, field.mount, from: unit.position, radius: unit.radius * 0.72,
                       duration: 0.19, impactAxis: axis)
        }
    }
}
