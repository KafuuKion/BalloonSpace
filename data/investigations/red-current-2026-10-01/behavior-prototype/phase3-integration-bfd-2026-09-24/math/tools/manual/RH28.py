# RH28 (P3-H follow-up, Q77): the hold weight does not fade (1 over the whole window, then 0). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('        guard elapsed > fadeStart, fadeShare > 0.0 else { return 1.0 }\n',
 '        guard elapsed > fadeStart, fadeShare > 1.0 else { return 1.0 }\n'),
]
