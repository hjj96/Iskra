import Foundation

/// A sparse field in projected world coordinates. Distribute each moving
/// danger and each ordinary drop over four samples. The same tent kernel
/// gathers them again, so panning the camera cannot flash an entire pile.
/// No distance queries between every shell and every gem, or extra actors.
public struct LootFocus {
    private static let step: CGFloat = 62
    private var grid: [SIMD2<Int>: SIMD2<Float>] = [:]

    public init() {}

    public mutating func begin() { grid.removeAll(keepingCapacity: true) }

    private struct Stencil {
        let a, b, c, d: SIMD2<Int>
        let weight: SIMD4<Float>

        init?(_ point: CGPoint) {
            let u = point.x / LootFocus.step
            let v = point.y / LootFocus.step
            guard abs(u) < 1e7, abs(v) < 1e7 else { return nil }
            let x = u.rounded(.down), y = v.rounded(.down)
            let fx = Float(u-x), fy = Float(v-y)
            a = SIMD2(Int(x), Int(y))
            b = SIMD2(Int(x)+1, Int(y))
            c = SIMD2(Int(x), Int(y)+1)
            d = SIMD2(Int(x)+1, Int(y)+1)
            weight = SIMD4((1-fx)*(1-fy), fx*(1-fy), (1-fx)*fy, fx*fy)
        }
    }

    /// The presenter submits only visible objects and its normal edge buffer.
    public mutating func register(_ point: CGPoint, hostile: Bool) {
        guard let s = Stencil(point) else { return }
        let ink: SIMD2<Float> = hostile ? SIMD2(0,1) : SIMD2(1,0)
        grid[s.a, default:.zero] += ink * s.weight.x
        grid[s.b, default:.zero] += ink * s.weight.y
        grid[s.c, default:.zero] += ink * s.weight.z
        grid[s.d, default:.zero] += ink * s.weight.w
    }

    /// Only common experience and scrap recede. The original ground contact,
    /// trajectory, warning coverage and size of every item are preserved.
    public func opacity(_ kind: PickupKind, at point: CGPoint, hero: CGPoint) -> CGFloat {
        guard kind == .experience || kind == .scrap, !grid.isEmpty,
              let s = Stencil(point) else { return 1 }
        let top = (grid[s.a] ?? .zero)*s.weight.x + (grid[s.b] ?? .zero)*s.weight.y
        let bottom = (grid[s.c] ?? .zero)*s.weight.z + (grid[s.d] ?? .zero)*s.weight.w
        let load = top + bottom
        func smooth(_ value: CGFloat) -> CGFloat {
            let t = max(0, min(1, value))
            return t*t*(3-2*t)
        }
        let pile = smooth((CGFloat(load.x)-1.5)/6)
        let crossfire = smooth((CGFloat(load.y)-0.25)/3)
        let near = 1 - smooth((hypot(hero.x-point.x, hero.y-point.y)-34)/58)
        let passive = 1 - (kind == .experience ? 0.44 : 0.36)*pile
        let focus = passive*(1 - crossfire*0.47)
        return focus + (1-focus)*near*0.66
    }
}
