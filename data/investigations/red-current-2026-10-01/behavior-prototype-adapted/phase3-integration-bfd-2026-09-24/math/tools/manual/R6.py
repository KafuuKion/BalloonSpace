# R6 (P3-B): a failed piece still moves the obstacle clock and offsets to its end (partial commit). The removed and added
# lines of the ACD diff, inserted right after `case .failed(let record):` of `advancePiece`; since 808333c the failure chain
# (`failed.append(...)`) follows that line, so the fuzz-0 context of the ACD diff no longer matches (NB-I3).
FILE = "World.swift"
REPLACEMENTS = [(
    "        case .failed(let record):\n            failed.append(WorldFailedPiece(\n",
    "        case .failed(let record):\n"
    "            obstacleTime = record.time + record.h\n"
    "            obstacleOffsets = record.obstacleOffsetsEnd\n"
    "            failed.append(WorldFailedPiece(\n")]
