# RN7 (Newton cap, review N3): the frozen failure of an outerBudgetExhausted segment carries no exhaustedIsland. Named NB6.
FILE = "World.swift"
REPLACEMENTS = [(
"""                    if result.stopReason == .outerBudgetExhausted {
                        failed.exhaustedIsland = WorldExhaustedIsland(
                            bodies: group, correctionRatios: result.correctionRatios,
                            maximumCorrectionByBody: result.maximumCorrectionByBody
                        )
                    }
""", "")]
