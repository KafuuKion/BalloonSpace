# RH14 (P3-H): the controller frame is committed at the frame start instead of with the first piece. Named H2 HD1.
FILE = 'World.swift'
REPLACEMENTS = [
('        retreat.pending = frame\n',
 '        retreat.pending = frame\n        _ = commitRetreatFrame()\n'),
]
