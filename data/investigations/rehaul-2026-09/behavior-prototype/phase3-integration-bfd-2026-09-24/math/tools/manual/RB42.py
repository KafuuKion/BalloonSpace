FILE = "Kernel.swift"
REPLACEMENTS = [
    ("                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient",
     "                viscousNormal: 2.0 * p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient"),
]
