// Mesh creates paint resources while validating the geometry. Projection only
// needs the initializer signatures, so no SwiftUI or graphics SDK is required.
struct CGColor {
    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
}
struct CGGradient {
    init(colorSpace: CGColorSpace, colorComponents: [CGFloat], locations: [CGFloat], count: Int) {}
}
struct CGColorSpace {}
func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { CGColorSpace() }
