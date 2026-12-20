/// The look selected for a chassis. Rank totals still determine its form and combat bonuses.
public struct ChassisFormAppearance: Codable, Equatable, Hashable, Sendable {
    public let family: ChassisFamily?
    public let profile: ChassisFormPath
    public let usesAutomaticFamily: Bool

    public static let automatic = Self(family: nil, profile: .a, usesAutomaticFamily: true)
    public static let base = Self(family: nil)

    public init(family: ChassisFamily?, profile: ChassisFormPath = .a, usesAutomaticFamily: Bool = false) {
        self.usesAutomaticFamily = usesAutomaticFamily
        self.family = usesAutomaticFamily ? nil : family
        self.profile = profile
    }
}

public extension ChassisBuild {
    var resolvedFormAppearance: ChassisFormAppearance {
        let family: ChassisFamily?
        if form.rawValue < ChassisForm.assault.rawValue {
            if revealsRecipeEarly && totalRanks >= 2 * Self.branchRank {
                let ready = eligibleFamilies()
                family = formAppearance.usesAutomaticFamily ? ready.first :
                    formAppearance.family.flatMap { ready.contains($0) ? $0 : nil }
            } else { family = nil }
        } else if formAppearance.usesAutomaticFamily {
            family = eligibleFamilies(includeArchived: true).first
        } else {
            family = formAppearance.family
        }
        let profile = family != nil && form.rawValue >= ChassisForm.colossus.rawValue ? formAppearance.profile : .a
        return ChassisFormAppearance(family: family, profile: profile)
    }

    /// In the source the drafting table starts with the base look and a
    /// campaign run resolves its first eligible family automatically.
    func forWorkshop() -> ChassisBuild {
        guard formAppearance.usesAutomaticFamily else { return self }
        var copy = self
        copy.setFormAppearance(.base)
        return copy
    }

    @discardableResult
    mutating func selectWorkshopFamily(_ family: ChassisFamily?) -> Bool {
        let changedRanks = family != nil && totalRanks < ChassisForm.assault.threshold
            && setWorkshopForm(.assault)
        let next = ChassisFormAppearance(family: family, profile: formAppearance.profile)
        guard changedRanks || formAppearance != next else { return false }
        setFormAppearance(next)
        return true
    }

    @discardableResult
    mutating func setWorkshopForm(_ wanted: ChassisForm) -> Bool {
        let desired = wanted.threshold
        guard desired != totalRanks else { return false }
        var edited = self
        while edited.totalRanks != desired {
            let adding = edited.totalRanks < desired
            let candidates = edited.modules.filter { adding ? $0.rank < Self.maxRank : $0.rank > 0 }
            guard let next = candidates.min(by: { adding ? $0.rank < $1.rank : $0.rank > $1.rank }) else { return false }
            let rank = next.rank + (adding ? 1 : -1)
            let branch = rank < Self.branchRank ? nil : (next.branch ?? next.part.chassisDefinition.activeBranches.first?.id)
            guard let fitted = ChassisModule(part: next.part, rank: rank, branch: branch, variant: next.variant, finish: next.finish)
                ?? ChassisModule(part: next.part, rank: rank, branch: branch, finish: next.finish) else { return false }
            edited.fit(fitted)
        }
        self = edited
        return true
    }

    @discardableResult
    mutating func selectFormProfile(_ profile: ChassisFormPath) -> Bool {
        guard form.rawValue >= ChassisForm.colossus.rawValue, resolvedFormAppearance.family != nil,
              formAppearance.profile != profile else { return false }
        setFormAppearance(ChassisFormAppearance(family: formAppearance.family, profile: profile,
                                                usesAutomaticFamily: formAppearance.usesAutomaticFamily))
        return true
    }
}

public extension Battle {
    @discardableResult
    func selectChassisFamily(_ family: ChassisFamily) -> Bool {
        guard let build = chassisBuild, build.revealsRecipeEarly || build.form.rawValue >= ChassisForm.assault.rawValue,
              build.resolvedFormAppearance.family != family,
              build.eligibleFamilies(includeArchived: true).contains(family) else { return false }
        let selected = replaceChassisFormAppearance(ChassisFormAppearance(family: family))
        if selected { recordCheckpointCommand(.family(family)) }
        return selected
    }

    @discardableResult
    func selectChassisFormProfile(_ profile: ChassisFormPath) -> Bool {
        guard var build = chassisBuild, build.selectFormProfile(profile) else { return false }
        let selected = replaceChassisFormAppearance(build.formAppearance)
        if selected { recordCheckpointCommand(.formProfile(profile)) }
        return selected
    }
}
