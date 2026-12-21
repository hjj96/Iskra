import AVFoundation
import IskraCore
import UIKit

/// Audio follows actual combat events. AVAudioSession's ambient category respects Silent Mode.
@MainActor
final class BattleFeedback {
    private var previousHUD: BattleHUD?
    private var phase: BattlePhase = .playing
    private var dashing = false
    private var inDashPose = false
    private var phaseBlinkStartedAt: Double?
    private var spiderLeapDash = false
    private var latestSpiderTouchdown = -Double.infinity
    private var overdriven = false
    private var chargeElapsed: Double?
    private var previousAssembly: ChassisAssembly?
    private var newestAssemblyCommit = -1
    private var pausedAssemblyCue: (cue: Cue, offset: TimeInterval)?
    private var suspended = false
    private var newestShot = -1
    private var newestWebGlob = -1
    private var newestRailEffect = -1
    private var newestRocketPulse = -1
    private var newestBatteryEffect = -1
    private var lastBatteryCue = [Cue: Double]()
    private var newestBossEvent = -1
    private var lastHiveCoreNodeBreak = -Double.infinity
    private var lastRocketCue = [Cue: Double]()
    private var lastRailCharge = -Double.infinity
    private var lastRailFire = -Double.infinity
    private var lastFlame = -Double.infinity
    private var newestManeuver = 0
    private var lastHit: Double = -.infinity
    private var lastGem: Double = -.infinity
    private var newestReaction = -1
    private var lastReaction: Double = -.infinity
    private var bossWindup = false
    private var effectsVolume = Float(GameSettings.defaultEffectsVolume)
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private let notification = UINotificationFeedbackGenerator()
    private var sounds: [Cue: [AVAudioPlayer]] = [:]

    func prepare() {
        guard sounds.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        sounds = Dictionary(uniqueKeysWithValues: Cue.allCases.compactMap { cue in
            guard let asset = NSDataAsset(name: "sound-\(cue.assetName)") else { return nil }
            let voices = (0..<cue.voiceCount).compactMap { _ -> AVAudioPlayer? in
                guard let audio = try? AVAudioPlayer(data: asset.data) else { return nil }
                audio.volume = gain(for: cue)
                audio.prepareToPlay()
                return audio
            }
            return voices.isEmpty ? nil : (cue, voices)
        })
    }

    func setVolume(_ value: Double) {
        let next = Float(value)
        guard effectsVolume != next else { return }
        effectsVolume = next
        for (cue, players) in sounds {
            let gain = gain(for: cue)
            for audio in players { audio.volume = gain }
        }
    }

    private func gain(for cue: Cue) -> Float {
        effectsVolume * (bossWindup && cue.isBattery ? 0.41 : 1)
    }

    private func protectWarning(_ protects: Bool) {
        guard bossWindup != protects else { return }
        bossWindup = protects
        for (cue, players) in sounds where cue.isBattery {
            let level = gain(for: cue)
            for audio in players { audio.setVolume(level, fadeDuration: protects ? 0.04 : 0.15) }
        }
    }

    func setSuspended(_ suspended: Bool) {
        guard self.suspended != suspended else { return }
        self.suspended = suspended
        if suspended {
            for audio in sounds.values.joined() where audio.isPlaying { audio.stop() }
        } else if let pausedAssemblyCue {
            play(pausedAssemblyCue.cue, from: pausedAssemblyCue.offset)
        } else if let chargeElapsed {
            // An OS interruption can stop playback before the view receives its inactive phase.
            play(.overdrive, from: chargeElapsed)
        }
    }

    func hammerDriveInstalled() {
        impact.impactOccurred(intensity: 0.72)
        if !suspended { play(.land) }
    }

    func observe(snapshot: BattleSnapshot) {
        let hud = snapshot.hud
        protectWarning(hud.bossCue?.stage == .wind)
        let shot = snapshot.playerShot
        let transition = snapshot.overdriveTransitionElapsed
        let webGlob = snapshot.webGlobFlights.max(by: { $0.id < $1.id })?.id
        let blink = snapshot.phaseBlinkSplit?.startedAt
        let blinkStarted = blink != nil && blink != phaseBlinkStartedAt
        let blinkSettled = blink == nil && phaseBlinkStartedAt != nil
        let playsCombatCues = !suspended && previousHUD != nil && snapshot.phase == .playing
        let startedDashPose = snapshot.isDashPoseActive && (!inDashPose || (snapshot.isDashing && !dashing))
        let isSpiderLeapDash = startedDashPose
            ? snapshot.chassis?.hasBranch(.legs, .c, minimumRank: 5) == true : spiderLeapDash
        defer {
            observeRail(in: snapshot, audible: playsCombatCues)
            observeRockets(in: snapshot, audible: playsCombatCues)
            observeBatteries(in: snapshot, audible: playsCombatCues)
            observeBossEvents(in: snapshot, audible: playsCombatCues)
            previousHUD = hud
            phase = snapshot.phase
            dashing = snapshot.isDashing
            inDashPose = snapshot.isDashPoseActive
            phaseBlinkStartedAt = blink
            spiderLeapDash = snapshot.isDashPoseActive && isSpiderLeapDash
            overdriven = snapshot.isOverdriven
            chargeElapsed = transition
            if let shot { newestShot = max(newestShot, shot.id) }
            if let webGlob { newestWebGlob = max(newestWebGlob, webGlob) }
        }
        if let field = snapshot.evolutionPose, field.activation > newestManeuver {
            newestManeuver = field.activation
            if playsCombatCues, snapshot.chassisAssembly == nil, !field.extraDash {
                switch field.move {
                case .fort: play(.couplingLock)
                case .serpent: play(.reaperSwing)
                case .trapper, .lighthouse: play(.couplingPair)
                case .lancet: play(.pulseNeedle)
                case .carousel, .interceptor: break // Already announced by boost and landing.
                }
            }
        }
        observeSpiderTouchdown(in: snapshot, audible: playsCombatCues)
        observeAssembly(in: snapshot, audible: !suspended && previousHUD != nil)
        guard !suspended, let previousHUD else { return }
        let bossDefeated = hud.bossesDefeated > previousHUD.bossesDefeated
        if bossDefeated { play(.bossBreak) }
        if snapshot.phase != phase {
            switch snapshot.phase {
            case .victory:
                play(.victory)
                notification.notificationOccurred(.success)
                return
            case .defeated:
                play(.defeat)
                notification.notificationOccurred(.error)
                return
            case .choosingUpgrade:
                play(.level)
                notification.notificationOccurred(.success)
                return
            case .playing, .withdrawn: break
            }
        }
        guard snapshot.phase == .playing else { return }
        if transition != nil && chargeElapsed == nil { play(.overdrive) }
        if overdriven, !snapshot.isOverdriven, chargeElapsed == nil, transition == nil,
           phase == .playing, hud.elapsed > previousHUD.elapsed {
            play(.overdriveEnd)
        }
        let dashStarted = snapshot.isDashing && !dashing
        if dashStarted { play(.dash) }
        if blinkStarted { play(.phaseBlink) }
        if blinkSettled || (inDashPose && !snapshot.isDashPoseActive && !isSpiderLeapDash && !blinkStarted) {
            play(.land)
        }
        if !bossDefeated, hud.scrap > previousHUD.scrap { play(.scrap) }
        if hud.health > previousHUD.health, hud.maxHealth == previousHUD.maxHealth { play(.repair) }
        if hud.experienceProgress > previousHUD.experienceProgress, hud.elapsed - lastGem >= 0.065 {
            lastGem = hud.elapsed
            play(.gem)
        }
        if hud.boss != nil, hud.boss != previousHUD.boss {
            play(.warning)
            notification.notificationOccurred(.warning)
        } else if snapshot.isOverdriven && !overdriven {
            impact.impactOccurred(intensity: 0.9)
        } else if dashStarted || blinkStarted {
            impact.impactOccurred(intensity: 0.55)
        } else if hud.health < previousHUD.health, hud.elapsed - lastHit >= 0.18 {
            lastHit = hud.elapsed
            play(.hit)
            impact.impactOccurred(intensity: 0.4)
        }
        if let core = snapshot.hiveCorePose, let transition = hud.bossTransition,
           transition.kind == .reconfigure, transition.actorID == core.actorID,
           hud.bossPhase > previousHUD.bossPhase {
            play(.warning)
            play(.corePhaseBoom)
        }
        if let shot, shot.id > newestShot, shot.weapon != .missiles,
           shot.weapon != .beltgun, shot.weapon != .volt,
           snapshot.visualTime - shot.time <= 0.12 {
            let upgraded = shot.slot.flatMap { snapshot.loadout?[$0]?.evolution }
            if shot.weapon != .blaster || upgraded == nil { play(.shot) }
        }
        let webVolleyStarted = (webGlob ?? -1) > newestWebGlob
        let flamerActive = transition == nil && snapshot.weaponCycles.contains { $0.mount.weapon == .flamer && $0.phase == .active }
        let twinFlameActive = hud.bossCue?.stage == .active && hud.bossCue?.twinWeapon == .flame
        if webVolleyStarted || flamerActive || twinFlameActive { playFlame(at: snapshot.visualTime) }
        if let cue = hud.bossCue,
           cue.stage != previousHUD.bossCue?.stage || cue.beat != previousHUD.bossCue?.beat {
            let skipsGenericAttackCues = cue.usesDockkeeperShutterSound || cue.usesReaperRoutineSound
                || cue.usesWardenPulseSound || cue.usesMatriarchLeapSound || cue.usesTunnelEaterLungeSound
                || cue.suppressesHiveCoreWindAndFireSound
            switch cue.stage {
            case .wind:
                if ((cue.beat ?? 1) == 1 || cue.twinWeapon != nil) && !skipsGenericAttackCues { play(.bossWind) }
            case .active:
                if cue.twinWeapon == .cryo {
                    play(.reactionFreeze)
                } else if cue.twinWeapon == nil && !webVolleyStarted && !cue.usesHiveBaySound && !skipsGenericAttackCues {
                    play(cue.usesRailSound ? .bossRail : .bossImpact)
                }
            case .recover:
                let playsOpening = !cue.usesMatriarchLeapSound || snapshot.bossPose?.variant == .colonySpiderLeap
                if hud.bossVulnerable && !cue.usesHiveBaySound && playsOpening { play(.land) }
            }
        }
        if let pulse = snapshot.statusReactions.last, pulse.id > newestReaction {
            newestReaction = pulse.id
            if snapshot.visualTime - pulse.impactTime <= 0.18, snapshot.visualTime - lastReaction >= 0.14 {
                lastReaction = snapshot.visualTime
                switch pulse.reaction {
                case .thermo: play(.reactionThermo)
                case .plasma, .short: play(.reactionZap)
                case .thermite: playFlame(at: snapshot.visualTime)
                case .superconductor: play(.reactionFreeze)
                case .brittle:
                    play(.land)
                    play(.reactionFreeze)
                }
            }
        }
    }

    private func observeSpiderTouchdown(in snapshot: BattleSnapshot, audible: Bool) {
        guard let touchdown = snapshot.spiderGait?.touchdownAt, touchdown > latestSpiderTouchdown else { return }
        latestSpiderTouchdown = touchdown
        let resolved = snapshot.phase == .choosingUpgrade || snapshot.phase == .defeated || snapshot.phase == .victory
        let resolvedFromPlay = !suspended && previousHUD != nil && phase == .playing && resolved
        let age = snapshot.hud.elapsed - touchdown
        guard audible || resolvedFromPlay, age >= 0, age <= 0.12 else { return }
        play(.bossImpact)
    }

    private func observeRail(in snapshot: BattleSnapshot, audible: Bool) {
        let before = newestRailEffect
        for effect in snapshot.weaponEffects where effect.id > before && effect.weapon == .rail {
            newestRailEffect = max(newestRailEffect, effect.id)
            guard audible, snapshot.visualTime - effect.time <= 0.12 else { continue }
            switch effect.kind {
            case .warning where effect.usesMountedOrigin:
                if effect.time - lastRailCharge >= 0.1 - 1e-8 {
                    lastRailCharge = effect.time
                    play(.railCharge)
                }
            case .beam,
                 .blast where effect.evolution == .lance:
                if effect.time - lastRailFire >= 0.06 - 1e-8 {
                    lastRailFire = effect.time
                    play(.railFire)
                }
            default: break
            }
        }
    }

    private func playFlame(at time: Double) {
        guard time - lastFlame >= 0.09 - 1e-8 else { return }
        lastFlame = time
        play(.reactionFlame)
    }

    private func observeRockets(in snapshot: BattleSnapshot, audible: Bool) {
        let before = newestRocketPulse
        for pulse in snapshot.rocketAudioPulses where pulse.id > before {
            newestRocketPulse = max(newestRocketPulse, pulse.id)
            guard audible, snapshot.visualTime - pulse.time <= 0.12 else { continue }
            let (cue, interval): (Cue, Double) = switch pulse.cue {
            case .launch: (.rocketLaunch, 0.08)
            case .blast: (.rocketGroundImpact, 0.07)
            case .intercept: (.rocketAirImpact, 0.06)
            }
            if pulse.time - lastRocketCue[cue, default: -.infinity] >= interval - 1e-8 {
                lastRocketCue[cue] = pulse.time
                play(cue)
            }
        }
    }

    func observeInstallation(_ fitting: WeaponFitting, from previous: Double) {
        guard !suspended else { return }
        if fitting.replacesPayload && !fitting.quiet && previous < 0.18 && fitting.progress >= 0.18 {
            play(.couplingOpen)
            impact.prepare()
        }
        if !fitting.wakeSequence.isEmpty, previous < 0.65 && fitting.progress >= 0.65 {
            play(.couplingPair)
        }
        // A powered check follows the latch once. The existing antiphonal
        // cue has priority on pairs, so a new copy never plays both.
        let check = WeaponFitting.startupBegin + 0.048
        if !fitting.quiet, fitting.wakeSequence.isEmpty, previous < check, fitting.progress >= check {
            switch fitting.mount.weapon {
            case .arc, .volt, .magnet: play(.voltArc)
            case .blaster, .rail: play(.pulseNeedle)
            case .cryo: play(.reactionFreeze)
            case .flamer: play(.reactionFlame)
            case .saw, .beltgun, .cannon, .grenadeLauncher: play(.rotaryTap)
            default: break
            }
        }
        let lock = fitting.quiet ? 0.24 : 0.57
        if previous < lock && fitting.progress >= lock {
            play(.couplingLock)
            if !fitting.quiet {
                impact.impactOccurred(intensity: fitting.mount.evolution != nil ? 0.79 : fitting.replacesPayload ? 0.58 : 0.28)
            }
        }
    }

    private func observeBatteries(in snapshot: BattleSnapshot, audible: Bool) {
        let before = newestBatteryEffect
        for event in snapshot.weaponEffects where event.id > before {
            newestBatteryEffect = max(newestBatteryEffect, event.id)
            guard audible, snapshot.visualTime - event.time <= 0.12 else { continue }
            let cue: Cue
            let interval: Double
            switch (event.weapon, event.kind) {
            case (.blaster, .shot) where event.evolution == .annihilator:
                (cue, interval) = (.plasmaVolley, 0.16)
            case (.blaster, .blast) where event.evolution == .annihilator && !event.secondaryBurst:
                (cue, interval) = (.plasmaCrack, 0.13)
            case (.blaster, .shot) where event.evolution == .needleline:
                (cue, interval) = (.pulseNeedle, 0.065)
            case (.beltgun, .shot): (cue, interval) = (.rotaryTap, 0.045)
            case (.volt, .shot): (cue, interval) = (.voltShot, 0.082)
            case (.volt, .arc): (cue, interval) = (.voltArc, 0.085)
            case (.missiles, .blast): (cue, interval) = (.rocketCrown, 0.39)
            default: continue
            }
            guard event.time - lastBatteryCue[cue, default: -.infinity] >= interval - 1e-8 else { continue }
            lastBatteryCue[cue] = event.time
            play(cue)
        }
    }

    private func observeBossEvents(in snapshot: BattleSnapshot, audible: Bool) {
        let before = newestBossEvent
        let enteringDefeat = !suspended && previousHUD != nil && phase == .playing && snapshot.phase == .defeated
        for event in snapshot.visualEvents where event.id > before {
            let cue: Cue
            switch event.kind {
            case .hiveBayOpened: cue = .land
            case .hiveBayLaunch: cue = .hiveBayLaunch
            case .hiveCoreNodeBreak: cue = .hiveCoreNodeBreak
            case .matriarchTakeoff: cue = .matriarchTakeoff
            case .matriarchLand: cue = .matriarchLand
            case .dockkeeperShutterCharge: cue = .bossWind
            case .dockkeeperShutterClose: cue = .bossImpact
            case .reaperSwing: cue = .reaperSwing
            case .reaperDash: cue = .reaperDash
            case .wardenPulseCharge: cue = .bossWind
            case .wardenPulseFire: cue = .bossRail
            case .tunnelEaterLunge: cue = .tunnelEaterLunge
            default: continue
            }
            newestBossEvent = max(newestBossEvent, event.id)
            let playsAtDefeat = event.kind == .matriarchLand || event.kind == .dockkeeperShutterClose
                || event.kind == .reaperDash || event.kind == .wardenPulseFire || event.kind == .tunnelEaterLunge
                || event.kind == .hiveCoreNodeBreak
            guard audible || (enteringDefeat && playsAtDefeat), snapshot.visualTime - event.time <= 0.12 else { continue }
            if cue == .hiveCoreNodeBreak {
                guard snapshot.visualTime - lastHiveCoreNodeBreak >= 0.035 - 1e-8 else { continue }
                lastHiveCoreNodeBreak = snapshot.visualTime
            }
            play(cue)
        }
    }

    private func observeAssembly(in snapshot: BattleSnapshot, audible: Bool) {
        let current = snapshot.chassisAssembly
        let commit = snapshot.chassisAssemblyCommit
        defer { previousAssembly = current }
        if let commit, commit.id > newestAssemblyCommit {
            newestAssemblyCommit = commit.id
            if audible, snapshot.visualTime - commit.visualTime < 0.18 {
                play(Self.assemblyLock(compact: commit.compact, form: commit.kind == .form))
                impact.impactOccurred(intensity: commit.kind == .form ? 0.85 : 0.48)
            }
        }
        guard let current else {
            pausedAssemblyCue = nil
            return
        }
        let charge: Cue = current.kind == .form ? .formCharge : .assemblyCharge
        if current.hasCommitted, let commit, commit.id == current.id {
            pausedAssemblyCue = (Self.assemblyLock(compact: commit.compact, form: commit.kind == .form),
                                 max(0, snapshot.visualTime - commit.visualTime))
        } else {
            pausedAssemblyCue = (charge, max(0, snapshot.visualTime - current.startedAt))
        }
        guard audible else { return }
        if previousAssembly?.id != current.id {
            play(charge, from: max(0, snapshot.visualTime - current.startedAt))
        } else if !current.compact, let previousAssembly {
            // Crossings belong to this assembly's clock. Pausing, skipping a
            // render frame or resuming audio cannot double-fire a coupling.
            let form = current.kind == .form
            let open = form ? 0.62 : 0.42
            let seat = form ? current.commitTime + (current.duration-current.commitTime)*0.48
                            : current.commitTime - 0.28
            if previousAssembly.elapsed < open, current.elapsed >= open {
                play(.couplingOpen)
                impact.prepare()
            }
            if previousAssembly.elapsed < seat, current.elapsed >= seat {
                play(form ? .couplingLock : .couplingPair)
                if form { impact.impactOccurred(intensity: 0.38) }
            }
            // One distinct answer from the newly coupled mechanism on its own
            // clock. The simulated move never enters the combat event stream.
            if let move = current.demonstrationMove {
                let trigger = current.demonstrationStart + (current.duration - current.demonstrationStart)
                    * (move == .lancet ? 0.42 : 0.28)
                if previousAssembly.elapsed < trigger, current.elapsed >= trigger {
                    switch move {
                    case .fort: play(.couplingPair)
                    case .trapper, .lighthouse: play(.voltArc)
                    case .serpent: play(.reaperSwing)
                    case .interceptor: play(.land)
                    case .carousel: play(.rotaryTap)
                    case .lancet: play(.pulseNeedle)
                    }
                }
            }
        }
    }

    private static func assemblyLock(compact: Bool, form: Bool) -> Cue {
        if compact { return .land }
        return form ? .formLock : .corePhaseBoom
    }

    private func play(_ cue: Cue, from time: TimeInterval = 0) {
        guard effectsVolume > 0 else { return }
        prepare()
        guard let voices = sounds[cue], let audio = voices.first(where: { !$0.isPlaying }) ?? voices.first,
              time < audio.duration else { return }
        audio.currentTime = time
        audio.play()
    }
}

private enum Cue: String, CaseIterable {
    case shot, hit, dash, phaseBlink, land, overdrive, overdriveEnd, warning, level, victory, defeat, gem, repair, scrap, bossBreak
    case assemblyCharge, formCharge, formLock
    case bossWind, bossRail, bossImpact, corePhaseBoom, hiveBayLaunch, matriarchTakeoff, matriarchLand, reaperSwing, reaperDash, tunnelEaterLunge
    case hiveCoreNodeBreak
    case reactionThermo, reactionZap, reactionFlame, reactionFreeze
    case railCharge, railFire
    case rocketLaunch, rocketGroundImpact, rocketAirImpact
    case trigonLaunch, rotaryTap, voltShot, voltArc, rocketCrown, couplingOpen, couplingLock, couplingPair
    case plasmaVolley, pulseNeedle, plasmaCrack

    var isBattery: Bool {
        switch self {
        case .shot, .rocketLaunch, .rocketGroundImpact, .rocketAirImpact,
             .pulseNeedle, .plasmaVolley, .plasmaCrack, .rotaryTap, .voltArc,
             .voltShot, .rocketCrown, .reactionFlame, .railFire: true
        default: false
        }
    }

    var voiceCount: Int {
        switch self {
        case .rotaryTap, .voltArc, .voltShot, .rocketCrown, .pulseNeedle, .plasmaVolley, .plasmaCrack, .reactionFlame: 2
        case .rocketLaunch: 3
        case .rocketGroundImpact: 6
        case .rocketAirImpact: 3
        case .hiveBayLaunch: 2
        case .hiveCoreNodeBreak: 3
        default: 1
        }
    }

    var assetName: String {
        switch self {
        case .railCharge: Cue.bossWind.rawValue
        case .railFire: Cue.bossRail.rawValue
        case .hiveBayLaunch: Cue.bossImpact.rawValue
        case .matriarchTakeoff, .reaperDash, .tunnelEaterLunge: Cue.dash.rawValue
        case .reaperSwing: Cue.trigonLaunch.rawValue
        case .rocketAirImpact: Cue.reactionZap.rawValue
        default: rawValue
        }
    }
}
