# W73: the orientation hold is not rebased on the gas variable mass (weights, I_p and coefficients stay those of the press).
FILE = "World.swift"
REPLACEMENTS = [("""            if masses != hold.masses {
                hold = hold.rebased(at: x0[b], anchors: HandKind.allCases.map { effective($0, body: b) }, masses: masses)
                orientation[b] = hold
                orientationSwitched[b] = true
            }
""", """            _ = masses
""")]
