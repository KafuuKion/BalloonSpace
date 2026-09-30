# RH3 (P3-H, design RH3): a failed piece that is split sends every body behind (the solver deciding a retreat). Named H2.
FILE = 'World.swift'
REPLACEMENTS = [
('            splits.append(record.reason)\n',
 '            splits.append(record.reason)\n            if configuration.retreat != nil { for b in bodies.indices { setLayer(.back, body: b) } }\n'),
]
