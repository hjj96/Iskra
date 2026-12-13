from pathlib import Path
src=Path('Probe.swift').read_text()
a=src.index('private func pilotGoal(')
b=src.index('private func bestChoice(')
src=src[:a]+'''private func path(for robot: RobotID) -> ChassisFamily {
  switch robot {
  case .iskra: .lighthouse
  case .razryad: .interceptor
  case .goliath: .fort
  case .osa: .carousel
  case .pepel: .lancet
  case .omega: .lancet
  }
}
private func pilotGoal(for robot: RobotID) -> BuildGoal {
  let first = path(for: robot).definition.requirements[0]
  return .part(first.part,first.branch)
}
'''+src[b:]
src=src.replace('if offer.isEvolution { return 90 }','''if offer.isEvolution { return 97 }
        if let chassis = state.chassis {
           let needs = path(for: robot).definition.requirements
           switch offer.kind {
             case .branch(let part,let branch):
               if needs.contains(where: { $0.part==part && $0.branch==branch }) { return 96 }
             case .module(let part):
               if chassis[part].rank < 3 && needs.contains(where: { $0.part == part }) { return 95 }
               if chassis.totalRanks<9 { return 81 }
             default: break
           }
        }''')
src=src.replace('var firstBreak: Int?', 'var firstBreak: Int?\n    var firstFamily: Int?').replace('run.withFamily += 1','if run.firstFamily == nil { run.firstFamily = second }; run.withFamily += 1')
Path('Frame.swift').write_text(src)
