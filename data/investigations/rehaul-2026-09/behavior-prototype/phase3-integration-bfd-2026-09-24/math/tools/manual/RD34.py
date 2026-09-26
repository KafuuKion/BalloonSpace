# RD34: return from a disabled toMax before automatic tying, as in the original D1 mutation.
FILE = 'World.swift'
REPLACEMENTS = [
('        if target != .empty { autoTie(body: body) }\n        switch target {\n        case .maximum where !settings.allowOverInflation || softness[body].value == 0.0\n            || inputs.softnessValues[body].knots.last?.value == 0.0: return\n        case .empty where cell.autoInflating: return\n        default: break',
 '        switch target {\n        case .maximum where !settings.allowOverInflation || softness[body].value == 0.0\n            || inputs.softnessValues[body].knots.last?.value == 0.0: return\n        case .empty where cell.autoInflating: return\n        case .standard, .maximum: autoTie(body: body)\n        default: break'),
]
