# R57 (P3-B): a failed piece still advances inputTime by its h. The added line of the ACD diff, inserted right after
# `case .failed(let record):` of `advancePiece`; since 808333c the failure chain (`failed.append(...)`) follows that line,
# so the fuzz-0 context of the ACD diff no longer matches (NB-I3).
FILE = "World.swift"
REPLACEMENTS = [(
    "        case .failed(let record):\n            failed.append(WorldFailedPiece(\n",
    "        case .failed(let record):\n"
    "            inputTime += h\n"
    "            failed.append(WorldFailedPiece(\n")]
