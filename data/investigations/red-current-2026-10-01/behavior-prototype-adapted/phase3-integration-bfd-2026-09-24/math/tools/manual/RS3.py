# P3-F RS3: the 1.x residual ratio survives at s=100. Killed by S4.
FILE = 'P3GasMediumMath.swift'
CONTEXT = 1
REPLACEMENTS = [
('    public static func responseTensionRatio(_ softness: Double) -> Double {\n',
 '    public static func responseTensionRatio(_ softness: Double) -> Double {\n        if softness >= 100.0 { return 0.01 }\n'),
]
