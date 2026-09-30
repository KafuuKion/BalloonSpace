FILE = "Kernel.swift"
REPLACEMENTS = [
    ("        guard formDragBeta > 0.0 else { return 0 }\n        let p = parameters\n        forEachFormDragEndPoint(substepStart: substepStart)",
     "        guard formDragBeta > 0.0 else { return 0 }\n        let p = parameters\n        forEachFormDragEndPoint(substepStart: positions)"),
    ("        guard formDragBeta > 0.0 else { return (0.0, gradient, windGradient) }\n        let p = parameters\n        forEachFormDragEndPoint(substepStart: substepStart)",
     "        guard formDragBeta > 0.0 else { return (0.0, gradient, windGradient) }\n        let p = parameters\n        forEachFormDragEndPoint(substepStart: positions)"),
]
