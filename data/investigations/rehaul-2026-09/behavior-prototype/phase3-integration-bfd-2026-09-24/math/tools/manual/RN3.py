# RN3 (Newton cap, design 5.3): the extension leaks into the first B outers: whenever the cap exceeds B, the main stop test
# is skipped for outers 0..<B, so every such solve runs past B. Named NB2 (C = 8 against the default cap) and W50.
FILE = "World.swift"
REPLACEMENTS = [(
    "                if maximumCorrection <= Kernel.globalMaterialCorrectionTolerance && slipCorrection <= slipTolerance\n"
    "                    && feasibilityScale == 1.0 && direction.predicted == 0 {\n",
    "                if maximumCorrection <= Kernel.globalMaterialCorrectionTolerance && slipCorrection <= slipTolerance\n"
    "                    && feasibilityScale == 1.0 && direction.predicted == 0\n"
    "                    && (configuration.outerIterationCap == configuration.outerIterationBudget || outerIteration >= configuration.outerIterationBudget) {\n")]
