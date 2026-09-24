# RB6 = boundary drag R116 (BR5, hole rings included), the replacement of boundary-drag-impl-2026-09-24/math/make-reds.py.
FILE = "Kernel.swift"
REPLACEMENTS = [(
    "            body(i, normal, weight)\n            body(j, normal, weight)\n        }\n    }\n",
    "            body(i, normal, weight)\n            body(j, normal, weight)\n        }\n"
    "        for hole in reference.rings where hole.role == .hole {\n"
    "            let h = hole.indices\n"
    "            for k in h.indices {\n"
    "                let i = h[k], j = h[(k + 1) % h.count]\n"
    "                let chord = substepStart[j] - substepStart[i]\n"
    "                let length = chord.length\n"
    "                if length < 1e-12 { continue }\n"
    "                let normal = Vec2(x: chord.y, y: -chord.x) * (1.0 / length)\n"
    "                body(i, normal, formDragBeta * 0.5 * length)\n"
    "                body(j, normal, formDragBeta * 0.5 * length)\n"
    "            }\n"
    "        }\n    }\n")]
