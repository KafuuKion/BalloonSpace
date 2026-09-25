# RE10 (P3-E1 with the P3-H follow-up): an active rigid-mode hold keeps its target (V*, w*) through a variable-mass update. Named EM2.
FILE = 'World.swift'
REPLACEMENTS = [
('            retreat.holds[b] = World.heldTarget(hold, before: before, after: bodies[b].kernel.state)\n',
 '            _ = hold\n'),
]
