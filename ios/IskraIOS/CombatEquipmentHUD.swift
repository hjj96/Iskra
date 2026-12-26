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
        let groups = WeaponCycleGroup.grouped(weapons)
        if !groups.isEmpty {
            ViewThatFits(in: .horizontal) {
                row(groups, width: 27)
                row(groups, width: 24)
                row(groups, width: 21)
                row(groups, width: 21, limit: 5)
                row(groups, width: 21, limit: 4)
                row(groups, width: 21, limit: 3)
                row(groups, width: 21, limit: 2)
                row(groups, width: 21, limit: 1)
            }
            .allowsHitTesting(false)
            .accessibilityIdentifier("combatEquipment")
        }
    }

    private func row(_ groups: [WeaponCycleGroup], width: CGFloat, limit: Int = 6) -> some View {
        let visible = groups.count > limit ? limit - 1 : groups.count
        let hidden = groups.dropFirst(visible).flatMap(\.members)
        return HStack(spacing: 2) {
            ForEach(groups.prefix(visible)) { group in
                weaponBadge(group, width: width)
            }
            if !hidden.isEmpty {
                Text("+\(hidden.count)")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(IskraStyle.cyan)
                    .frame(minWidth: width, minHeight: width + 4)
                    .accessibilityLabel("Другие модули")
                    .accessibilityValue(hidden.map { description(for: $0) }.joined(separator: ". "))
            }
        }
        .padding(4)
        .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 8, style: .circular))
        .fixedSize(horizontal: true, vertical: true)
    }

    private func weaponBadge(_ group: WeaponCycleGroup, width: CGFloat) -> some View {
        let mount = group.mount
        let rarity = mount.variantDefinition?.rarity
        let tint = rarity.map { Color(hex: $0.colorHex) } ?? IskraStyle.cyan
        let repeated = group.members.count > 1
        return VStack(spacing: 2) {
            HStack(spacing: 1) {
                CombatWeaponMark(mount: mount, tint: tint, width: width, canEvolve: group.canEvolve)
                if repeated {
                    Text(verbatim: "×\(group.members.count)")
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .foregroundStyle(tint)
                        .frame(width: 20, height: width)
                        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
                }
            }
            HStack(spacing: 2) {
                ForEach(group.members) { readout in
                    InterfaceMeter(progress: Double(readout.chargeTenths) / 10,
                                   color: readout.phase == .charging ? IskraStyle.gold : tint, thickness: 2)
                        .opacity(readout.phase == .passive ? 0 : 1)
                }
            }
        }
        .frame(width: width + (repeated ? 21 : 0))
        .accessibilityRepresentation {
            ForEach(group.members) { readout in
                Text(verbatim: description(for: readout))
            }
        }
    }

    private func description(for readout: WeaponCycleReadout) -> String {
        let mount = readout.mount
        let status: String = switch readout.phase {
        case .passive: String(localized: "Установлено")
        case .ready: String(localized: "Готово")
        case .charging: String(localized: "Заряжается")
        case .active: String(localized: "В работе")
        case .cooldown: String(localized: "Перезарядка, готовность \(readout.chargeTenths * 10) процентов")
        }
        let rank = mount.evolution == nil ? String(localized: "Уровень \(mount.level)") : String(localized: "Эволюция")
        return [mount.displayName.gameLocalized, mount.slot.displayName.gameLocalized, rank,
                mount.variantDefinition?.rarity.displayName.gameLocalized, status,
                readout.canEvolve ? String(localized: "Доступна эволюция") : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

struct ChassisModuleReadout: View {
    let chassis: ChassisBuild?

    var body: some View {
        if let chassis, !chassis.modules.isEmpty {
            DisclosureGroup("Детали шасси") {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 9) {
                        ForEach(chassis.modules, id: \.part) { module in
                            moduleBadge(module)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .padding(.top, 6)
            }
            .font(.subheadline.weight(.semibold))
            .tint(IskraStyle.cyan)
            .accessibilityIdentifier("pausedChassisModules")
        }
    }

    private func moduleBadge(_ module: ChassisModule) -> some View {
        let branch = module.chassisBranch
        let tint = module.edition?.rarity.colorHex ?? branch?.colorHex
        let accent = tint.map { Color(hex: $0) } ?? IskraStyle.secondary
        let roman = ["0", "I", "II", "III", "IV", "V"][min(5, max(0, module.rank))]
        return VStack(spacing: 4) {
            EquipmentBadge(icon: "module-icon-\(module.part.rawValue)", fallback: "cpu", rank: roman,
                           symbol: nil, tint: accent, width: 39, rarity: module.edition?.rarity)
            Text(module.part.displayName)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(IskraStyle.secondary)
        }
        .frame(minWidth: 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(branch?.name ?? module.part.displayName)
        .accessibilityValue(["МК-\(roman)", module.edition?.rarity.displayName].compactMap { $0 }.joined(separator: ", "))
    }
}

extension WeaponID {
    // At 20 pt the technical portrait and the level used to compete for
    // the same pixels. Give the player one silhouette per weapon family.
    var equipmentMark: String { "equipment-mark-" + rawValue }
}

private struct CombatWeaponMark: View {
    let mount: EquippedWeapon
    let tint: Color
    let width: CGFloat
    let canEvolve: Bool

    var body: some View {
        let marks = mount.variantDefinition?.rarity.badgeMarkCount ?? 0
        VStack(spacing: 0) {
            Image.mark(mount.iconName)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: width - 3, height: width - 3)
            HStack(spacing: 1) {
                if mount.evolution == nil {
                    Text(verbatim: String(mount.level))
                } else {
                    Image(systemName: "star.fill")
                        .foregroundStyle(IskraStyle.gold)
                }
                if canEvolve {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 7, weight: .black))
                        .foregroundStyle(IskraStyle.gold)
                }
            }
            .font(.system(size: width >= 24 ? 10 : 9, weight: .bold, design: .monospaced))
            .foregroundStyle(IskraStyle.ink)
            .lineLimit(1)
            .frame(width: width, height: 12)
        }
        .padding(.vertical, 1)
        .frame(width: width)
        .background {
            let frame = RoundedRectangle(cornerRadius: 5, style: .circular)
            frame.fill(tint.opacity(marks > 0 ? 0.11 : 0.04))
                .overlay { frame.strokeBorder(marks > 0 ? tint.opacity(0.82) : IskraStyle.line, lineWidth: 0.8) }
        }
        .overlay(alignment: .top) {
            if marks > 0 {
                HStack(spacing: 2) {
                    ForEach(0..<marks, id: \.self) { _ in
                        Capsule().fill(tint).frame(width: 4, height: 2)
                    }
                }
            }
        }
        .accessibilityHidden(true)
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

    private var rarityMarks: Int { rarity?.badgeMarkCount ?? 0 }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(tint.opacity(rarityMarks == 0 ? 0.42 : 0.70), lineWidth: 1)
            Group {
                if let image = ModelPicture.shared.symbol(icon) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Image(systemName: fallback).font(.system(size: width - 9)).foregroundStyle(tint)
                }
            }
            .frame(width: width - 5, height: width - 5)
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
    }
}
