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
                row(width: 25)
                row(width: 21)
                row(width: 21, limit: 4)
                row(width: 21, limit: 3)
                row(width: 21, limit: 2)
                row(width: 21, limit: 1)
            }
            .allowsHitTesting(false)
            .accessibilityIdentifier("combatEquipment")
        }
    }

    private func row(width: CGFloat, limit: Int = 6) -> some View {
        let visible = weapons.count > limit ? limit - 1 : weapons.count
        return HStack(spacing: 2) {
            ForEach(weapons.prefix(visible)) { weapon in
                weaponBadge(weapon, width: width)
            }
            if visible < weapons.count {
                Text("+\(weapons.count - visible)")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(IskraStyle.cyan)
                    .frame(minWidth: width, minHeight: width + 4)
                    .accessibilityLabel("Другие модули")
                    .accessibilityValue(weapons.dropFirst(visible).map { $0.mount.displayName.gameLocalized }.joined(separator: ", "))
            }
        }
        .padding(4)
        .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 8))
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
        return VStack(spacing: 2) {
            EquipmentBadge(icon: mount.iconName, fallback: "scope", rank: mount.evolution == nil ? String(mount.level) : nil,
                           symbol: mount.evolution == nil ? nil : "star.fill", tint: tint, width: width,
                           rarity: rarity, evolutionReady: readout.canEvolve)
            InterfaceMeter(progress: Double(readout.chargeTenths) / 10,
                           color: readout.phase == .charging ? IskraStyle.gold : tint, thickness: 2)
                .opacity(readout.phase == .passive ? 0 : 1)
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mount.displayName)
        .accessibilityValue([mount.evolution == nil ? "Уровень \(mount.level)" : "Эволюция",
                             rarity?.displayName, status, readout.canEvolve ? "Доступна эволюция" : nil]
            .compactMap { $0 }.joined(separator: ", "))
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

private struct EquipmentBadge: View {
    let icon: String
    let fallback: String
    let rank: String?
    let symbol: String?
    let tint: Color
    let width: CGFloat
    let rarity: WeaponRarity?
    var evolutionReady = false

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
