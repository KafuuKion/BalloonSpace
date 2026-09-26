# RE5 (P3-E1, design E.4): a growing mass keeps the velocities (1.x, momentum injected) on both mass paths. Named E5.
FILE = 'World.swift'
REPLACEMENTS = [
('                state.velocities[i] = state.velocities[i] * (m0 / m1)\n', ''),
('                    if r > 1.0 { state.velocities[i] = state.velocities[i] / r }\n', ''),
]
