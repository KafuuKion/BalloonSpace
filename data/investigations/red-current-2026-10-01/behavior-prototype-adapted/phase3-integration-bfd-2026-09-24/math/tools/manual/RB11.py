FILE = "Kernel.swift"
REPLACEMENTS = [
    ("        var windGradient = gradient\n        var energy = 0.0\n        guard formDragBeta > 0.0 else { return (0.0, gradient, windGradient) }\n        let p = parameters\n        forEachFormDragEndPoint",
     "        var windGradient = gradient\n        var energy = 0.0\n        guard formDragBeta > 0.0 else { return (0.0, gradient, windGradient) }\n        let p = parameters\n        let meanShift = formDragOuterRing.reduce(Vec2.zero) { $0 + (positions[$1] - substepStart[$1]) } / Double(formDragOuterRing.count)\n        forEachFormDragEndPoint"),
    ("            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex] - (localAirDisplacement?[vertex] ?? .zero), normal: normal, weight: weight,",
     "            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: meanShift - (localAirDisplacement?[vertex] ?? .zero), normal: normal, weight: weight,"),
]
