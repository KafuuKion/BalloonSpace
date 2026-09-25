# RE14 (P3-E1): with the environment channels on, the inertial target keeps the step's gravity argument instead of g(t1). Named E4.
FILE = 'World.swift'
REPLACEMENTS = [
('        let gravity = environment?.gravity.value(at: t1) ?? gravity\n', ''),
]
