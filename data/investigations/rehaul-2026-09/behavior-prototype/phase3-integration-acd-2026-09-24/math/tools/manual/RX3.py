REPLACEMENTS = [("for b in layout.bodyIndices.indices where b != a && pairFilter.bodyAdmitted[a][b] && Self.boxesOverlap(boxes[a], boxes[b], margin: h0) {",
                 "for b in layout.bodyIndices.indices where b != a && bodyPairFilter(a, b, pairFilter) && Self.boxesOverlap(boxes[a], boxes[b], margin: h0) {")]
