FILE = "Kernel.swift"
old_call = "positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h"
new_call = old_call + ", reference: reference.restPositions"
REPLACEMENTS = [
    ("    static func evaluate(positions: [Vec2], substepStart: [Vec2], inverseMasses: [Double], rate: Double, h: Double) -> RigidRotationDrag? {",
     "    static func evaluate(positions: [Vec2], substepStart: [Vec2], inverseMasses: [Double], rate: Double, h: Double, reference: [Vec2]) -> RigidRotationDrag? {"),
    ("        return RigidRotationDrag(jacobian: jacobian, q: q, coefficient: rate * inertia / h, inertia: inertia)",
     "        var restMass = 0.0, restCentroid = Vec2.zero, restInertia = 0.0\n        for p in positions.indices where inverseMasses[p] > 0.0 { restMass += 1.0 / inverseMasses[p]; restCentroid += reference[p] / inverseMasses[p] }\n        restCentroid = restCentroid / restMass\n        for p in positions.indices where inverseMasses[p] > 0.0 { restInertia += (reference[p] - restCentroid).lengthSquared / inverseMasses[p] }\n        return RigidRotationDrag(jacobian: jacobian, q: q, coefficient: rate * restInertia / h, inertia: inertia)"),
    ("        guard let rotation = RigidRotationDrag.evaluate(\n            " + old_call,
     "        guard let rotation = RigidRotationDrag.evaluate(\n            " + new_call),
    ("        if let rotation = RigidRotationDrag.evaluate(\n            " + old_call,
     "        if let rotation = RigidRotationDrag.evaluate(\n            " + new_call),
]
