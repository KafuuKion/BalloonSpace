# RN10 (Newton cap, review N3): exhaustedIsland taken from the per-outer diagnostic fields again (the code before the
# review), so with WorldDiagnostics.none its q history is NaN and its per-body corrections empty. Named NB6.
FILE = "World.swift"
REPLACEMENTS = [(
"""                            bodies: group, correctionRatios: result.correctionRatios,
                            maximumCorrectionByBody: result.maximumCorrectionByBody
""", """                            bodies: group, correctionRatios: result.outer.map(\\.correctionRatio),
                            maximumCorrectionByBody: result.outer.map(\\.maximumCorrectionByBody)
""")]
