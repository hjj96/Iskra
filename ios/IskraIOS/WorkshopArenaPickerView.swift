import Foundation
import IskraCore
import SwiftUI

@MainActor
struct WorkshopArenaPickerView: View {
    let launch: (SupplementalSectorID) -> Void

    @State private var selected = SupplementalSectorID.foundry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        let arena = selected.definition
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if dynamicTypeSize.isAccessibilitySize { arenaPicker.pickerStyle(.menu) }
                    else { arenaPicker.pickerStyle(.segmented) }
                    Text(arena.name)
                        .font(.headline.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("workshopArenaTitle")
                    Text("Заберите груз и активируйте маяк.")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                    WorkshopArenaPreview(arena: arena)
                        .frame(height: 212)
                    VStack(alignment: .leading, spacing: 7) {
                        Label(arena.route.beaconName, systemImage: "diamond.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(IskraStyle.secondary)
                        Label("Груз", systemImage: "square.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(IskraStyle.gold)
                    }
                    Text(guidance)
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("workshopArenaGuidance")
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)

            Button("В бой", action: { launch(selected) })
                .buttonStyle(PrimaryAction())
                .accessibilityHint(arena.name)
                .accessibilityIdentifier("launchWorkshopArena-\(selected.rawValue)")
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { headingFocused = true }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Арены полигона")
                .font(.title2.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("workshopArenaPicker")
                .accessibilityFocused($headingFocused)
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(IconAction())
                .accessibilityLabel("Закрыть")
                .accessibilityIdentifier("closeWorkshopArenas")
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
        .padding(.top, 21)
    }

    private var arenaPicker: some View {
        Picker("Арена", selection: $selected) {
            ForEach(SupplementalSectorID.allCases) { arena in
                Text(arena == .foundry ? "Литейная" : "Док").tag(arena)
            }
        }
        .accessibilityIdentifier("workshopArenaChoices")
    }

    private var guidance: String {
        switch selected {
        case .foundry: "Заштрихованная половина плиты скоро ударит. Перейдите за шов или выйдите за обод."
        case .dock: "Створки перекрывают проходы по очереди. Выберите открытый проход или обойдите створки сбоку."
        }
    }
}

/// A schematic in the same coordinate system as the playable arena.
private struct WorkshopArenaPreview: View {
    let arena: SupplementalSectorDefinition

    var body: some View {
        Canvas { context, size in
            let route = arena.route
            let projection = RouteProjection(route: route, size: size)
            let hazardColor = Color(hex: arena.hazard.accentHex)
            context.stroke(grid(size), with: .color(Color(hex: arena.palette.gridMajorHex).opacity(0.65)))
            for hazard in hazardOutline(projection) {
                context.fill(hazard, with: .color(hazardColor.opacity(0.18)))
                context.stroke(hazard, with: .color(hazardColor.opacity(0.82)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            if case .inductionPlate(let radius, _, _, _, let heading, _) = arena.hazard.geometry {
                let center = arena.hazard.center
                let dx = cos(heading) * radius, dy = sin(heading) * radius
                let seam = [Vector2(x: center.x - dx, y: center.y - dy), Vector2(x: center.x + dx, y: center.y + dy)]
                context.stroke(projectedPath(seam, projection), with: .color(hazardColor.opacity(0.82)), lineWidth: 1)
            }
            for obstacle in route.obstacles {
                let outline = obstacleOutline(obstacle, projection)
                context.fill(outline, with: .color(Color(hex: arena.palette.structureHex).opacity(0.24)))
                context.stroke(outline, with: .color(Color(hex: arena.palette.structureHex).opacity(0.62)), lineWidth: 0.75)
            }
            let start = projection.point(route.safePath.first ?? .zero)
            context.fill(Path(ellipseIn: CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6)),
                         with: .color(IskraStyle.cyan))
            let cargo = projection.point(route.cache)
            context.fill(Path(CGRect(x: cargo.x - 3.5, y: cargo.y - 3.5, width: 7, height: 7)),
                         with: .color(IskraStyle.gold))
            context.fill(diamond(at: projection.point(route.beacon)), with: .color(IskraStyle.ink))
        }
        .background(Color(hex: arena.palette.groundHex))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(hex: arena.palette.gridMajorHex), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }

    private func hazardOutline(_ projection: RouteProjection) -> [Path] {
        let center = arena.hazard.center
        switch arena.hazard.geometry {
        case .inductionPlate(let radius, _, _, _, _, _):
            return [Path(ellipseIn: projection.rect(center: center, halfWidth: radius, halfDepth: radius))]
        case .dockShutters(let offset, let halfWidth, let halfDepth, _, _):
            return [-offset, offset].map { x in
                Path(projection.rect(center: Vector2(x: center.x + x, y: center.y), halfWidth: halfWidth, halfDepth: halfDepth))
            }
        }
    }

    private func obstacleOutline(_ obstacle: SupplementalSectorObstacle, _ projection: RouteProjection) -> Path {
        switch obstacle.shape {
        case .circle(let radius):
            return Path(ellipseIn: projection.rect(center: obstacle.position, halfWidth: radius, halfDepth: radius))
        case .rectangle(let halfWidth, let halfDepth):
            return Path(projection.rect(center: obstacle.position, halfWidth: halfWidth, halfDepth: halfDepth))
        case .posts(let radius, let halfSpan):
            return Path { path in
                for x in [-halfSpan, halfSpan] {
                    let center = Vector2(x: obstacle.position.x + x, y: obstacle.position.y)
                    path.addEllipse(in: projection.rect(center: center, halfWidth: radius, halfDepth: radius))
                }
            }
        }
    }

    private func projectedPath(_ points: [Vector2], _ projection: RouteProjection) -> Path {
        Path { path in
            guard let start = points.first else { return }
            path.move(to: projection.point(start))
            for point in points.dropFirst() { path.addLine(to: projection.point(point)) }
        }
    }

    private func diamond(at center: CGPoint) -> Path {
        Path { path in
            path.move(to: CGPoint(x: center.x, y: center.y - 5))
            path.addLine(to: CGPoint(x: center.x + 5, y: center.y))
            path.addLine(to: CGPoint(x: center.x, y: center.y + 5))
            path.addLine(to: CGPoint(x: center.x - 5, y: center.y))
            path.closeSubpath()
        }
    }

    private func grid(_ size: CGSize) -> Path {
        Path { path in
            for x in stride(from: CGFloat(18), to: size.width, by: 18) {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(18), to: size.height, by: 18) {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
    }

    private struct RouteProjection {
        let scale: CGFloat
        let origin: CGPoint

        init(route: SupplementalSectorRoute, size: CGSize) {
            let points = route.safePath + route.shortcutPaths.flatMap { $0 } + route.obstacles.map(\.position) + [route.cache, route.beacon]
            let xs = points.map(\.x), ys = points.map(\.y)
            let left = (xs.min() ?? 0) - 48, right = (xs.max() ?? 0) + 48
            let bottom = (ys.min() ?? 0) - 20, top = (ys.max() ?? 0) + 20
            scale = min(max(0, size.width - 18) / CGFloat(right - left), max(0, size.height - 18) / CGFloat(top - bottom))
            origin = CGPoint(x: size.width / 2 - CGFloat((left + right) / 2) * scale,
                             y: size.height / 2 + CGFloat((top + bottom) / 2) * scale)
        }

        func point(_ position: Vector2) -> CGPoint {
            CGPoint(x: origin.x + CGFloat(position.x) * scale, y: origin.y - CGFloat(position.y) * scale)
        }

        func rect(center: Vector2, halfWidth: Double, halfDepth: Double) -> CGRect {
            let projected = point(center)
            let dx = CGFloat(halfWidth) * scale, dy = CGFloat(halfDepth) * scale
            return CGRect(x: projected.x - dx, y: projected.y - dy, width: dx * 2, height: dy * 2)
        }
    }
}
