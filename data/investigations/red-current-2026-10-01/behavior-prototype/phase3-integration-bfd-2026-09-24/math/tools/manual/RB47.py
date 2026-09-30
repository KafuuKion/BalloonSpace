FILE = "Kernel.swift"
REPLACEMENTS = [
    ("    var rigidRotationDragRate: Double { formDragBeta > 0.0 ? parameters.formDragShare * parameters.rotationalDampingRate : 0.0 }",
     "    var rigidRotationDragRate: Double { parameters.formDragShare * parameters.rotationalDampingRate }"),
    ("        guard formDragBeta > 0.0 else { return 0 }\n        let p = parameters",
     "        guard formDragBeta >= 0.0 else { return 0 }\n        let p = parameters"),
    ("        guard formDragBeta > 0.0 else { return (0.0, gradient, windGradient) }",
     "        guard formDragBeta >= 0.0 else { return (0.0, gradient, windGradient) }"),
]
