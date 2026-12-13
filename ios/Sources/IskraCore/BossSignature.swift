struct SignatureField {
    let duration: Double
    var slow = 0.0
    var pull = 0.0
    var damageScale = 0.0
    var kind = BattleTelegraphKind.cryoField
}

struct SignatureMark {
    let shape: AttackShape
    var hits = true
    var field: SignatureField?
    var egg: CryoEgg?
    var reinforcement: EnemyKind?
    var grounded = false
    var sweeps = false
    var sourceUnit: Int?
    var cue: BattleTelegraphKind?
}

struct BossSignature {
    var beats: [[SignatureMark]]
    var interval = 0.0
    var impactDuration = 0.23
    var damageScale = 0.92
    var slide = 0.0
    var frontGuard = false
    var beat = 0
    var struck = false
    var eggs = [Int]()
    var hatched = false
    var grounded = false
    var parried = false
    var struckPass: Int?
    var tether: HiveSpiderTetherState?
    var lastAim: BattlePoint?
    var rotatesCoreBeams = false
    var rustMove: RustBossMove?
    var dockkeeperShutterPair: RustBossCombat.ShutterPair?
    var rustHeading = 0.0
    var rustEmissions = 0
    var supplementalMove: SupplementalBossMove?
    var campaignFollowUp: CampaignBossFollowUp?
    var completionCooldown: Double?
    var rotationDirection = 1.0
}
