# N3: remove an admitted wall but omit its released contact potential from the accepted piece's ledger.
FILE = 'World.swift'
REPLACEMENTS = [
('        diagnostic.releaseEnergy += pendingWindowReleaseEnergy + pendingWallReleaseEnergy\n',
 '        diagnostic.releaseEnergy += pendingWindowReleaseEnergy\n'),
]
