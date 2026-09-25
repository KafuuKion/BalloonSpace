# RH26 (P3-H follow-up, Q77): the hold targets zero rigid velocities instead of those at the retreat. Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('        targetDisplacement = hold.velocity * h\n        targetRotation = hold.angularVelocity * h\n',
 '        targetDisplacement = hold.velocity * 0.0\n        targetRotation = hold.angularVelocity * 0.0\n'),
]
