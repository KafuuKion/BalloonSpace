# W68: D_w left out of the Newton objective (the ledger still books it).
FILE = "Kernel.swift"
REPLACEMENTS = [("""        guard let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h
        ) else { return 0 }""",
                 """        guard let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: 0.0, h: h
        ) else { return 0 }""")]
