import Foundation

/// Screen-space separation for pickups sharing a drop. Only the renderer applies
/// these offsets. Gathering, magnet travel and enemy feeding use the original points.
public enum FieldLootSpread {
    public static func offsets(for pickups: [PickupState], player: Vector2) -> [Int: CGPoint] {
        guard pickups.count > 1, pickups.contains(where: { $0.kind != .experience }) else { return [:] }

        // A mask per world point makes the layout independent of array order and
        // avoids comparing every pair when a magnet pulls hundreds of crystals.
        var piles = [SIMD2<Double>: Int]()
        piles.reserveCapacity(pickups.count)
        var gems = [Int: PickupState]()
        for item in pickups {
            piles[item.dropPoint, default: 0] |= item.slotBit
            if item.kind == .experience { gems[item.id] = item }
        }

        var offsets = [Int: CGPoint]()
        func place(_ item: PickupState, _ dx: Double, _ dy: Double) {
            // Ease back to the physical center as the pickup reaches gatherLoot's
            // contact radius. No animation clock or extra simulation state.
            let distance = hypot(item.position.x - player.x, item.position.y - player.y)
            let t = min(1, (distance - (Battle.playerRadius + 6)) / 54)
            guard t > 0 else { return }
            let weight = t * t * (3 - 2 * t)
            offsets[item.id] = CGPoint(x: dx * weight, y: dy * weight)
        }
        for item in pickups {
            guard let mask = piles[item.dropPoint] else { continue }
            let count = mask.nonzeroBitCount
            if count > 1 {
                let rank = (mask & (item.slotBit - 1)).nonzeroBitCount
                switch count {
                case 2 where mask & PickupKind.scrap.slotBit != 0 && mask & PickupState.prizeBits != 0:
                    // An attractor can take just the XP out of the triangle. Leave
                    // the coin on its original side, with the case or trophy behind it.
                    place(item, rank == 0 ? 8.6 : 0, rank == 0 ? -5 : 10)
                case 2:
                    place(item, rank == 0 ? -9 : 9, 0)
                case 3:
                    // Keep the taller supply or trophy behind the two small drops.
                    place(item, rank == 0 ? -8.6 : rank == 1 ? 8.6 : 0, rank == 2 ? 10 : -5)
                default:
                    let angle = Double(rank) * 2 * .pi / Double(count) + .pi / 4
                    place(item, 10 * cos(angle), 10 * sin(angle))
                }
            } else if item.kind == .scrap || item.kind == .repair {
                // Ordinary kills issue XP immediately before a second drop, often
                // only seven units away. Keep their authored direction as they move.
                guard let gem = gems[item.id &- 1], piles[gem.dropPoint] == gem.slotBit else { continue }
                let dx = item.position.x - gem.position.x
                let dy = (item.position.y - gem.position.y) * 0.74
                let gap = hypot(dx, dy)
                guard gap > 0, gap < 16 else { continue }
                let shift = (16 - gap) / (2 * gap)
                place(item, dx * shift, dy * shift)
                place(gem, -dx * shift, -dy * shift)
            }
        }
        return offsets
    }
}

private extension PickupState {
    var dropPoint: SIMD2<Double> { SIMD2(position.x, position.y) }

    static let bossTrophyBit = 1 << 8
    static let prizeBits = PickupKind.supply.slotBit | PickupKind.trophy.slotBit | bossTrophyBit
    var slotBit: Int { isLargeTrophy && kind == .trophy ? Self.bossTrophyBit : kind.slotBit }
}

private extension PickupKind {
    var slotBit: Int {
        switch self {
        case .repair: 1
        case .experience: 1 << 1
        case .scrap: 1 << 2
        case .attractor: 1 << 3
        case .emp: 1 << 4
        case .freeze: 1 << 5
        case .supply: 1 << 6
        case .trophy: 1 << 7
        }
    }
}
