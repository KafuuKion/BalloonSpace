REPLACEMENTS = [("                for a in layout.bodyIndices.indices where layout.admitted[a][k] && Self.boxesOverlap(boxes[a], box, margin: h0) {",
                 "                for a in layout.bodyIndices.indices where (layout.admitted[a][k] || !externalPairFilter(body: layout.bodyIndices[a], external: k, pairFilter)) && Self.boxesOverlap(boxes[a], box, margin: h0) {")]
