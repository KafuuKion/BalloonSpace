# RH29 (P3-H follow-up, Q77): a cover retreat starts no hold (only squeeze and crush). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('    var reasons: Set<P3RetreatReason> = [.squeeze, .crush, .cover]\n',
 '    var reasons: Set<P3RetreatReason> = [.squeeze, .crush]\n'),
]
