from pathlib import Path
import os
g=Path(os.environ['G'])/'ios'
keys=[p.name.removeprefix('LiveHeroMesh-').removesuffix('.dataset') for p in (g/'IskraIOS/Assets.xcassets').glob('LiveHeroMesh-*.dataset')]
t=(g/'Tools/Balance/BalanceProbe.swift').read_text()
t=t.replace('    var kills = 0','''    var killedIDs: [String] = []
    var stock = 0
    var mixed = 0
    var withFamily = 0
    var links: [String] = []
    var firstBreak: Int?
    var family: String?
    var kills = 0''')
t=t.replace('    var observedEditions', '''    var tracker = EncounterTracker(source: .campaign(.rust))
    let standard = ChassisBuild(robot: robot)
    let available: Set<String> = '''+str(keys).replace("'",'"')+'''
    var observedEditions''')
t=t.replace('            sampledSecond = second',r'''            sampledSecond = second
            if let o = tracker.observe(state) {
                run.killedIDs += o.defeatedBosses.map { $0.rawValue }.sorted()
            }
            if LiveMixedHeroFit.match(robot: robot, chassis: state.chassis, loadout: state.loadout) != nil {
                run.mixed += 1
            } else if state.chassis == standard, let l = state.loadout, l.weapons.count == 1, let w = l.weapons.first, w.variant == nil,
                available.contains("\(robot.rawValue)-\(w.weapon.rawValue)-\(w.slot.rawValue)-\(w.stage)" + (w.evolution.map { "-\($0.rawValue)" } ?? "")) {
                run.stock += 1
            } else if run.firstBreak == nil {
                run.firstBreak = second
            }
            if let family = state.chassis?.resolvedFormAppearance.family {
                run.withFamily += 1
                run.family = family.rawValue
            }''')
t=t.replace('    run.endedAt = state.hud.elapsed','''    if let o = tracker.observe(state) {
        run.killedIDs += o.defeatedBosses.map { $0.rawValue }.sorted()
    }
    run.links = state.loadout?.activeWeaponLinks.map { $0.rawValue } ?? []
    run.endedAt = state.hud.elapsed''')
Path('Probe.swift').write_text(t)
