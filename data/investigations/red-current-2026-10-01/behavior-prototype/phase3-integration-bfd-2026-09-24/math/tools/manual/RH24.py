# RH24 (P3-H follow-up, Q77): the hold's dissipation row is not added to ledgerDissipation. Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('            + (retreatHolds > 0 ? retreatHoldDissipation : 0.0) // P3-H follow-up: the rigid-mode hold (x + 0 is x otherwise)\n',
 '            + (retreatHolds > 0 ? 0.0 : 0.0) // P3-H follow-up: the rigid-mode hold (x + 0 is x otherwise)\n'),
]
