import IskraCore
import SwiftUI
import UIKit

extension WeaponRarity {
    var badgeMarkCount: Int {
        switch self {
        case .standard: 0
        case .rare: 1
        case .epic: 2
        case .legendary: 3
        }
    }
}

struct CombatEquipmentHUD: View {
    let weapons: [WeaponCycleReadout]

    var body: some View {
        if !weapons.isEmpty {
            ViewThatFits(in: .horizontal) {
                panel(columns: 6, width: 25)
                panel(columns: 6, width: 21)
                // Never drop a powered module or its VoiceOver status just
                // because the iPhone is narrow or has larger action labels.
                panel(columns: 3, width: 21)
                panel(columns: 2, width: 21)
            }
            .allowsHitTesting(false)
            .accessibilityIdentifier("combatEquipment")
        }
    }

    private func panel(columns: Int, width: CGFloat) -> some View {
        let groups = stride(from: 0, to: weapons.count, by: columns).map {
            weapons[$0..<min(weapons.count, $0 + columns)]
        }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(groups.indices, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(groups[row]) { weapon in weaponBadge(weapon, width: width) }
                }
            }
        }
        .padding(4)
        .background(IskraStyle.background.opacity(0.88), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(IskraStyle.line.opacity(0.78))
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private func weaponBadge(_ readout: WeaponCycleReadout, width: CGFloat) -> some View {
        let mount = readout.mount
        let rarity = mount.variantDefinition?.rarity
        let tint = rarity.map { Color(hex: $0.colorHex) } ?? IskraStyle.cyan
        let status: String = switch readout.phase {
        case .passive: "Установлено"
        case .ready: "Готово"
        case .charging: "Заряжается"
        case .active: "В работе"
        case .cooldown: "Перезарядка, готовность \(readout.chargeTenths * 10) процентов"
        }
        // Mirrored arms can share a family and a charge. Keep the original
        // spoken names and identify the physical slot only for a duplicate.
        let paired = weapons.contains { other in
            other.mount.weapon == mount.weapon && other.mount.slot != mount.slot
        }
        let progress = CGFloat(min(10, max(0, readout.chargeTenths))) / 10
        return VStack(spacing: 1) {
            EquipmentBadge(icon: mount.iconName, fallback: "scope", rank: mount.evolution == nil ? String(mount.level) : nil,
                           symbol: mount.evolution == nil ? nil : "star.fill", tint: tint, width: width,
                           rarity: rarity, evolutionReady: readout.canEvolve,
                           cooldownProgress: readout.phase == .cooldown ? progress : nil)
            cycleRail(phase: readout.phase, tint: tint, progress: progress)
                .frame(width: width, height: 3, alignment: .bottom)
                .accessibilityHidden(true)
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mount.displayName)
        .accessibilityValue([paired ? mount.slot.displayName : nil,
                             mount.evolution == nil ? "Уровень \(mount.level)" : "Эволюция",
                             rarity?.displayName, status, readout.canEvolve ? "Доступна эволюция" : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }

    // Charge is 10/10 for *all* non-cooldown states. Don't represent a
    // wind-up as a full meter. Geometry stays legible without relying on hue
    // or a flashing animation; 1 pt gap + 3 pt rail keeps the old footprint.
    @ViewBuilder
    private func cycleRail(phase: WeaponCyclePhase, tint: Color, progress: CGFloat) -> some View {
        switch phase {
        case .passive:
            Color.clear
        case .ready:
            Capsule().fill(tint).frame(height: 2)
        case .charging:
            HStack(spacing: 5) {
                Capsule().fill(IskraStyle.gold)
                Capsule().fill(IskraStyle.gold)
            }
        case .active:
            HStack(spacing: 3) {
                Capsule().fill(tint)
                Capsule().fill(IskraStyle.ink)
                Capsule().fill(tint)
            }
        case .cooldown:
            InterfaceMeter(progress: Double(progress), color: tint, thickness: 2)
        }
    }
}

struct ChassisModuleReadout: View {
    let chassis: ChassisBuild?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if let chassis, !chassis.modules.isEmpty {
            DisclosureGroup("Детали шасси") {
                moduleRack(chassis.modules)
                    .padding(.top, 6)
            }
            .font(.subheadline.weight(.semibold))
            .tint(IskraStyle.cyan)
            .accessibilityIdentifier("pausedChassisModules")
        }
    }

    @ViewBuilder
    private func moduleRack(_ modules: [ChassisModule]) -> some View {
        if size.isAccessibilitySize {
            moduleRows(modules)
        } else {
            // Fixed ideal widths prevent a clipped part from making a row
            // appear to fit. Keep the same reading order if it needs to wrap.
            ViewThatFits(in: .horizontal) {
                tileRow(modules)
                VStack(alignment: .leading, spacing: 8) {
                    tileRow(Array(modules.prefix(3)))
                    if modules.count > 3 {
                        tileRow(Array(modules.dropFirst(3)))
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                moduleRows(modules)
            }
        }
    }

    private func tileRow(_ modules: [ChassisModule]) -> some View {
        HStack(alignment: .top, spacing: 9) {
            ForEach(modules, id: \.part) { module in moduleBadge(module, inline: false) }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func moduleRows(_ modules: [ChassisModule]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(modules, id: \.part) { module in moduleBadge(module, inline: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func moduleBadge(_ module: ChassisModule, inline: Bool) -> some View {
        let branch = module.chassisBranch
        let tint = module.edition?.rarity.colorHex ?? branch?.colorHex
        let accent = tint.map { Color(hex: $0) } ?? IskraStyle.secondary
        let roman = ["0", "I", "II", "III", "IV", "V"][min(5, max(0, module.rank))]
        let part = module.part.displayName.gameLocalized
        let branchName = branch?.name.gameLocalized
        // The chosen path already exists in the spoken value. Surface it
        // in expanded details only, never on the active combat dock.
        let visibleBranch = branchName.flatMap { value -> String? in
            guard value != part, value.contains(where: { !$0.isWhitespace }) else { return nil }
            return value
        }
        let layout = inline
            ? AnyLayout(HStackLayout(alignment: .center, spacing: 8))
            : AnyLayout(VStackLayout(alignment: .center, spacing: 4))
        return layout {
            EquipmentBadge(icon: "module-icon-\(module.part.rawValue)", fallback: "cpu", rank: inline ? nil : roman,
                           symbol: nil, tint: accent, width: 39, rarity: module.edition?.rarity)
            VStack(alignment: inline ? .leading : .center, spacing: 2) {
                if inline {
                    let title = Text(part)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IskraStyle.secondary)
                    let rank = Text("МК-\(roman)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(IskraStyle.ink)
                    if visibleBranch != nil {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                title.fixedSize()
                                rank.fixedSize()
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading, spacing: 2) {
                                title
                                rank
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        title
                        rank
                    }
                } else {
                    Text(part)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(IskraStyle.secondary)
                }
                if let visibleBranch {
                    Text(visibleBranch)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IskraStyle.cyan)
                        .multilineTextAlignment(inline ? .leading : .center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 48, alignment: inline ? .leading : .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(part)
        .accessibilityValue([branchName == part ? nil : branchName, "МК-\(roman)", module.edition?.rarity.displayName.gameLocalized]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

private struct EquipmentBadge: View {
    let icon: String
    let fallback: String
    let rank: String?
    let symbol: String?
    let tint: Color
    let width: CGFloat
    let rarity: WeaponRarity?
    var evolutionReady = false
    var cooldownProgress: CGFloat? = nil

    private var rarityMarks: Int { rarity?.badgeMarkCount ?? 0 }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(tint.opacity(rarityMarks == 0 ? 0.42 : 0.70), lineWidth: 1)
            Group {
                if let image = UIImage(named: icon) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Image(systemName: fallback).font(.system(size: width - 9)).foregroundStyle(tint)
                }
            }
            .frame(width: width - 5, height: width - 5)
            .overlay(alignment: .trailing) {
                // Reveal just the art in sync with the rail. The level, rarity,
                // evolution and rim remain at full contrast above this layer.
                if let cooldownProgress {
                    Rectangle()
                        .fill(IskraStyle.background.opacity(0.44))
                        .frame(width: (width - 5) * (1 - cooldownProgress))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Group {
                if let symbol { Image(systemName: symbol) }
                else if let rank { Text(rank) }
            }
            .font(.system(size: width >= 32 ? 10 : 8, weight: .heavy, design: .monospaced))
            .foregroundStyle(IskraStyle.ink)
            .padding(.horizontal, 2)
            .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 2))
            .padding(1)
        }
        .frame(width: width, height: width)
        .overlay(alignment: .topLeading) {
            if rarityMarks > 0 {
                HStack(spacing: 1) {
                    ForEach(0..<rarityMarks, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 0.5)
                            .fill(tint)
                            .frame(width: 1.5, height: 4)
                    }
                }
                .padding(.horizontal, 1)
                .padding(.vertical, 1.5)
                .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 2))
                .padding(1)
            }
        }
        .overlay(alignment: .topTrailing) {
            if evolutionReady {
                Image(systemName: "chevron.up")
                    .font(.system(size: 6, weight: .black))
                    .foregroundStyle(IskraStyle.gold)
                    .frame(width: 8, height: 7)
                    .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 2))
                    .padding(1)
            }
        }
    }
}
