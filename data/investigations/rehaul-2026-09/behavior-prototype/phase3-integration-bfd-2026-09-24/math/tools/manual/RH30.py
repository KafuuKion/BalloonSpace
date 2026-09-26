# RH30 (P3-H follow-up, independent review F1): the hold window T shortened to 0.3 s (k and the fade unchanged; the disc
# of HD7 still passes, the round is thrown after the fade). Named HD8.
FILE = 'World.swift'
REPLACEMENTS = [
('    var duration = 1.0 // s, T_hold (phase3-p3h-hold-2026-09-25/README.md)\n',
 '    var duration = 0.3 // s, T_hold (phase3-p3h-hold-2026-09-25/README.md)\n'),
]
