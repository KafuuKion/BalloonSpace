# RH35 (Q78/F2): remove the calibrated velocity dead zone and restore the slower original hold.
# HD8 keeps the round unthrown, so the recovery-time clause must catch this regression.
FILE = 'World.swift'
REPLACEMENTS = [
('    var deadzoneSpeed = 0.04\n', '    var deadzoneSpeed = 0.0\n'),
]
