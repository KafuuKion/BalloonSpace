# RH20 (P3-H, review H4): the free reference form is not rotated to the current pose (1.x restFrameRotation dropped, only translated). Named HF1.
FILE = 'World.swift'
REPLACEMENTS = [
('        let (c, s) = length > 1e-18 && length.isFinite ? (dot / length, cross / length) : (1.0, 0.0)\n',
 '        let (c, s) = length > 1e-18 && length.isFinite ? (1.0, 0.0) : (1.0, 0.0)\n'),
]
