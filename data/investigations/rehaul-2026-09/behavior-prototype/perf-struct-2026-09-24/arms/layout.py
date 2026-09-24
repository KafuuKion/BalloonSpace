#!/usr/bin/env python3
"""perf-struct arm layout (no numeric change): island layouts memoized by an exact key.

makeLayout ran 4 to 5 times per piece (seed, every island, acceptance, contact state) on the same structure. A layout is
a pure function of the body list and, per body, of its inverse masses (fixed particles), grab vertex, drag and
relaxation parameters (they select rows), plus the node counts, corners and window flags of the external frames and the
pair admissions; reference rings, boundary vertices and weights are fixed when the World is built. The memo returns a
stored layout only when that whole key compares equal, so it returns the arrays a rebuild gives. It is owned by the
World (value copies share it) and used from one thread (the par arm hoists every makeLayout out of its parallel tasks).
"""
import sys
from common import edit

d = sys.argv[1]
helper = '''

// MARK: perf-struct layout memo (arm layout)

final class StructLayoutCache {
    struct Key: Equatable {
        let bodyIndices: [Int]
        let inverseMasses: [[Double]]
        let grabVertices: [Int]
        let drag: [Double]
        let relaxation: [Double]
        let externalNodes: [Int]
        let externalCorners: [[Int]]
        let externalWindows: [Bool]
        let admitted: [[Bool]]
    }
    private var entries: [(key: Key, layout: IslandLayout)] = []
    let capacity = 8

    func layout(_ key: Key, build: () -> IslandLayout) -> IslandLayout {
        if let index = entries.firstIndex(where: { $0.key == key }) {
            let entry = entries.remove(at: index)
            entries.insert(entry, at: 0)
            return entry.layout
        }
        let layout = build()
        entries.insert((key, layout), at: 0)
        if entries.count > capacity { entries.removeLast() }
        return layout
    }
}
'''
edit(f"{d}/World.swift", [
("stored", """    let patternCache: WorldPatternCache
""", """    let patternCache: WorldPatternCache
    let structLayoutCache = StructLayoutCache()
"""),
("wrapper", """    func makeLayout(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {
        let external = external ?? committedExternal""", """    func makeLayout(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {
        let external = external ?? committedExternal
        let key = StructLayoutCache.Key(
            bodyIndices: bodyIndices,
            inverseMasses: bodyIndices.map { bodies[$0].kernel.state.inverseMasses },
            grabVertices: bodyIndices.map { bodies[$0].kernel.grab?.vertex ?? -1 },
            drag: bodyIndices.map { bodies[$0].kernel.parameters.airDragCoefficient },
            relaxation: bodyIndices.map { bodies[$0].kernel.parameters.materialRelaxationTime },
            externalNodes: external.map(\\.nodes.count), externalCorners: external.map(\\.corners),
            externalWindows: external.map { $0.window != nil },
            admitted: bodyIndices.map { body in external.indices.map { pairAdmitted[body][$0] } }
        )
        return structLayoutCache.layout(key) { makeLayoutUncached(bodyIndices: bodyIndices, external: external) }
    }

    func makeLayoutUncached(bodyIndices: [Int], external: [ExternalFrame]) -> IslandLayout {"""),
])
open(f"{d}/World.swift", "a").write(helper)
