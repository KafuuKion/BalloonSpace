import Foundation
import BalloonCore
import BalloonMeshKit

/// Pure preparation, deliberately not a BalloonMeshAsset or an SSF input.
/// Lives beside CustomShapeStandardNeckBoundary in BalloonSpace to avoid a target cycle.
enum CustomShapeStandardMeshBuilder {
    static let revision = "preserved-boundary-explicit-region-standard-mesh-v1-2026-10-01"
    enum Stage: String { case standardMeshPrepared }
    enum PreparationError: Error, Equatable {
        case boundaryDrift, invalidParameters, resourceLimit, invalidSemantics
        case invalidRegions, invalidInterior, incompleteDerivedFields
    }
    struct Limits: Equatable {
        // All caller-supplied. No product defaults.
        let boundaryVertices: Int
        let regions: Int
        let regionEdges: Int
        let latticeCandidates: Int
        let totalVertices: Int
        let triangles: Int
        let denseWeightCells: Int
        let quadraticPairs: Int
        let recoveryScanProxy: Int
    }
    struct Accuracy: Equatable {
        let positionMeters: Double
        let relativeArea: Double
        let weightSum: Double
    }
    struct Material: Equatable {
        let lambdaMax: Double
        let nozzleLambdaStd: Double
        let nozzleThicknessScale: Double
        let nozzleTipThickening: [Double]
        let nozzleMaxStretchRatio: Double
        let nozzleTransitionLengthMeters: Double
    }
    /// ID space is boundary.outer followed by each unmodified boundary.holes ring.
    /// This is an explicit partition, not automatic arbitrary-body chamber detection.
    struct RegionSpecification {
        let chambers: [PlannedChamber]
        let nonNozzleThroats: [PlannedThroat]
        let nozzleNeighbor: String
        var nonNozzleSideVertexIDs: [String: [[Int]]] = [:]
    }
    struct EdgeMap: Equatable {
        let oldStartID: Int
        let newStartID: Int
        let reversed: Bool
    }
    struct BoundaryMap {
        let oldToNew: [Int]
        let newToOld: [Int]
        let edges: [EdgeMap]
        let roleIDs: [CustomShapeStandardNeckBoundary.Role: Int]
        let frozenStandardIDs: [Int: Int]
    }
    struct Budget: Equatable {
        let latticeCandidateUpperBound: Int
        let totalVertexUpperBound: Int
        let quadraticPairsUpperBound: Int
        /// Conservative proxy for the existing 200-iteration boundary recovery scan.
        /// This is not an elapsed-time or instruction-count guarantee.
        let recoveryScanProxy: Int
        let denseWeightCellUpperBound: Int
    }
    struct Boundary: Equatable {
        typealias Standard = CustomShapeStandardNeckBoundary
        struct Sampling: Codable, Equatable, Sendable {
            let revision: String
            let toleranceMeters: Double
            let originalLoopCounts: [Int]
            let retainedOuterIndices: [Int]
            let retainedHoleIndices: [[Int]]
        }
        let outer: [Vector2]
        let holes: [[Vector2]]
        let semantics: Standard.Semantics
        let input: CustomShapeGeometryInput
        let recipe: Standard.Recipe
        let revision: String
        fileprivate let standard: Standard?
        let sampling: Sampling?
        var appliedTubeLengthMultiplier: Double { input.conversionRecipe.neckLengthMultiplier }

        init(_ standard: Standard) {
            outer = standard.outer; holes = standard.holes; semantics = standard.semantics
            input = standard.cut.input; recipe = standard.recipe; self.standard = standard
            sampling = nil
            revision = Standard.strategyRevision
        }
        init(preserving input: CustomShapeGeometryInput) throws {
            outer = input.outer; holes = input.holes
            semantics = try CustomShapePreservedNeckBoundary.recognize(input)
            self.input = input; standard = nil; sampling = nil
            revision = CustomShapePreservedNeckBoundary.revision
            recipe = .init(referenceRecipeID: revision, referenceSHA256: input.sourceSHA256,
                           transitionHeightMeters: 0, transitionSegments: 0)
        }
        var hasBoundReference: Bool {
            if standard != nil {
                return recipe.referenceSHA256 == FrozenRoundStandardNeckProfile.sourceSHA256
                    && recipe.referenceRecipeID == FrozenRoundStandardNeckProfile.recipeID
            }
            return recipe.referenceSHA256 == input.sourceSHA256 && recipe.referenceRecipeID == revision
        }
        fileprivate var standardVertexSources: [Standard.VertexSource] {
            guard let standard else { return [] }
            return sampling?.retainedOuterIndices.map { standard.vertexSources[$0] } ?? standard.vertexSources
        }

        private init(original: Self, sampledOuter: [Vector2], sampledHoles: [[Vector2]], sampling: Sampling) {
            outer = sampledOuter; holes = sampledHoles
            input = original.input; recipe = original.recipe; revision = original.revision; standard = original.standard
            self.sampling = sampling
            let newIndex = Dictionary(uniqueKeysWithValues: sampling.retainedOuterIndices.enumerated().map { ($1, $0) })
            let s = original.semantics
            semantics = .init(orderedMarks: s.orderedMarks.map { .init(role: $0.role, vertexID: newIndex[$0.vertexID]!) },
                nozzleVertices: s.nozzleVertices.map { newIndex[$0]! }, lips: s.lips.map { newIndex[$0]! },
                knot: s.knot.map { newIndex[$0]! }, nozzleRoots: s.nozzleRoots.map { newIndex[$0]! }, outwardAxis: s.outwardAxis)
        }

        func sampledForRuntime() -> Self {
            let counts = [outer.count] + holes.map(\.count)
            let count = counts.reduce(0, +)
            // A pair-cost trigger for removing redundant samples. Core still
            // checks the actual eligible pairs and owns contact certification.
            guard Double(count) * Double(count - 1) / 2 > Double(SparseContactCoverage.maximumPairCount) else { return self }
            let left = semantics.orderedMarks.first { $0.role == .leftBodyJoin }!.vertexID
            let right = semantics.orderedMarks.first { $0.role == .rightBodyJoin }!.vertexID
            let forward = left <= right ? Array(left...right) : Array(left..<outer.count) + Array(0...right)
            var protected = Set(forward)
            if !protected.isSuperset(of: semantics.nozzleVertices) {
                protected = Set(outer.indices).subtracting(forward)
                protected.formUnion([left, right])
            }
            for join in [left, right] {
                protected.insert((join + outer.count - 1) % outer.count)
                protected.insert((join + 1) % outer.count)
            }
            protected.formUnion(semantics.orderedMarks.map(\.vertexID))

            // Apply at the authored 1x scale, after exact scale and nozzle
            // placement are bound. Retry more conservatively for tight gaps.
            for tolerance in [0.00025, 0.000125] {
                let outerIDs = Self.sampleIndices(outer, protecting: protected, tolerance: tolerance)
                let holeIDs = holes.map { Self.sampleIndices($0, protecting: [], tolerance: tolerance) }
                guard outerIDs.count + holeIDs.reduce(0, { $0 + $1.count }) < count else { continue }
                let sampledOuter = outerIDs.map { outer[$0] }
                let sampledHoles = zip(holes, holeIDs).map { hole, ids in ids.map { hole[$0] } }
                guard Standard.samplingPreservesTopology(outer: sampledOuter, holes: sampledHoles,
                    originalOuter: outer, originalHoles: holes) else { continue }
                let sampling = Sampling(revision: "protected-contour-deviation-v1", toleranceMeters: tolerance,
                    originalLoopCounts: counts, retainedOuterIndices: outerIDs, retainedHoleIndices: holeIDs)
                return Self(original: self, sampledOuter: sampledOuter, sampledHoles: sampledHoles, sampling: sampling)
            }
            return self
        }

        private static func sampleIndices(_ points: [Vector2], protecting protected: Set<Int>, tolerance: Double) -> [Int] {
            let n = points.count
            var kept = protected
            // Exact extrema preserve the footprint. Keep sharp turns even if
            // their point-to-segment deviation happens to be small.
            kept.insert(points.indices.min { points[$0].x < points[$1].x }!)
            kept.insert(points.indices.max { points[$0].x < points[$1].x }!)
            kept.insert(points.indices.min { points[$0].y < points[$1].y }!)
            kept.insert(points.indices.max { points[$0].y < points[$1].y }!)
            let cornerCosine = cos(Double.pi / 12)
            for i in points.indices {
                let incoming = points[i] - points[(i + n - 1) % n]
                let outgoing = points[(i + 1) % n] - points[i]
                if incoming.dot(outgoing) <= cornerCosine * incoming.length * outgoing.length { kept.insert(i) }
            }
            guard kept.count >= 3 else { return Array(points.indices) }
            let fixed = kept.sorted()
            var arcs = Array(zip(fixed, Array(fixed.dropFirst()) + [fixed[0] + n]))
            while let (first, last) = arcs.popLast() {
                let segment = (points[first % n], points[last % n])
                var largest = tolerance
                var split: Int?
                for i in (first + 1)..<last {
                    let point = points[i % n]
                    let distance = point.distance(to: PolygonMath.closestPoint(on: segment.0, segment.1, to: point))
                    if distance > largest { largest = distance; split = i }
                }
                if let split {
                    kept.insert(split % n)
                    arcs.append((first, split))
                    arcs.append((split, last))
                }
            }
            return kept.sorted()
        }

        fileprivate func verify() throws {
            let rebuilt: Boundary
            if let standard {
                rebuilt = Boundary(try Standard.prepare(cut: standard.cut, recipe: standard.recipe))
            } else {
                let reparsed = try CustomShapeGeometryInput.prepare(id: input.id, sourceSVG: input.sourceSVG,
                    expectedSourceSHA256: input.sourceSHA256, options: input.requestedOptions)
                rebuilt = try Boundary(preserving: reparsed)
            }
            guard (sampling == nil ? rebuilt : rebuilt.sampledForRuntime()) == self else { throw PreparationError.boundaryDrift }
        }
    }
    struct Prepared {
        let boundary: Boundary
        let plan: RegionPlan
        let interior: InteriorMesh
        let mapping: BoundaryMap
        let material: Material
        let budget: Budget
        var interiorSpacingFactor = Triangulator.Options().steinerSpacingFactor
        var stage: Stage { .standardMeshPrepared }
        /// No D/M, Delta, areaTables or rest values are fabricated to satisfy a wrapper.
        func standardSSFInputBytes() throws -> Data { throw PreparationError.incompleteDerivedFields }
    }

    static func prepare(boundary: CustomShapeStandardNeckBoundary,
                        regions specification: RegionSpecification, material: Material,
                        triangulation: Triangulator.Options, accuracy: Accuracy, limits: Limits) throws -> Prepared {
        try prepare(boundary: Boundary(boundary), regions: specification, material: material,
                    triangulation: triangulation, accuracy: accuracy, limits: limits)
    }

    static func prepare(boundary: Boundary, regions specification: RegionSpecification, material: Material,
                        triangulation: Triangulator.Options, accuracy: Accuracy, limits: Limits,
                        adaptiveSeedPlanEntryLimit: Int? = nil) throws -> Prepared {
        // Apply cheap allocation/work bounds BEFORE upstream quadratic reconstruction.
        let ringCounts = [boundary.outer.count] + boundary.holes.map(\.count)
        guard ringCounts.allSatisfy({ $0 >= 3 }), limitsAreValid(limits) else { throw PreparationError.invalidParameters }
        _ = try boundedSum(specification.nonNozzleSideVertexIDs.values.flatMap { $0.map(\.count) }, limit: limits.regionEdges)
        guard Set(specification.nonNozzleSideVertexIDs.keys).isSubset(of: Set(specification.nonNozzleThroats.map(\.name))) else { throw PreparationError.invalidRegions }
        let nb = try boundedSum(ringCounts, limit: limits.boundaryVertices)
        _ = try boundedSum([specification.chambers.count, specification.nonNozzleThroats.count, 1], limit: limits.regions)
        _ = try boundedSum(specification.chambers.flatMap { [$0.vertexIDs.count, $0.adjacentThroats.count, $0.adjacentChambers.count] } + specification.nonNozzleThroats.flatMap { [$0.vertexIDs.count, $0.neighbors.count, $0.sideRanges.count] } + [6], limit: limits.regionEdges)
        _ = try boundedProduct(nb, nb, limit: limits.quadraticPairs)
        try boundary.verify()
        guard valid(material, accuracy), triangulation.steinerSpacingFactor.isFinite,
              triangulation.steinerSpacingFactor > 0, triangulation.boundaryClearance.isFinite,
              triangulation.boundaryClearance >= 0 else { throw PreparationError.invalidParameters }
        let old = boundary.outer + boundary.holes.flatMap { $0 }
        var oldOrder: [Int] = [], loops: [LoopInfo] = [], offset = 0
        for (index, count) in ringCounts.enumerated() {
            let ring = Array(offset..<(offset + count))
            let area = PolygonMath.signedArea(of: old, indices: ring)
            guard area.isFinite, area != 0 else { throw PreparationError.invalidSemantics }
            var order = (area > 0) == (index == 0) ? ring : Array(ring.reversed())
            // Stable actual role, not a round row number or proximity guess.
            let anchor: Int
            if index == 0 {
                guard let mark = boundary.semantics.orderedMarks.first(where: { $0.role == .leftBodyJoin }) else { throw PreparationError.invalidSemantics }
                anchor = mark.vertexID
            } else { anchor = offset }
            guard let start = order.firstIndex(of: anchor) else { throw PreparationError.invalidSemantics }
            order = Array(order[start...]) + Array(order[..<start])
            loops.append(LoopInfo(kind: index == 0 ? .outer : .hole, start: oldOrder.count, count: count))
            oldOrder += order
            offset += count
        }
        var oldToNew = Array(repeating: -1, count: nb)
        for (new, oldID) in oldOrder.enumerated() { oldToNew[oldID] = new }
        let positions = oldOrder.map { old[$0] }
        var edges: [EdgeMap] = []
        for loop in loops {
            for k in 0..<loop.count {
                let a = loop.start + k, b = loop.start + (k + 1) % loop.count
                let oa = oldOrder[a], ob = oldOrder[b]
                let oldRingStart = ringCounts.prefix(loops.firstIndex(of: loop)!).reduce(0, +)
                let next = oldRingStart + (oa - oldRingStart + 1) % loop.count
                edges.append(EdgeMap(oldStartID: next == ob ? oa : ob, newStartID: a, reversed: next != ob))
            }
        }
        var roleIDs: [CustomShapeStandardNeckBoundary.Role: Int] = [:]
        for mark in boundary.semantics.orderedMarks {
            guard oldToNew.indices.contains(mark.vertexID), roleIDs[mark.role] == nil else { throw PreparationError.invalidSemantics }
            roleIDs[mark.role] = oldToNew[mark.vertexID]
        }
        guard roleIDs.count == (boundary.standard == nil ? 8 : 12) else { throw PreparationError.invalidSemantics }
        var frozen: [Int: Int] = [:]
        for (i, source) in boundary.standardVertexSources.enumerated() {
            if case .frozenStandardVertex(let referenceID) = source {
                guard frozen[referenceID] == nil else { throw PreparationError.invalidSemantics }
                frozen[referenceID] = oldToNew[i]
            }
        }
        guard frozen.count == (boundary.standard == nil ? 0 : 44) else { throw PreparationError.invalidSemantics }
        let semanticRoles: [CustomShapeStandardNeckBoundary.Role] = [.leftRoot, .leftKnot, .leftLip, .rightLip, .rightKnot, .rightRoot]
        var nozzleIDs = semanticRoles.map { roleIDs[$0]! }
        let n = loops[0].count
        func consecutive(_ ids: [Int]) -> Bool { zip(ids, ids.dropFirst()).allSatisfy { ($0.0 + 1) % n == $0.1 } }
        if !consecutive(nozzleIDs) { nozzleIDs.reverse() }
        guard consecutive(nozzleIDs), Set(nozzleIDs) == Set(boundary.semantics.nozzleVertices.map { oldToNew[$0] }) else { throw PreparationError.invalidSemantics }
        var nozzle = NozzleIndices(regionName: "nozzle", vertices: nozzleIDs,
                                   lips: [CustomShapeStandardNeckBoundary.Role.leftLip, .rightLip].map { roleIDs[$0]! },
                                   knot: [CustomShapeStandardNeckBoundary.Role.leftKnot, .rightKnot].map { roleIDs[$0]! }, axis: boundary.semantics.outwardAxis)
        nozzle.tipThickening = material.nozzleTipThickening
        nozzle.maxStretchRatio = material.nozzleMaxStretchRatio
        nozzle.transitionLength = material.nozzleTransitionLengthMeters
        func mapIDs(_ ids: [Int]) throws -> [Int] {
            guard ids.count >= 3, ids.allSatisfy({ oldToNew.indices.contains($0) }) else { throw PreparationError.invalidRegions }
            var mapped = ids.map { oldToNew[$0] }
            if PolygonMath.signedArea(of: positions, indices: mapped) < 0 { mapped.reverse() }
            return mapped
        }
        var chambers = specification.chambers
        for i in chambers.indices { chambers[i].vertexIDs = try mapIDs(chambers[i].vertexIDs) }
        var throats = specification.nonNozzleThroats
        for i in throats.indices {
            guard !throats[i].isNozzle, !throats[i].sideRanges.isEmpty || specification.nonNozzleSideVertexIDs[throats[i].name] != nil else { throw PreparationError.invalidRegions }
            throats[i].vertexIDs = try mapIDs(throats[i].vertexIDs)
            var ranges: [ClosedRange<Int>] = []
            if let sides = specification.nonNozzleSideVertexIDs[throats[i].name] {
                guard sides.count == 2 else { throw PreparationError.invalidRegions }
                guard Set(sides[0]).isDisjoint(with: Set(sides[1])) else { throw PreparationError.invalidRegions }
                for side in sides {
                    guard side.count >= 4, Set(side).count == side.count,
                          side.allSatisfy({ $0 >= 0 && $0 < boundary.outer.count }) else { throw PreparationError.invalidRegions }
                    var mapped = side.map { oldToNew[$0] }
                    if mapped.first! > mapped.last! { mapped.reverse() }
                    guard zip(mapped, mapped.dropFirst()).allSatisfy({ $0.1 == $0.0 + 1 }),
                          mapped.allSatisfy({ throats[i].vertexIDs.contains($0) }),
                          zip(mapped, mapped.dropFirst()).allSatisfy({ a, b in
                              throats[i].vertexIDs.indices.contains { k in
                                  throats[i].vertexIDs[k] == a && throats[i].vertexIDs[(k + 1) % throats[i].vertexIDs.count] == b
                              }
                          }) else { throw PreparationError.invalidRegions }
                    ranges.append(mapped.first!...mapped.last!)
                }
            } else {
                for oldRange in throats[i].sideRanges {
                    guard oldRange.lowerBound >= 0, oldRange.upperBound < boundary.outer.count, oldRange.count >= 2 else { throw PreparationError.invalidRegions }
                    let mapped = oldRange.map { oldToNew[$0] }.sorted()
                    // Reject ranges crossing canonical start. Never enlarge a range across unrelated vertices.
                    guard zip(mapped, mapped.dropFirst()).allSatisfy({ $0.1 == $0.0 + 1 }) else { throw PreparationError.invalidRegions }
                    ranges.append(mapped.first!...mapped.last!)
                }
            }
            throats[i].sideRanges = ranges
        }
        var nozzleRanges: [ClosedRange<Int>] = []
        // Real root->knot->lip membrane sides, excluding the lip-to-lip edge.
        for side in [Array(nozzleIDs.prefix(3)), Array(nozzleIDs.suffix(3))] {
            guard zip(side, side.dropFirst()).allSatisfy({ $0.1 == $0.0 + 1 }) else { throw PreparationError.invalidSemantics }
            nozzleRanges.append(side.first!...side.last!)
        }
        var nozzleThroat = PlannedThroat(name: "nozzle", vertexIDs: nozzleIDs, sideRanges: nozzleRanges,
                                         neighbors: [specification.nozzleNeighbor], lambdaStd: material.nozzleLambdaStd, isNozzle: true)
        nozzleThroat.thicknessScale = material.nozzleThicknessScale
        throats.append(nozzleThroat)
        let plan = RegionPlan(positions: positions, loops: loops, chambers: chambers, throats: throats, nozzle: nozzle,
                              skeletonFeet: [], localWidths: [], warnings: ["Explicit region partition; skeleton diagnostics not computed. No three-state generation or certification."])
        var interiorOptions = triangulation
        let budget: Budget
        do {
            budget = try preflight(positions: positions, loops: loops, options: interiorOptions, limits: limits)
        } catch PreparationError.resourceLimit {
            guard let adaptiveSeedPlanEntryLimit else { throw PreparationError.resourceLimit }
            let fitted = try fittedInteriorSpacing(plan: plan, options: triangulation, limits: limits,
                                                  seedPlanEntryLimit: adaptiveSeedPlanEntryLimit)
            interiorOptions = fitted.options
            budget = fitted.budget
        }
        try validateRegions(plan, accuracy: accuracy, limits: limits)
        let interior = try Triangulator.build(positions: positions, loops: loops, options: interiorOptions)
        try validateInterior(interior, plan: plan, accuracy: accuracy, limits: limits)
        return Prepared(boundary: boundary, plan: plan, interior: interior,
                        mapping: BoundaryMap(oldToNew: oldToNew, newToOld: oldOrder, edges: edges, roleIDs: roleIDs, frozenStandardIDs: frozen),
                        material: material, budget: budget, interiorSpacingFactor: interiorOptions.steinerSpacingFactor)
    }

    private static func limitsAreValid(_ l: Limits) -> Bool {
        [l.boundaryVertices, l.regions, l.regionEdges, l.latticeCandidates, l.totalVertices,
         l.triangles, l.denseWeightCells, l.quadraticPairs, l.recoveryScanProxy].allSatisfy { $0 > 0 }
    }
    private static func valid(_ m: Material, _ a: Accuracy) -> Bool {
        [m.lambdaMax, m.nozzleLambdaStd, m.nozzleThicknessScale, m.nozzleMaxStretchRatio,
         m.nozzleTransitionLengthMeters, a.positionMeters, a.relativeArea, a.weightSum].allSatisfy { $0.isFinite && $0 > 0 }
        && m.nozzleTipThickening.count == 2 && m.nozzleTipThickening.allSatisfy { $0.isFinite && $0 > 0 }
        && a.relativeArea < 1 && a.weightSum < 1
    }
    private static func boundedSum(_ values: [Int], limit: Int) throws -> Int {
        var total = 0
        for value in values { guard value >= 0, value <= limit - total else { throw PreparationError.resourceLimit }; total += value }
        return total
    }
    private static func boundedProduct(_ a: Int, _ b: Int, limit: Int) throws -> Int {
        guard a >= 0, b >= 0, b == 0 || a <= limit / b else { throw PreparationError.resourceLimit }
        return a * b
    }

    private static func fittedInteriorSpacing(plan: RegionPlan, options: Triangulator.Options,
        limits: Limits, seedPlanEntryLimit: Int) throws -> (options: Triangulator.Options, budget: Budget) {
        let positions = plan.positions
        let chamberEntries = plan.chambers.flatMap { [$0.vertexIDs.count, $0.adjacentThroats.count, $0.adjacentChambers.count] }
        let throatEntries = plan.throats.flatMap { [$0.vertexIDs.count, $0.sideRanges.count, $0.neighbors.count] }
        // The seed exporter also counts triangle indices and both the weight
        // indices and values. Include those arrays before allocating a grid.
        func estimate(_ candidate: Triangulator.Options) throws -> Budget {
            let budget = try preflight(positions: positions, loops: plan.loops, options: candidate, limits: limits)
            let triangleIndices = try boundedProduct(budget.totalVertexUpperBound, 6, limit: seedPlanEntryLimit)
            let weightEntries = try boundedProduct(budget.denseWeightCellUpperBound, 2, limit: seedPlanEntryLimit)
            // Fixed positions plus three boundary mapping arrays, then both
            // per-vertex arrays for UV and boundary distance.
            let other = [4 * positions.count, plan.loops.count, budget.latticeCandidateUpperBound,
                         budget.totalVertexUpperBound, budget.totalVertexUpperBound, triangleIndices, weightEntries]
            _ = try boundedSum(other + chamberEntries + throatEntries, limit: seedPlanEntryLimit)
            return budget
        }
        // Spacing is measured in mean boundary edge lengths. The boundary
        // point count makes a grid step at least one perimeter, already wider
        // than either dimension of a valid outer loop and its contained holes.
        let maximumFactor = Double(positions.count)
        var failingFactor = options.steinerSpacingFactor
        guard failingFactor < maximumFactor else { throw PreparationError.resourceLimit }
        var passing = options
        passing.steinerSpacingFactor = min(maximumFactor,
            max(Triangulator.Options().steinerSpacingFactor, failingFactor * 2))
        var passingBudget: Budget
        while true {
            do {
                passingBudget = try estimate(passing)
                break
            } catch PreparationError.resourceLimit {
                guard passing.steinerSpacingFactor < maximumFactor else { throw PreparationError.resourceLimit }
                failingFactor = passing.steinerSpacingFactor
                passing.steinerSpacingFactor = min(maximumFactor, failingFactor * 2)
            }
        }
        // Only preflight runs while narrowing the interval. Keep the passing
        // side and stop within 1% of the finest spacing that fits the ceilings.
        while passing.steinerSpacingFactor - failingFactor > passing.steinerSpacingFactor * 0.01 {
            var probe = passing
            probe.steinerSpacingFactor = (passing.steinerSpacingFactor + failingFactor) / 2
            do {
                passingBudget = try estimate(probe)
                passing = probe
            } catch PreparationError.resourceLimit {
                failingFactor = probe.steinerSpacingFactor
            }
        }
        return (passing, passingBudget)
    }

    static func preflight(positions: [Vector2], loops: [LoopInfo], options: Triangulator.Options, limits: Limits) throws -> Budget {
        guard limitsAreValid(limits), positions.count >= 3, options.steinerSpacingFactor.isFinite,
              options.steinerSpacingFactor > 0, options.boundaryClearance.isFinite, options.boundaryClearance >= 0 else { throw PreparationError.invalidParameters }
        guard positions.count <= limits.boundaryVertices, positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw PreparationError.resourceLimit }
        var cursor = 0, perimeter = 0.0
        for loop in loops {
            guard loop.start == cursor, loop.count >= 3, loop.count <= positions.count - cursor else { throw PreparationError.invalidParameters }
            for k in 0..<loop.count {
                let length = positions[loop.start + k].distance(to: positions[loop.start + (k + 1) % loop.count])
                guard length.isFinite, length > 0 else { throw PreparationError.invalidParameters }
                perimeter += length
            }
            cursor += loop.count
        }
        guard cursor == positions.count, !loops.isEmpty, loops[0].kind == .outer,
              loops.dropFirst().allSatisfy({ $0.kind == .hole }) else { throw PreparationError.invalidParameters }
        let minX = positions.map(\.x).min()!, maxX = positions.map(\.x).max()!
        let minY = positions.map(\.y).min()!, maxY = positions.map(\.y).max()!
        let dx = maxX - minX, dy = maxY - minY
        let h = perimeter / Double(positions.count) * options.steinerSpacingFactor, hy = h * 0.866
        let magnitude = max(abs(minX), abs(maxX), abs(minY), abs(maxY), dx, dy, 1e-9)
        // Existing predicates use fourth-degree expressions and a 20*dmax supertriangle.
        let guardMagnitude = magnitude * 64
        guard dx.isFinite, dy.isFinite, dx > 0, dy > 0, h.isFinite, hy.isFinite, h > 0, hy > 0,
              pow(guardMagnitude, 4).isFinite, minX + h * 0.5 > minX, minY + h * 0.5 > minY,
              maxX + h > maxX, maxY + hy > maxY, h * options.boundaryClearance < .infinity else { throw PreparationError.invalidParameters }
        // +2 guards half-step starts and accumulated floating-point rounding. Reject before Int conversion.
        func count(_ extent: Double, _ step: Double) throws -> Int {
            let value = ceil(extent / step) + 2
            guard value.isFinite, value >= 0, value < Double(Int.max), value <= Double(limits.latticeCandidates) else { throw PreparationError.resourceLimit }
            return Int(value)
        }
        // A floating-point addition can advance by less than the mathematical step.
        // Bound every advance from below, rather than assuming exact repeated addition.
        let ulp = magnitude.ulp
        guard h > ulp * 8, hy > ulp * 8 else { throw PreparationError.invalidParameters }
        let candidates = try boundedProduct(count(dx, h - ulp), count(dy, hy - ulp), limit: limits.latticeCandidates)
        let total = try boundedSum([positions.count, candidates], limit: limits.totalVertices)
        let quadratic = try boundedProduct(total, total, limit: limits.quadraticPairs)
        let dense = try boundedProduct(candidates, positions.count, limit: limits.denseWeightCells)
        let triangles = try boundedProduct(total, 2, limit: limits.triangles)
        let scanSquare = try boundedProduct(triangles, triangles, limit: limits.recoveryScanProxy)
        // 201 covers the guard/final hasEdge calls; 12 covers three edges,
        // opposite-triangle searches and predicate/edge scans per triangle pair.
        let scan = try boundedProduct(try boundedProduct(positions.count, 201 * 12, limit: limits.recoveryScanProxy), scanSquare, limit: limits.recoveryScanProxy)
        return Budget(latticeCandidateUpperBound: candidates, totalVertexUpperBound: total, quadraticPairsUpperBound: quadratic,
                      recoveryScanProxy: scan, denseWeightCellUpperBound: dense)
    }

    private struct Edge: Hashable { let a: Int; let b: Int; var reverse: Edge { Edge(a: b, b: a) } }
    private static func pathEdges(_ ids: [Int]) -> [Edge] { ids.indices.map { Edge(a: ids[$0], b: ids[($0 + 1) % ids.count]) } }
    private static func boundaryEdges(_ loops: [LoopInfo]) -> Set<Edge> {
        Set(loops.flatMap { pathEdges(Array($0.start..<($0.start + $0.count))) })
    }
    static func validateRegions(_ p: RegionPlan, accuracy: Accuracy, limits: Limits) throws {
        let names = p.chambers.map(\.name) + p.throats.map(\.name)
        guard !p.chambers.isEmpty, names.count <= limits.regions, Set(names).count == names.count,
              names.allSatisfy({ !$0.isEmpty }), p.chambers.contains(where: { $0.name == p.throats.last!.neighbors.first }) else { throw PreparationError.invalidRegions }
        _ = try boundedSum(p.chambers.map { $0.vertexIDs.count } + p.throats.map { $0.vertexIDs.count }, limit: limits.regionEdges)
        for c in p.chambers {
            guard c.lambdaStd.isFinite, c.lambdaStd > 0, c.lambdaStdExplicit == true,
                  c.thicknessScale.map({ $0.isFinite && $0 > 0 }) == true,
                  c.maxLambdaFraction.map({ $0.isFinite && $0 > 0 && $0 <= 1 }) == true else { throw PreparationError.invalidRegions }
        }
        for t in p.throats {
            guard t.lambdaStd.isFinite, t.lambdaStd > 0, t.thicknessScale.map({ $0.isFinite && $0 > 0 }) == true,
                  !t.neighbors.isEmpty, Set(t.neighbors).count == t.neighbors.count,
                  t.neighbors.allSatisfy({ name in p.chambers.contains { $0.name == name } }) else { throw PreparationError.invalidRegions }
        }
        var owners: [Edge: [String]] = [:], totalArea = 0.0
        let paths = p.chambers.map { ($0.name, $0.vertexIDs) } + p.throats.map { ($0.name, $0.vertexIDs) }
        for (name, ids) in paths {
            guard ids.count >= 3, ids.allSatisfy({ p.positions.indices.contains($0) }) else { throw PreparationError.invalidRegions }
            let area = PolygonMath.signedArea(of: p.positions, indices: ids)
            guard area.isFinite, area > 0 else { throw PreparationError.invalidRegions }
            totalArea += area
            var local: [Edge: Int] = [:]
            for edge in pathEdges(ids) { guard edge.a != edge.b else { throw PreparationError.invalidRegions }; local[edge, default: 0] += 1 }
            // Keyhole bridges cancel within their own chamber. Duplicate membrane edges do not.
            for (edge, count) in local {
                let net = count - (local[edge.reverse] ?? 0)
                guard abs(net) <= 1 else { throw PreparationError.invalidRegions }
                if net == 1 { owners[edge, default: []].append(name) }
            }
        }
        let boundary = boundaryEdges(p.loops)
        for edge in boundary { guard owners[edge]?.count == 1, owners[edge.reverse] == nil else { throw PreparationError.invalidRegions } }
        var shared: [String: Set<String>] = [:]
        for (edge, name) in owners where !boundary.contains(edge) {
            guard !boundary.contains(edge.reverse), name.count == 1, let other = owners[edge.reverse], other.count == 1,
                  name[0] != other[0] else { throw PreparationError.invalidRegions }
            shared[name[0], default: []].insert(other[0])
        }
        for c in p.chambers {
            guard Set(c.adjacentThroats + c.adjacentChambers) == shared[c.name, default: []] else { throw PreparationError.invalidRegions }
        }
        for t in p.throats { guard Set(t.neighbors) == shared[t.name, default: []] else { throw PreparationError.invalidRegions } }
        let target = p.loops.reduce(0.0) { $0 + PolygonMath.signedArea(of: p.positions, indices: Array($1.start..<($1.start + $1.count))) }
        guard target.isFinite, target > 0, abs(totalArea - target) <= target * accuracy.relativeArea else { throw PreparationError.invalidRegions }
        let allEdges = Array(Set(paths.flatMap { pathEdges($0.1) }.map { $0.a < $0.b ? $0 : $0.reverse }))
        _ = try boundedProduct(allEdges.count, allEdges.count, limit: limits.quadraticPairs)
        // Reject intersecting chords, including hidden keyhole bridges, before triangulation.
        for i in allEdges.indices {
            let e = allEdges[i]
            for j in allEdges.indices where j > i {
                let f = allEdges[j]
                if conflicts(e, f, points: p.positions, eps: accuracy.positionMeters) {
                    throw PreparationError.invalidRegions
                }
            }
        }
    }
    private static func conflicts(_ e: Edge, _ f: Edge, points: [Vector2], eps: Double) -> Bool {
        let shared = Set([e.a, e.b]).intersection([f.a, f.b])
        if shared.isEmpty { return touches(points[e.a], points[e.b], points[f.a], points[f.b], eps: eps) }
        // Edges sharing one endpoint may meet there, but may not overlap further.
        if shared.count == 1 {
            let ea = shared.contains(e.a) ? e.b : e.a, fa = shared.contains(f.a) ? f.b : f.a
            return PolygonMath.closestPoint(on: points[e.a], points[e.b], to: points[fa]).distance(to: points[fa]) <= eps
                || PolygonMath.closestPoint(on: points[f.a], points[f.b], to: points[ea]).distance(to: points[ea]) <= eps
        }
        return false
    }
    private static func touches(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2, eps: Double) -> Bool {
        let ab = b - a, cd = d - c
        let x = ab.cross(c - a), y = ab.cross(d - a), z = cd.cross(a - c), w = cd.cross(b - c)
        if ((x > 0 && y < 0) || (x < 0 && y > 0)) && ((z > 0 && w < 0) || (z < 0 && w > 0)) { return true }
        return PolygonMath.closestPoint(on: a, b, to: c).distance(to: c) <= eps
            || PolygonMath.closestPoint(on: a, b, to: d).distance(to: d) <= eps
            || PolygonMath.closestPoint(on: c, d, to: a).distance(to: a) <= eps
            || PolygonMath.closestPoint(on: c, d, to: b).distance(to: b) <= eps
    }
    static func validateInterior(_ mesh: InteriorMesh, plan: RegionPlan, accuracy: Accuracy, limits: Limits) throws {
        let nb = plan.positions.count
        _ = try boundedSum([nb, mesh.interiorPoints.count], limit: limits.totalVertices)
        let points = plan.positions + mesh.interiorPoints
        guard !mesh.interiorPoints.isEmpty, !mesh.triangles.isEmpty, points.count <= limits.totalVertices,
              mesh.triangles.count <= limits.triangles, mesh.meanValueWeights.count == mesh.interiorPoints.count,
              mesh.boundaryDistance.count == points.count, mesh.uv.count == points.count,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), mesh.uv.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              mesh.boundaryDistance.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }) else { throw PreparationError.invalidInterior }
        _ = try boundedProduct(nb, mesh.interiorPoints.count, limit: limits.denseWeightCells)
        _ = try boundedProduct(points.count, points.count, limit: limits.quadraticPairs)
        for i in points.indices {
            for j in points.indices where j > i {
                guard points[i].distance(to: points[j]) > accuracy.positionMeters else { throw PreparationError.invalidInterior }
            }
        }
        var edgeCounts: [Edge: Int] = [:], area = 0.0, unique = Set<[Int]>()
        for triangle in mesh.triangles {
            guard triangle.count == 3, Set(triangle).count == 3, triangle.allSatisfy({ points.indices.contains($0) }),
                  unique.insert(triangle.sorted()).inserted else { throw PreparationError.invalidInterior }
            let a = points[triangle[0]], b = points[triangle[1]], c = points[triangle[2]]
            let signed = (b - a).cross(c - a) / 2
            guard signed.isFinite, signed > 0, Triangulator.insideMaterial((a + b + c) / 3, plan.positions, loops: plan.loops) else { throw PreparationError.invalidInterior }
            area += signed
            for edge in pathEdges(triangle) { edgeCounts[edge, default: 0] += 1 }
        }
        // Planarity of the ENTIRE mesh, not merely centroid inclusion.
        // Every hole edge is a constraint; no triangle edge may cross or touch a
        // nonincident constraint or another edge, including a vertex lying on it.
        let geometricEdges = Array(Set(edgeCounts.keys.map { $0.a < $0.b ? $0 : $0.reverse }))
        _ = try boundedProduct(geometricEdges.count, geometricEdges.count, limit: limits.quadraticPairs)
        for i in geometricEdges.indices {
            let e = geometricEdges[i]
            for j in geometricEdges.indices where j > i {
                let f = geometricEdges[j]
                if conflicts(e, f, points: points, eps: accuracy.positionMeters) {
                    throw PreparationError.invalidInterior
                }
            }
        }
        let boundary = boundaryEdges(plan.loops)
        for edge in boundary { guard edgeCounts[edge] == 1, edgeCounts[edge.reverse] == nil else { throw PreparationError.invalidInterior } }
        for (edge, count) in edgeCounts where !boundary.contains(edge) {
            guard !boundary.contains(edge.reverse), count == 1, edgeCounts[edge.reverse] == 1 else { throw PreparationError.invalidInterior }
        }
        let target = plan.loops.reduce(0.0) { $0 + PolygonMath.signedArea(of: plan.positions, indices: Array($1.start..<($1.start + $1.count))) }
        guard abs(area - target) <= target * accuracy.relativeArea else { throw PreparationError.invalidInterior }
        for (i, weights) in mesh.meanValueWeights.enumerated() {
            guard !weights.indices.isEmpty, weights.indices.count == weights.weights.count,
                  Set(weights.indices).count == weights.indices.count, weights.indices.allSatisfy({ $0 >= 0 && $0 < nb }),
                  weights.weights.allSatisfy(\.isFinite), abs(weights.weights.reduce(0, +) - 1) <= accuracy.weightSum else { throw PreparationError.invalidInterior }
            var reconstructed = Vector2.zero
            for (id, value) in zip(weights.indices, weights.weights) { reconstructed += plan.positions[id] * value }
            guard reconstructed.distance(to: mesh.interiorPoints[i]) <= accuracy.positionMeters,
                  Triangulator.insideMaterial(mesh.interiorPoints[i], plan.positions, loops: plan.loops) else { throw PreparationError.invalidInterior }
        }
    }
}
