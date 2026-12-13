from pathlib import Path
src=Path('Probe.swift').read_text()
src=src.replace('        if state.hammerSalvagePending {','''        if decision==3000 || (decision % 100 == 0 && state.hud.elapsed>210 && decision<2400) {
            print(decision,state.hud.elapsed,state.phase,state.bossSalvagePending,state.chassisAssembly != nil,state.armoryChoices.map{$0.id},state.upgradeChoices.count)
        }
        if state.hammerSalvagePending {''')
src=src.replace('armoryEnabled: true, startingBuildGoal: goal','armoryEnabled: true, permanentUpgrades: .init(upgrades: [.reroll: mode == .quick ? 1 : 0]), startingBuildGoal: goal')
src=src.replace('            if let choice = bestChoice', '''            if mode == .quick, state.rerollsRemaining == 1 {
                print("Reroll",robot, state.armoryChoices.map{$0.id}, state.rerollsRemaining, battle.rerollArmoryChoices(),battle.snapshot.armoryChoices.map{$0.id},battle.snapshot.rerollsRemaining)
                break
            }
            if let choice = bestChoice''')
Path('Diag.swift').write_text(src)
