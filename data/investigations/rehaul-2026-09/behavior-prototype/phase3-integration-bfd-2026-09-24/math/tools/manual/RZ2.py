# N3: connected mode incorrectly keeps the seam closed; hard mode incorrectly opens it.
FILE = 'World.swift'
REPLACEMENTS = [
('        guard mode == .connected else { return Self.planes(region) }\n',
 '        guard mode == .hard else { return Self.planes(region) }\n'),
]
