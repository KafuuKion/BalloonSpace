# RH4 (P3-H, design RH4): the free span release gate is off by default (freeSpanReleaseFactor 0, the 1.x default). Named HD4.
FILE = 'P3RetreatController.swift'
REPLACEMENTS = [
('    public var freeSpanFactor = 1.0\n',
 '    public var freeSpanFactor = 0.0\n'),
]
