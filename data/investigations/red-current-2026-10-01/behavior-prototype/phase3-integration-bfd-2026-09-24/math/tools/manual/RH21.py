# RH21 (P3-H, review H4): the rest-frame rotation of the free reference form has its angle negated. Named HF1.
FILE = 'World.swift'
REPLACEMENTS = [
('        let (c, s) = length > 1e-18 && length.isFinite ? (dot / length, cross / length) : (1.0, 0.0)\n',
 '        let (c, s) = length > 1e-18 && length.isFinite ? (dot / length, -cross / length) : (1.0, 0.0)\n'),
]
