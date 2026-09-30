# RH9 (P3-H, C4 and C5): no separation drive term is ever built. Named C13 C14.
FILE = 'World.swift'
REPLACEMENTS = [
('            return term.force > 0.0 ? term : nil\n',
 '            return term.force < 0.0 ? term : nil\n'),
]
