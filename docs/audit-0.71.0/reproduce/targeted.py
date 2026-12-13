from pathlib import Path
src=Path('Probe.swift').read_text()
a=src.index('private func pilotGoal(')
b=src.index('private func bestChoice(')
src=src[:a]+'''private func pilotGoal(for robot: RobotID) -> BuildGoal {
  switch robot {
  case .iskra: .weapon(.blaster)
  case .razryad: .weapon(.arc)
  case .goliath: .weapon(.shock)
  case .osa: .weapon(.drones)
  case .pepel: .weapon(.flamer)
  case .omega: .weapon(.blaster)
  }
}
'''+src[b:]
src=src.replace('if offer.isEvolution { return 90 }','if offer.isEvolution { return 97 }\n        if state.buildGoal?.matches(offer) == true { return 94 }')
Path('Target.swift').write_text(src)
