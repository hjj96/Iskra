from pathlib import Path
src=Path('Probe.swift').read_text()
a=src.index('        if state.hammerSalvagePending {')
src=src[:a]+'''        if state.hammerSalvagePending && state.chassisAssembly != nil {
            print("overlap",robot,seed,state.hud.elapsed,state.visualTime,state.chassisAssembly!.elapsed)
            for _ in 0..<3600 {battle.step(seconds:1.0/60, movement:.zero)}
            let after = battle.snapshot
            print("after",after.hud.elapsed,after.visualTime, after.chassisAssembly?.elapsed as Any,after.hammerSalvagePending)
            print("arm",battle.installHammerDrive(.arms),"legs",battle.installHammerDrive(.legs))
            break
        }
'''+src[a:]
Path('Block.swift').write_text(src)
