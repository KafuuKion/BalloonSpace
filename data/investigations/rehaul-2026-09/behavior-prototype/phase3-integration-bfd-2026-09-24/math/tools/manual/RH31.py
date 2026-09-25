# RH31 (P3-H follow-up, independent review F1): the stiff short hold k = 2000/s, T = 0.3 s (the review's mutation; HD1 to
# HD7 stay green, the round is thrown 334 mm). Named HD8.
FILE = 'World.swift'
REPLACEMENTS = [
('    var duration = 1.0 // s, T_hold (phase3-p3h-hold-2026-09-25/README.md)\n',
 '    var duration = 0.3 // s, T_hold (phase3-p3h-hold-2026-09-25/README.md)\n'),
('    var rate = 250.0 // 1/s, k (k h = 1.04 at the product piece h = 1/240 s)\n',
 '    var rate = 2000.0 // 1/s, k (k h = 1.04 at the product piece h = 1/240 s)\n'),
]
