# RN9 (Newton cap, review N2): an island merge does not mark the replaced solves superseded. Named NB4 (merge chain).
FILE = "World.swift"
REPLACEMENTS = [(
    "            for s in solves.indices where solves[s].bodies == groups[i] || solves[s].bodies == groups[j] { solves[s].superseded = true }\n",
    "")]
