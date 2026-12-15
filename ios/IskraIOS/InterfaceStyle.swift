import CoreGraphics
import Foundation
import IskraCore
import SwiftUI

// Use the app's selected language for authored game data stored as plain strings.
extension String {
    var gameLocalized: String {
        Bundle.main.localizedString(forKey: self, value: self, table: nil)
    }
}

// The palette follows the game's blueprint renderer and keeps action and map colors distinct.
enum IskraStyle {
    static let background = Color(red: 0.036, green: 0.079, blue: 0.125)
    static let panel = Color(red: 0.078, green: 0.141, blue: 0.212)
    static let line = Color(red: 0.185, green: 0.285, blue: 0.373)
    static let cyan = Color(red: 0.399, green: 0.910, blue: 0.951)
    static let ink = Color(red: 0.911, green: 0.959, blue: 0.995)
    static let secondary = Color(red: 0.654, green: 0.749, blue: 0.814)
    static let gold = Color(red: 1.0, green: 0.797, blue: 0.487)
    static let danger = Color(red: 1.0, green: 0.456, blue: 0.515)
    static let buttonText = Color(red: 0.023, green: 0.134, blue: 0.173)

    static func elapsed(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        let leftoverSeconds = whole % 60
        return "\(whole / 60):\(leftoverSeconds < 10 ? "0" : "")\(leftoverSeconds)"
    }
}

struct BlueprintGrid: View {
    var accent: Color = IskraStyle.cyan

    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 24
            var lines = Path()
            for x in stride(from: size.width / 2, through: 0, by: -spacing) {
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for x in stride(from: size.width / 2 + spacing, through: size.width, by: spacing) {
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat.zero, through: size.height, by: spacing) {
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(IskraStyle.line.opacity(0.42)), lineWidth: 0.5)

            let diameter = min(size.width * 0.72, size.height * 0.70)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let bounds = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
            let ring = Path(ellipseIn: bounds)
            context.stroke(ring, with: .color(accent.opacity(0.23)), style: StrokeStyle(lineWidth: 1, dash: [4, 7]))
            context.stroke(Path(ellipseIn: bounds.insetBy(dx: 8, dy: 8)), with: .color(accent.opacity(0.15)), lineWidth: 1)

            let baseline = size.height * 0.82
            var guides = Path()
            guides.move(to: CGPoint(x: center.x - diameter * 0.72, y: baseline))
            guides.addLine(to: CGPoint(x: center.x + diameter * 0.72, y: baseline))
            guides.move(to: CGPoint(x: center.x, y: 14))
            guides.addLine(to: CGPoint(x: center.x, y: size.height - 14))
            context.stroke(guides, with: .color(accent.opacity(0.20)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .background {
            RadialGradient(colors: [accent.opacity(0.09), IskraStyle.background], center: .center, startRadius: 12, endRadius: 270)
        }
        .accessibilityHidden(true)
    }
}

/// The two highlights follow the actual rounded perimeter. No detached
/// right-angle overlays or glow around ordinary secondary actions.
private struct BlueprintPanel: ViewModifier {
    let tint: Color
    let radius: CGFloat

    func body(content: Content) -> some View {
        let surface = RoundedRectangle(cornerRadius: radius, style: .circular)
        content
            .background {
                surface.fill(IskraStyle.background.opacity(0.96))
                    .overlay { surface.fill(tint.opacity(0.045)) }
                    .overlay { surface.strokeBorder(IskraStyle.line, lineWidth: 1) }
                    .overlay {
                        Canvas { context, size in
                            let inset: CGFloat = 0.75
                            let w = size.width - 2 * inset, h = size.height - 2 * inset
                            guard min(w, h) > 2 else { return }
                            let r = min(radius - inset, min(w, h) * 0.5)
                            guard r > 0 else { return }
                            let tail = min(9, max(0, min(w, h) * 0.5 - r))
                            context.translateBy(x: inset, y: inset)
                            var edges = Path()
                            edges.move(to: CGPoint(x: 0, y: r + tail))
                            edges.addArc(tangent1End: .zero, tangent2End: CGPoint(x: r + tail, y: 0), radius: r)
                            edges.addLine(to: CGPoint(x: r + tail, y: 0))
                            edges.move(to: CGPoint(x: w, y: h - r - tail))
                            edges.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w - r - tail, y: h), radius: r)
                            edges.addLine(to: CGPoint(x: w - r - tail, y: h))
                            context.stroke(edges, with: .color(tint.opacity(0.78)),
                                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    func blueprintPanel(tint: Color = IskraStyle.cyan, radius: CGFloat = 12) -> some View {
        modifier(BlueprintPanel(tint: tint, radius: radius))
    }
}

/// A single outlined, folded cube for the hangar and the installed build.
struct BlueprintMark: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 24
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            let center = CGPoint.zero
            let a = CGPoint(x: 0, y: -11), b = CGPoint(x: 10, y: -6)
            let c = CGPoint(x: 10, y: 5), d = CGPoint(x: 0, y: 11)
            let e = CGPoint(x: -10, y: 5), f = CGPoint(x: -10, y: -6)
            for (facet, strength) in [([a,b,center,f],0.34), ([f,center,d,e],0.17), ([center,b,c,d],0.06)] {
                var outline = Path()
                outline.addLines(facet)
                outline.closeSubpath()
                context.fill(outline, with: .color(IskraStyle.cyan.opacity(strength)))
                context.stroke(outline, with: .color(IskraStyle.cyan),
                               style: StrokeStyle(lineWidth: 1.65, lineJoin: .round))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct PrimaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.bold))
            .foregroundStyle(IskraStyle.buttonText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [Color(red: 0.61, green: 0.97, blue: 1), IskraStyle.cyan],
                                         startPoint: .top, endPoint: .bottom))
                    .opacity(isEnabled ? (configuration.isPressed ? 0.77 : 1) : 0.48)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct PanelAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? IskraStyle.ink : IskraStyle.secondary)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(configuration.isPressed ? IskraStyle.line : IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(IskraStyle.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct IconAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(IskraStyle.ink)
            .frame(width: 44, height: 44)
            .background(configuration.isPressed ? IskraStyle.line : IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(IskraStyle.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct InterfaceMeter: View {
    let progress: Double
    let color: Color
    var thickness: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(IskraStyle.line)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(color)
                        .frame(width: proxy.size.width * min(1, max(0, progress)))
                }
        }
        .frame(height: thickness)
        .accessibilityHidden(true)
    }
}

struct TemporaryProgressNotice: View {
    var body: some View {
        Label("Сохранение недоступно. Прогресс этой сессии будет временным.", systemImage: "exclamationmark.triangle")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(IskraStyle.gold)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("temporaryProgressNotice")
    }
}

extension CGImage {
    static func iskraRGBA(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard bytes.count == width * height * 4,
              let data = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return image
    }
}

/// HUD, shop and tutorial use the resting projection of the actual field model.
/// Reserve the size of the solid only, so its light can fall outside the label.
@MainActor
struct FieldLootIcon: View {
    private static var images = [FieldLootFigure: CGImage]()
    @ScaledMetric(relativeTo: .caption) private var labelSide: CGFloat = 14
    private let figure: FieldLootFigure
    private let fixedSide: CGFloat?

    init(_ figure: FieldLootFigure, side: CGFloat? = nil) {
        self.figure = figure
        self.fixedSide = side
    }

    private var image: CGImage? {
        if let image = Self.images[figure] { return image }
        let renderer = FieldLootRenderer(figure)
        let pixels = renderer.pixels(frame: figure.restingPose)
        let image = CGImage.iskraRGBA(pixels, width: renderer.size, height: renderer.size)
        Self.images[figure] = image
        return image
    }

    var body: some View {
        let side = fixedSide ?? labelSide
        let outer = side * (figure == .experience ? 1.94 : 1.68)
        if let image {
            Image(decorative: image, scale: CGFloat(FieldLootRenderer.scale), orientation: .up)
                .resizable()
                .frame(width: outer, height: outer)
                .frame(width: side, height: side)
                .accessibilityHidden(true)
        }
    }
}
