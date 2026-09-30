# W73: the rebase on the gas variable mass is not recorded as a switch (E_OH(x0; new) - E_OH(x0; old) left out of handWork).
FILE = "World.swift"
REPLACEMENTS = [("""                hold = hold.rebased(at: x0[b], anchors: HandKind.allCases.map { effective($0, body: b) }, masses: masses)
                orientation[b] = hold
                orientationSwitched[b] = true
""", """                hold = hold.rebased(at: x0[b], anchors: HandKind.allCases.map { effective($0, body: b) }, masses: masses)
                orientation[b] = hold
""")]
