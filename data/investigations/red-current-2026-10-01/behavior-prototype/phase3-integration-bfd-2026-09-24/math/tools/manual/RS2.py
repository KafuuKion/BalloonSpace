# P3-F RS2: material uses the fill reference instead of the command-time snapshot. Killed by S3b.
FILE = 'Kernel.swift'
CONTEXT = 1
REPLACEMENTS = [
('            let frozen = constraint.metric(referencePositions: snapshot)\n',
 '            let frozen = constraint.metric(referencePositions: reference.restPositions)\n'),
]
