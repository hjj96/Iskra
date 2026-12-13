enum HiveCoreAction: Equatable {
    case signature, brood, sweep, fan
}

enum HiveCoreActivity: Equatable {
    case signature, routine
}

struct HiveCoreSweepClock {
    private(set) var elapsed = 0.0
    private(set) var rotationTime = 0.0

    var warningProgress: Double { min(1, elapsed / HiveCoreCombat.sweepWarning) }
    var readyToFire: Bool { elapsed > HiveCoreCombat.sweepWarning }
    var hasElapsed: Bool { elapsed + 1e-8 >= HiveCoreCombat.sweepWarning + HiveCoreCombat.sweepDuration }

    mutating func advance(_ dt: Double, frozen: Bool) {
        // The source expires the tell and counts through the sweep even while the machine is frozen.
        elapsed += dt
        if !frozen && readyToFire { rotationTime += dt }
    }
}

/// The sector signature interrupts the Core's independent chassis cycle.
struct HiveCoreCycle {
    let actorID: Int
    private var phase: Int
    private var signatureRemaining: Double
    private var routineRemaining = 2.5

    init(actorID: Int, phase: Int, signatureDelay: Double = 1) {
        self.actorID = actorID
        self.phase = phase
        signatureRemaining = signatureDelay
    }

    mutating func advance(_ dt: Double, phase: Int, active: HiveCoreActivity?, distance: Double,
                          startAllowed: Bool, signatureAllowed: Bool, frozen: Bool = false) -> HiveCoreAction? {
        if self.phase != phase {
            self.phase = phase
            routineRemaining = 1.4
        }
        guard active != .signature else { return nil }
        if !frozen { signatureRemaining = max(0, signatureRemaining - dt) }
        guard active == nil else { return nil }
        if !frozen, startAllowed, signatureAllowed, signatureRemaining <= 1e-8, distance <= 320 {
            signatureRemaining = MapID.hive.bossDefinition(.core).attackCooldown
            return .signature
        }
        routineRemaining = max(0, routineRemaining - dt)
        guard !frozen, startAllowed, routineRemaining <= 1e-8 else { return nil }
        switch phase {
        case 1:
            routineRemaining = 6
            return .brood
        case 2:
            routineRemaining = 2.5
            return .sweep
        default:
            routineRemaining = 2.2
            return .fan
        }
    }
}

enum HiveCoreCombat {
    static let broodCount = 10
    static let broodRadius = 60.0
    static let sweepWarning = 1.0
    static let sweepDuration = 3.2
    static let sweepRange = 720.0
    static let opticalSweepWidth = 30.0
    // Include the source's player-radius contact allowance in the displayed footprint.
    static let sweepWidth = opticalSweepWidth + 2 * Battle.playerRadius * 0.6
    static let sweepTurn = 1.1
    static let sweepSpeed = 0.85
    static let ventDuration = 1.30
    static let shieldVentDuration = 1.65
    static let ventDamage = 1.30
    static let nodeOrbitRadius = 120.0
    static let nodeOrbitSpeed = 0.9
    static let nodeOrbitTracking = 6.0
    static let nodeHitFlashDuration = 0.07
    static let nodeHitFlashCooldown = 0.14

    static func ventExposure(at progress: Double) -> Double {
        let open = min(1, max(0, progress / 0.19))
        let close = min(1, max(0, (progress - 0.78) / 0.22))
        let remainingToOpen = 1 - open
        let remainingToClose = 1 - close
        let openingEase = 1 - remainingToOpen * remainingToOpen * remainingToOpen
        let closingEase = close < 0.5 ? 4 * close * close * close : 1 - 4 * remainingToClose * remainingToClose * remainingToClose
        return openingEase * (1 - closingEase)
    }
}
