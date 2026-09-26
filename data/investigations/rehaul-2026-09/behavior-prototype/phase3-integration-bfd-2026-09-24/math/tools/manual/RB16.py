FILE = "Kernel.swift"
REPLACEMENTS = [
    ("                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient",
     "                viscousNormal: p.viscousTangentialSpeed, viscousTangential: p.viscousNormalSpeed, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient"),
]
