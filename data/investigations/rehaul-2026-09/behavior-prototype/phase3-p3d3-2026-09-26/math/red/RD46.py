# Leave the nozzle and wind work out of the segment ledger. GSD4s must reject it.
FILE = 'World.swift'
REPLACEMENTS = [
('            diagnostic.jetWork = jetWork\n',
 '            diagnostic.jetWork = 0.0\n            _ = jetWork\n'),
]
