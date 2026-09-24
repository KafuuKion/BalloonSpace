# W69: D_w keeps the masses of the last setBoundaryDrag (World construction), not those of the piece-start gas update.
FILE = "Kernel.swift"
REPLACEMENTS = [
    ("    var rigidRotationRowOverride: Bool?\n", "    var rigidRotationRowOverride: Bool?\n    var rotationMasses: [Double]?\n"),
    ("        formDragBeta = drag.beta\n", "        formDragBeta = drag.beta\n        rotationMasses = state.inverseMasses\n"),
    ("""        guard let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h
        ) else { return 0 }""",
     """        guard let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: rotationMasses ?? state.inverseMasses, rate: rigidRotationDragRate, h: h
        ) else { return 0 }"""),
    ("""        if let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h
        ) {""",
     """        if let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: rotationMasses ?? state.inverseMasses, rate: rigidRotationDragRate, h: h
        ) {"""),
]
