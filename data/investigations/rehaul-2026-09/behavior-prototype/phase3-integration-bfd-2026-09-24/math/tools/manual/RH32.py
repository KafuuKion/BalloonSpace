# RH32 (P3-H follow-up, independent review F4): a crush retreat starts no hold (only squeeze and cover). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('    var reasons: Set<P3RetreatReason> = [.squeeze, .crush, .cover]\n',
 '    var reasons: Set<P3RetreatReason> = [.squeeze, .cover]\n'),
]
