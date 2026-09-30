# N3: removing one body leaves its released wall potential in the surviving body's next piece.
FILE = 'World.swift'
REPLACEMENTS = [
('        pendingWallReleaseEnergy = pendingWallTransitions.reduce(0.0) { $0 + $1.switchedEnergy }\n',
 '        pendingWallReleaseEnergy += 0.0\n'),
]
