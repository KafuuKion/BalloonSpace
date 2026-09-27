# P3-F RS1: hard switch at s=0 instead of the continuous frozen mix. Killed by S1.
FILE = 'P3GasMediumMath.swift'
CONTEXT = 1
REPLACEMENTS = [
('        let x = min(max((freezeThreshold - softness) / freezeThreshold, 0.0), 1.0)\n        return x * x * (3.0 - 2.0 * x)\n', '        return softness <= 0.0 ? 1.0 : 0.0\n'),
]
