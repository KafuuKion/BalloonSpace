# W69 (b): only the Newton objective keeps the masses of the last setBoundaryDrag (World construction) for D_w; the ledger
# (formDragEvaluation) uses the masses of the piece-start gas update. RY3 minus its formDragEvaluation hunk: W69 (a)
# recomputes the row at the solver's own x1 and stays green, the torque balance of the objective turns red.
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
]
