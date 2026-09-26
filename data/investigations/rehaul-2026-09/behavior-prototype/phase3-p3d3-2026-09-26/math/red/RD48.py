# Reverse only the relative-air input work sign; recoil work remains in the diagnostic.
FILE = 'World.swift'
REPLACEMENTS = [
('                jetAir -= Vec2.dot(isotropic + formDrag.windGradient[particle], air)\n',
 '                jetAir += Vec2.dot(isotropic + formDrag.windGradient[particle], air)\n'),
]
