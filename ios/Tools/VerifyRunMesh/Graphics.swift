// Mesh creates paint resources while validating the geometry. Projection only
// records the pens used on each face without using SwiftUI or a graphics SDK.
struct CGColor {
    let red, green, blue, alpha: CGFloat

    var components: [CGFloat]? { [red,green,blue,alpha] }

    var css: String {
        let rgb = [red, green, blue].map { String(Int(($0 * 255).rounded())) }.joined(separator: ",")
        return "rgba(\(rgb),\(alpha))"
    }
}
struct CGGradient {
    init(colorSpace: CGColorSpace, colorComponents: [CGFloat], locations: [CGFloat], count: Int) {}
}
struct CGColorSpace {}
func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { CGColorSpace() }
