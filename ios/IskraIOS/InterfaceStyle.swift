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

extension ReactorDrive {
    var chargeLabel: String {
        guard bonusPercent > 0 else { return "Базовая скорость заряда".gameLocalized }
        return "Заряд форсажа".gameLocalized + " +\(bonusPercent)%"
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

/// One backdrop for the hangar, the workshop and small fitting cards.
/// The model scene draws its own projected platform at the actual feet.
struct BlueprintGrid: View {
    var accent: Color = IskraStyle.cyan
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let scale = max(1, displayScale)
            let spacing: CGFloat = min(size.width, size.height) < 160 ? 18 : 24
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let nx = Int(ceil(center.x / spacing))
            let ny = Int(ceil(center.y / spacing))
            func snap(_ x: CGFloat) -> CGFloat { (floor(x * scale) + 0.5) / scale }
            var lines = Path()
            for column in -nx...nx {
                let x = snap(center.x + CGFloat(column) * spacing)
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for row in -ny...ny {
                let y = snap(center.y + CGFloat(row) * spacing)
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(IskraStyle.line.opacity(0.39)), lineWidth: 1 / scale)
            // Leave the central silhouette clear, even between separated parts.
            let edge = Int(floor((center.x - 12) / spacing))
            let end = Int(floor((center.y - 12) / spacing))
            guard edge >= 3, end >= 3 else { return }
            var marks = Path()
            for sign in [-1, 1] {
                let x = snap(center.x + CGFloat(sign * edge) * spacing)
                let y = snap(center.y + CGFloat(sign * end) * spacing)
                for other in [-1, 1] {
                    let v = snap(center.y + CGFloat(other * (end - 1)) * spacing)
                    marks.move(to: CGPoint(x: x - 3.5, y: v))
                    marks.addLine(to: CGPoint(x: x + 3.5, y: v))
                    marks.move(to: CGPoint(x: x, y: v - 3.5))
                    marks.addLine(to: CGPoint(x: x, y: v + 3.5))
                }
                marks.move(to: CGPoint(x: center.x, y: y - 3))
                marks.addLine(to: CGPoint(x: center.x, y: y + 3))
            }
            context.stroke(marks, with: .color(accent.opacity(0.32)), lineWidth: 0.85)
        }
        .background {
            RadialGradient(colors: [accent.opacity(0.065), .clear], center: .center, startRadius: 8, endRadius: 220)
                .background(IskraStyle.background)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A control has a single perimeter. The more prominent pair of highlighted
/// corners is reserved for the surrounding information panel.
struct BlueprintControlSurface: View {
    var radius: CGFloat = 10
    var selected = false
    var pressed = false
    var quiet = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let surface = RoundedRectangle(cornerRadius: radius, style: .circular)
        let active = pressed && enabled
        let strength = contrast == .increased
        let outline = selected || active ? IskraStyle.cyan : strength ? IskraStyle.secondary : IskraStyle.line
        let fill = selected ? IskraStyle.cyan.opacity(active ? 0.24 : 0.13)
            : active ? IskraStyle.line : IskraStyle.panel.opacity(quiet ? 0.72 : 1)
        surface.fill(fill)
            .overlay {
                surface.strokeBorder(outline.opacity(strength || selected || active ? 1 : quiet ? 0.76 : 0.96),
                                     lineWidth: selected || strength ? 1.25 : 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct BlueprintTileAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { BlueprintControlSurface(pressed: configuration.isPressed, quiet: true) }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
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
                let outline = RoundedRectangle(cornerRadius: 12, style: .circular)
                outline.fill(IskraStyle.cyan)
                    .overlay { outline.strokeBorder(IskraStyle.ink.opacity(0.65), lineWidth: 1) }
                    .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1) : 0.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .circular))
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
            .background { BlueprintControlSurface(pressed: configuration.isPressed) }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
    }
}

struct IconAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(IskraStyle.ink)
            .frame(width: 44, height: 44)
            .background { BlueprintControlSurface(pressed: configuration.isPressed) }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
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
                .clipShape(Capsule())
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
