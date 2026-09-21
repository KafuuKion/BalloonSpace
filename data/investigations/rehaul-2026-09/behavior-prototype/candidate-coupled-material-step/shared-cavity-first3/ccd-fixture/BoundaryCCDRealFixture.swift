import Foundation

private struct ReplayEdgePair: Decodable {
    let edgeA: [Int]
    let edgeB: [Int]
}

private struct ReplayFrame: Decodable {
    let frame: Int
    let trueCrossings: [ReplayEdgePair]
    let positionsMeters: [[Double]]
}

private struct ReplayInput: Decodable {
    let outerLoopIndices: [Int]
    let holeLoopIndices: [Int]
    let nozzleVertices: [Int]
    let knotVertices: [Int]
    let frames: [ReplayFrame]
}

private struct EdgeClassification: Codable {
    let region: String
    let hasNozzleVertex: Bool
    let hasKnotVertex: Bool
}

private struct FixtureOutput: Codable {
    let source: String
    let limitation: String
    let fraction: Double
    let verifiedFraction: Double
    let firstEdgeID: [String: Int]
    let secondEdgeID: [String: Int]
    let firstVertices: [Int]
    let secondVertices: [Int]
    let firstClassification: EdgeClassification
    let secondClassification: EdgeClassification
    let matchesFinalStrictCrossingPair: Bool
    let contactKind: String
    let contactPointMeters: [Double]
    let closestPointsMeters: [[Double]]
    let minimumSegmentDistanceMeters: Double
    let contactDistanceToleranceMeters: Double
    let contactProjectionFraction: Double
    let preContactFraction: Double
    let preContactMinimumDistanceMeters: Double
    let halfFraction: Double
    let halfFractionMinimumDistanceMeters: Double
    let safeFraction: Double
    let safeFractionStrictCrossingCount: Int
    let firstEndpointsToSecondEdgeMeters: [Double]
    let secondEndpointsToFirstEdgeMeters: [Double]
}

private enum FixtureFailure: Error, CustomStringConvertible {
    case invalid(String)

    var description: String {
        switch self {
        case let .invalid(message): return message
        }
    }
}

private struct ClosestCandidate {
    let kind: String
    let point: Vec2
    let projection: Vec2
    let distance: Double
    let projectionFraction: Double
}

@main
enum BoundaryCCDRealFixture {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let inputIndex = arguments.firstIndex(of: "--input"), inputIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw FixtureFailure.invalid("usage: --input replay.json --output result.json")
        }
        let inputURL = URL(fileURLWithPath: arguments[inputIndex + 1])
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let input = try JSONDecoder().decode(ReplayInput.self, from: Data(contentsOf: inputURL))
        guard let firstFrame = input.frames.first(where: { $0.frame == 1 }),
              let secondFrame = input.frames.first(where: { $0.frame == 2 }) else {
            throw FixtureFailure.invalid("replay must contain frames 1 and 2")
        }
        let start = firstFrame.positionsMeters.map { Vec2(x: $0[0], y: $0[1]) }
        let end = secondFrame.positionsMeters.map { Vec2(x: $0[0], y: $0[1]) }
        let direction = zip(start, end).map { $1 - $0 }
        let rings = [Ring(indices: input.outerLoopIndices, role: .outer), Ring(indices: input.holeLoopIndices, role: .hole)]
        guard let contact = BoundaryCCD.earliestContact(positions: start, displacements: direction, rings: rings) else {
            throw FixtureFailure.invalid("expected real treble contact but BoundaryCCD returned nil")
        }
        guard contact.fraction > 0.0, contact.fraction < 1.0 else {
            throw FixtureFailure.invalid("expected 0<tau<1, got \(contact.fraction)")
        }
        let firstVertices = vertices(contact.first, rings: rings)
        let secondVertices = vertices(contact.second, rings: rings)
        let firstClassification = classify(contact.first, vertices: firstVertices, input: input)
        let secondClassification = classify(contact.second, vertices: secondVertices, input: input)
        guard firstClassification.region == "outer-body", secondClassification.region == "outer-body" else {
            throw FixtureFailure.invalid("expected outer-body pair, got \(firstClassification.region) and \(secondClassification.region)")
        }
        let matches = secondFrame.trueCrossings.contains { pair in
            samePair(firstVertices, secondVertices, pair.edgeA, pair.edgeB)
        }
        let verifiedFraction = contact.fraction
        let positionsAtContact = positions(start: start, direction: direction, fraction: verifiedFraction)
        let a0 = positionsAtContact[firstVertices[0]], a1 = positionsAtContact[firstVertices[1]]
        let b0 = positionsAtContact[secondVertices[0]], b1 = positionsAtContact[secondVertices[1]]
        let candidates = [
            candidate(kind: "firstVertex0-to-secondEdge", point: a0, edge0: b0, edge1: b1),
            candidate(kind: "firstVertex1-to-secondEdge", point: a1, edge0: b0, edge1: b1),
            reversed(candidate(kind: "secondVertex0-to-firstEdge", point: b0, edge0: a0, edge1: a1)),
            reversed(candidate(kind: "secondVertex1-to-firstEdge", point: b1, edge0: a0, edge1: a1)),
        ]
        let closest = candidates.min { $0.distance < $1.distance }!
        let contactTolerance = 1e-10 // m, diagnostic assertion only
        let preContactFraction = contact.fraction * 0.9999
        let halfFraction = contact.fraction * 0.5
        let safeFraction = contact.fraction * 0.9
        let preContactDistance = pairDistance(
            positions: positions(start: start, direction: direction, fraction: preContactFraction),
            firstVertices: firstVertices,
            secondVertices: secondVertices
        )
        let halfDistance = pairDistance(
            positions: positions(start: start, direction: direction, fraction: halfFraction),
            firstVertices: firstVertices,
            secondVertices: secondVertices
        )
        let safeCrossingCount = strictCrossings(
            positions: positions(start: start, direction: direction, fraction: safeFraction),
            rings: rings
        )
        let output = FixtureOutput(
            source: "treble sharedCavity authorized replay frames 1 and 2",
            limitation: "linear interpolation fixture x(t)=x_frame1+t*(x_frame2-x_frame1); this is not the original nonlinear Gauss-Newton outer trajectory",
            fraction: contact.fraction,
            verifiedFraction: verifiedFraction,
            firstEdgeID: ["ring": contact.first.ring, "edge": contact.first.edge],
            secondEdgeID: ["ring": contact.second.ring, "edge": contact.second.edge],
            firstVertices: firstVertices,
            secondVertices: secondVertices,
            firstClassification: firstClassification,
            secondClassification: secondClassification,
            matchesFinalStrictCrossingPair: matches,
            contactKind: closest.kind,
            contactPointMeters: [(closest.point.x + closest.projection.x) * 0.5, (closest.point.y + closest.projection.y) * 0.5],
            closestPointsMeters: [[closest.point.x, closest.point.y], [closest.projection.x, closest.projection.y]],
            minimumSegmentDistanceMeters: closest.distance,
            contactDistanceToleranceMeters: contactTolerance,
            contactProjectionFraction: closest.projectionFraction,
            preContactFraction: preContactFraction,
            preContactMinimumDistanceMeters: preContactDistance,
            halfFraction: halfFraction,
            halfFractionMinimumDistanceMeters: halfDistance,
            safeFraction: safeFraction,
            safeFractionStrictCrossingCount: safeCrossingCount,
            firstEndpointsToSecondEdgeMeters: [pointSegmentDistance(a0, b0, b1), pointSegmentDistance(a1, b0, b1)],
            secondEndpointsToFirstEdgeMeters: [pointSegmentDistance(b0, a0, a1), pointSegmentDistance(b1, a0, a1)]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(output).write(to: outputURL)
        guard closest.distance <= contactTolerance else {
            throw FixtureFailure.invalid("returned pair is not in contact at verified tau: distance=\(closest.distance)m threshold=\(contactTolerance)m")
        }
        guard preContactDistance > contactTolerance else {
            throw FixtureFailure.invalid("returned pair lacks positive separation before tau: distance=\(preContactDistance)m threshold=\(contactTolerance)m")
        }
        guard safeCrossingCount == 0 else {
            throw FixtureFailure.invalid("0.9*tau has \(safeCrossingCount) independent strict boundary crossings")
        }
        guard halfDistance > contactTolerance else {
            throw FixtureFailure.invalid("0.5*tau unexpectedly reaches contact: distance=\(halfDistance)m threshold=\(contactTolerance)m")
        }
        print("PASS tau=\(output.fraction) first=\(output.firstVertices) second=\(output.secondVertices) region=\(output.firstClassification.region)/\(output.secondClassification.region) contact=\(output.contactPointMeters) minDistance=\(output.minimumSegmentDistanceMeters)")
    }

    private static func vertices(_ id: BoundaryEdgeID, rings: [Ring]) -> [Int] {
        let indices = rings[id.ring].indices
        return [indices[id.edge], indices[(id.edge + 1) % indices.count]]
    }

    private static func classify(_ id: BoundaryEdgeID, vertices: [Int], input: ReplayInput) -> EdgeClassification {
        let vertexSet = Set(vertices)
        let nozzle = Set(input.nozzleVertices)
        let knot = Set(input.knotVertices)
        let region: String
        if id.ring == 1 {
            region = "hole"
        } else if vertexSet.isSubset(of: nozzle) {
            region = "outer-neck"
        } else {
            region = "outer-body"
        }
        return EdgeClassification(region: region, hasNozzleVertex: !vertexSet.isDisjoint(with: nozzle), hasKnotVertex: !vertexSet.isDisjoint(with: knot))
    }

    private static func samePair(_ first: [Int], _ second: [Int], _ expectedA: [Int], _ expectedB: [Int]) -> Bool {
        (Set(first) == Set(expectedA) && Set(second) == Set(expectedB)) || (Set(first) == Set(expectedB) && Set(second) == Set(expectedA))
    }

    private static func candidate(kind: String, point: Vec2, edge0: Vec2, edge1: Vec2) -> ClosestCandidate {
        let value = closestPoint(point, edge0, edge1)
        return ClosestCandidate(kind: kind, point: point, projection: value.point, distance: (point - value.point).length, projectionFraction: value.fraction)
    }

    private static func reversed(_ value: ClosestCandidate) -> ClosestCandidate {
        ClosestCandidate(kind: value.kind, point: value.projection, projection: value.point, distance: value.distance, projectionFraction: value.projectionFraction)
    }

    private static func closestPoint(_ point: Vec2, _ edge0: Vec2, _ edge1: Vec2) -> (point: Vec2, fraction: Double) {
        let edge = edge1 - edge0
        if edge.lengthSquared == 0.0 { return (edge0, 0.0) }
        let fraction = min(max(Vec2.dot(point - edge0, edge) / edge.lengthSquared, 0.0), 1.0)
        return (edge0 + edge * fraction, fraction)
    }

    private static func pointSegmentDistance(_ point: Vec2, _ edge0: Vec2, _ edge1: Vec2) -> Double {
        (point - closestPoint(point, edge0, edge1).point).length
    }

    private static func positions(start: [Vec2], direction: [Vec2], fraction: Double) -> [Vec2] {
        zip(start, direction).map { $0 + $1 * fraction }
    }

    private static func pairDistance(positions: [Vec2], firstVertices: [Int], secondVertices: [Int]) -> Double {
        let a0 = positions[firstVertices[0]], a1 = positions[firstVertices[1]]
        let b0 = positions[secondVertices[0]], b1 = positions[secondVertices[1]]
        return [
            pointSegmentDistance(a0, b0, b1), pointSegmentDistance(a1, b0, b1),
            pointSegmentDistance(b0, a0, a1), pointSegmentDistance(b1, a0, a1),
        ].min()!
    }

    private static func strictCrossings(positions: [Vec2], rings: [Ring]) -> Int {
        var edges: [(Int, Int)] = []
        for ring in rings {
            for offset in ring.indices.indices {
                edges.append((ring.indices[offset], ring.indices[(offset + 1) % ring.indices.count]))
            }
        }
        var count = 0
        for firstIndex in edges.indices {
            let first = edges[firstIndex]
            for secondIndex in edges.indices where secondIndex > firstIndex {
                let second = edges[secondIndex]
                if first.0 == second.0 || first.0 == second.1 || first.1 == second.0 || first.1 == second.1 { continue }
                let a = positions[first.0], b = positions[first.1], c = positions[second.0], d = positions[second.1]
                let o1 = Vec2.cross(b - a, c - a), o2 = Vec2.cross(b - a, d - a)
                let o3 = Vec2.cross(d - c, a - c), o4 = Vec2.cross(d - c, b - c)
                if o1 * o2 < 0.0 && o3 * o4 < 0.0 { count += 1 }
            }
        }
        return count
    }
}
