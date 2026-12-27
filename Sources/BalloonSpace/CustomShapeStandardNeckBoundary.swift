import Foundation
import BalloonCore

/// Pure standard boundary candidate. No mesh, regions, material, SSF or certification.
struct CustomShapeStandardNeckBoundary: Equatable, Sendable {
    static let strategyRevision = "actual-cut-monotone-hermite-shared-mouth-translation-v2-2026-10-01"
    enum Stage: String, Sendable { case standardBoundaryPrepared }
    struct Recipe: Equatable, Sendable {
        let referenceRecipeID: String
        let referenceSHA256: String
        /// New engineering parameter, not a product default or historical waist law.
        let transitionHeightMeters: Double
        /// Polygon approximation budget per new waist side; not a physical gate.
        let transitionSegments: Int
    }
    enum VertexSource: Equatable, Sendable {
        case originalOuterVertex(Int)
        case originalOuterEdge(edge: Int, fraction: Double)
        case frozenStandardVertex(Int)
        case generatedWaist(side: Side, sample: Int)
    }
    enum EdgeSource: Equatable, Sendable {
        case originalOuterEdge(edge: Int, fromFraction: Double, toFraction: Double)
        case generatedAttachment
    }
    enum Side: String, Equatable, Sendable { case left, right }
    enum Role: String, Equatable, Sendable {
        case leftBodyJoin, rightBodyJoin, leftTubeTop, rightTubeTop
        case leftTubeBottom, rightTubeBottom, leftRoot, rightRoot
        case leftKnot, rightKnot, leftLip, rightLip
    }
    struct Mark: Equatable, Sendable { let role: Role; let vertexID: Int }
    struct Semantics: Equatable, Sendable {
        /// Sorted by output boundary order, never by round row number.
        let orderedMarks: [Mark]
        /// Historical six-point path in the retained boundary's winding.
        let nozzleVertices: [Int]
        let lips: [Int]
        let knot: [Int]
        /// First and last IDs of nozzleVertices, not the body cut pair.
        let nozzleRoots: [Int]
        let outwardAxis: Vector2
    }
    let cut: CustomShapeNeckCutGeometry
    let recipe: Recipe
    let outer: [Vector2]
    let vertexSources: [VertexSource]
    let edgeSources: [EdgeSource]
    /// Exact source hole coordinates and source local vertex IDs.
    let holes: [[Vector2]]
    let holeOriginalVertexIndices: [[Int]]
    let holeOriginalEdgeIndices: [[Int]]
    let arithmeticGuardMeters: Double
    let semantics: Semantics
    /// Axis remains at cut.frame.cutCenter even for an asymmetric cut.
    let actualCutMidpoint: Vector2
    let cutMidpointLateralOffsetMeters: Double
    let appliedTubeLengthMultiplier: Double
    var stage: Stage { .standardBoundaryPrepared }

    enum PreparationError: Error, Equatable {
        case cutDrift
        case referenceDrift
        case invalidRecipe
        case resourceLimit
        case cutTooNarrow
        case unsupportedBodyTangent
        case transitionNotMonotone
        case transitionHeightLimit(Double)
        case transitionHeightUnavailable
        case invalidBoundary
        case holeAffected
    }

    enum TransitionHeightPolicy: Equatable { case strict, reportLimit, fitDefault }

    struct Shoulder {
        let rise: Double
        let width: Double
        let slope: Double
    }

    static func transitionHeight(requested: Double, shoulders: [Shoulder], tolerance: Double,
                                 policy: TransitionHeightPolicy) throws -> Double {
        guard shoulders.contains(where: { !($0.slope * $0.rise <= 3 * $0.width) }) else { return requested }
        guard policy != .strict else { throw PreparationError.transitionNotMonotone }
        // Neck tops translate by -h. For a different h, every axial rise
        // changes by the same amount; shoulder width and tangent stay fixed.
        let lower = max(tolerance, shoulders.map { requested - $0.rise + tolerance }.max() ?? 0)
        let upper = shoulders.filter { $0.slope > 0 }.map {
            requested - $0.rise + 3 * $0.width / $0.slope
        }.min() ?? .infinity
        // Leave a rounding margin when the waist is rebuilt from its new height.
        let safe = upper - max(tolerance, upper.ulp * 8)
        guard safe.isFinite, safe > lower, safe < requested else { throw PreparationError.transitionHeightUnavailable }
        guard policy == .fitDefault else { throw PreparationError.transitionHeightLimit(safe) }
        return safe
    }

    static func prepare(cut: CustomShapeNeckCutGeometry, recipe: Recipe,
                        transitionPolicy: TransitionHeightPolicy = .strict) throws -> Self {
        // Preserve upstream errors, including source hash and unsupported original-neck selection.
        let verified = try CustomShapeNeckCutGeometry.prepare(input: cut.input,
                                                               cutDepthMeters: cut.cutDepthMeters,
                                                               boundaryToleranceMeters: cut.boundaryToleranceMeters)
        guard verified == cut else { throw PreparationError.cutDrift }
        guard recipe.referenceRecipeID == FrozenRoundStandardNeckProfile.recipeID,
              recipe.referenceSHA256 == FrozenRoundStandardNeckProfile.sourceSHA256 else {
            throw PreparationError.referenceDrift
        }
        var h = recipe.transitionHeightMeters
        let eps = cut.arithmeticGuardMeters
        guard h.isFinite, (h * h).isFinite, h > eps * 32, recipe.transitionSegments >= 2 else {
            throw PreparationError.invalidRecipe
        }
        let fixedCount = FrozenRoundStandardNeckProfile.left.count + FrozenRoundStandardNeckProfile.right.count
        // Bound allocations and quadratic topology work before adding any points. Avoid integer overflow.
        guard recipe.transitionSegments <= CustomShapeNeckCutGeometry.maximumTotalLoopVertices / 2,
              fixedCount + recipe.transitionSegments * 2 + cut.retainedOriginalVertexIndices.count + 2
                + cut.holes.reduce(0, { $0 + $1.count }) <= CustomShapeNeckCutGeometry.maximumTotalLoopVertices else {
            throw PreparationError.resourceLimit
        }
        let frame = cut.frame
        let inward = frame.outwardAxis * -1
        func local(_ p: Vector2) -> Vector2 {
            let q = p - frame.cutCenter
            return Vector2(x: q.dot(frame.rightAxis), y: q.dot(inward))
        }
        func world(_ p: Vector2) -> Vector2 {
            frame.cutCenter + frame.rightAxis * p.x + inward * p.y
        }
        let leftJoin = local(frame.left.point), rightJoin = local(frame.right.point)
        let leftRef = FrozenRoundStandardNeckProfile.left
        let rightRef = FrozenRoundStandardNeckProfile.right
        guard leftJoin.x < leftRef.last!.x - eps * 32,
              rightJoin.x > rightRef.last!.x + eps * 32 else {
            throw PreparationError.cutTooNarrow
        }
        let multiplier = cut.input.conversionRecipe.neckLengthMultiplier
        guard multiplier.isFinite, multiplier >= 0.6, multiplier <= 1.5 else {
            throw PreparationError.invalidRecipe
        }
        let leftLength = leftRef.last!.y - leftRef[FrozenRoundStandardNeckProfile.leftTubeBottomOffset].y
        let rightLength = rightRef.last!.y - rightRef[FrozenRoundStandardNeckProfile.rightTubeBottomOffset].y
        let meanTubeLength = (leftLength + rightLength) / 2
        let commonShift = (1 - multiplier) * meanTubeLength
        // One shared translation preserves the ENTIRE mouth/closing across both sides.
        // Each tube length scales by multiplier; the tube-top midpoint stays fixed.
        // Because reference side lengths differ, individual top axial offsets change.
        func mappedProfile(_ ref: [Vector2], bottom: Int) -> [Vector2] {
            let tubeBottom = ref[bottom].y
            return ref.enumerated().map { index, p in
                let y = index < bottom ? p.y + commonShift : p.y + commonShift + (multiplier - 1) * (p.y - tubeBottom)
                return Vector2(x: p.x, y: y - h)
            }
        }
        var lp = mappedProfile(leftRef, bottom: FrozenRoundStandardNeckProfile.leftTubeBottomOffset)
        var rp = mappedProfile(rightRef, bottom: FrozenRoundStandardNeckProfile.rightTubeBottomOffset)

        struct Sample { let point: Vector2; let source: VertexSource; let roles: [Role] }
        func bodyTangent(_ join: CustomShapeNeckCutGeometry.Intersection) throws -> Vector2 {
            let neighbor: Vector2
            if cut.remainingOuter.first! == join.point { neighbor = cut.remainingOuter[1] }
            else if cut.remainingOuter.last! == join.point { neighbor = cut.remainingOuter[cut.remainingOuter.count - 2] }
            else { throw PreparationError.cutDrift }
            let delta = local(neighbor) - local(join.point)
            guard delta.y > eps, delta.x.isFinite, delta.y.isFinite else {
                throw PreparationError.unsupportedBodyTangent
            }
            return delta
        }
        func shoulder(_ side: Side, top: Vector2, join: Vector2,
                      intersection: CustomShapeNeckCutGeometry.Intersection) throws -> Shoulder {
            let sign = side == .left ? -1.0 : 1.0
            let dy = join.y - top.y
            let dw = sign * (join.x - top.x)
            let tangent = try bodyTangent(intersection)
            let endSlope = sign * tangent.x / tangent.y
            // This new cubic strategy is deliberately narrow. No slope clamp or corner smoothing.
            guard dy.isFinite, dy > eps * 32, dw.isFinite, dw > eps * 32,
                  endSlope.isFinite, endSlope >= 0 else {
                throw PreparationError.unsupportedBodyTangent
            }
            return Shoulder(rise: dy, width: dw, slope: endSlope)
        }
        if transitionPolicy != .strict {
            let shoulders = try [shoulder(.left, top: lp.last!, join: leftJoin, intersection: frame.left),
                                 shoulder(.right, top: rp.last!, join: rightJoin, intersection: frame.right)]
            h = try transitionHeight(requested: h, shoulders: shoulders, tolerance: eps * 32,
                                     policy: transitionPolicy)
            if h != recipe.transitionHeightMeters {
                lp = mappedProfile(leftRef, bottom: FrozenRoundStandardNeckProfile.leftTubeBottomOffset)
                rp = mappedProfile(rightRef, bottom: FrozenRoundStandardNeckProfile.rightTubeBottomOffset)
            }
        }
        func waist(_ side: Side, top: Vector2, join: Vector2,
                   intersection: CustomShapeNeckCutGeometry.Intersection) throws -> [Sample] {
            let sign = side == .left ? -1.0 : 1.0
            let span = try shoulder(side, top: top, join: join, intersection: intersection)
            let dy = span.rise, dw = span.width, m = span.slope * dy
            guard m.isFinite, m <= 3 * dw else { throw PreparationError.transitionNotMonotone }
            return (1..<recipe.transitionSegments).map { i in
                let t = Double(i) / Double(recipe.transitionSegments), t2 = t * t, t3 = t2 * t
                let w = sign * top.x + dw * (3 * t2 - 2 * t3) + m * (t3 - t2)
                return Sample(point: world(Vector2(x: sign * w, y: top.y + dy * t)),
                              source: .generatedWaist(side: side, sample: i), roles: [])
            }
        }
        let lw = try waist(.left, top: lp.last!, join: leftJoin, intersection: frame.left)
        let rw = try waist(.right, top: rp.last!, join: rightJoin, intersection: frame.right)
        func profileSamples(_ side: Side, _ points: [Vector2], _ ids: [Int], _ bottom: Int) -> [Sample] {
            points.enumerated().map { i, p in
                var roles: [Role] = []
                if i == 0 { roles.append(side == .left ? .leftLip : .rightLip) }
                if i == 1 { roles.append(side == .left ? .leftKnot : .rightKnot) }
                if i == 2 { roles.append(side == .left ? .leftRoot : .rightRoot) }
                if i == bottom { roles.append(side == .left ? .leftTubeBottom : .rightTubeBottom) }
                if i == points.count - 1 { roles.append(side == .left ? .leftTubeTop : .rightTubeTop) }
                return Sample(point: world(p), source: .frozenStandardVertex(ids[i]), roles: roles)
            }
        }
        let ls = profileSamples(.left, lp, FrozenRoundStandardNeckProfile.leftOriginalIDs, FrozenRoundStandardNeckProfile.leftTubeBottomOffset)
        let rs = profileSamples(.right, rp, FrozenRoundStandardNeckProfile.rightOriginalIDs, FrozenRoundStandardNeckProfile.rightTubeBottomOffset)
        let lj = Sample(point: frame.left.point, source: .originalOuterEdge(edge: frame.left.originalEdgeIndex, fraction: frame.left.fractionAlongOriginalEdge), roles: [.leftBodyJoin])
        let rj = Sample(point: frame.right.point, source: .originalOuterEdge(edge: frame.right.originalEdgeIndex, fraction: frame.right.fractionAlongOriginalEdge), roles: [.rightBodyJoin])
        // Canonical left join -> left tube -> mouth -> right tube -> right join.
        let attachment = [lj] + Array(lw.reversed()) + Array(ls.reversed()) + rs + rw + [rj]
        let bodyFirst = cut.remainingOuter.first! == frame.left.point ? lj : rj
        let bodyLast = cut.remainingOuter.last! == frame.left.point ? lj : rj
        let body = [bodyFirst] + zip(cut.remainingOuter.dropFirst().dropLast(), cut.retainedOriginalVertexIndices).map {
            Sample(point: $0.0, source: .originalOuterVertex($0.1), roles: [])
        } + [bodyLast]
        let replacement = bodyLast.point == frame.left.point ? attachment : Array(attachment.reversed())
        let samples = body + Array(replacement.dropFirst().dropLast())
        let points = samples.map(\.point)
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw PreparationError.invalidBoundary }
        let scale = max(points.map(\.x).max()! - points.map(\.x).min()!, points.map(\.y).max()! - points.map(\.y).min()!)
        guard scale.isFinite, (scale * scale).isFinite else { throw PreparationError.invalidBoundary }
        let boundaryGuard = max(eps, scale * Double.ulpOfOne * 128)
        guard simple(points, boundaryGuard), (signedArea(points) > 0) == (signedArea(cut.remainingOuter) > 0) else {
            throw PreparationError.invalidBoundary
        }
        for hole in cut.holes {
            guard hole.allSatisfy({ strictInside($0, points, boundaryGuard) }), !loopsTouch(hole, points, boundaryGuard) else {
                throw PreparationError.holeAffected
            }
        }
        let marks = samples.enumerated().flatMap { index, sample in sample.roles.map { Mark(role: $0, vertexID: index) } }
        func id(_ role: Role) -> Int { marks.first { $0.role == role }!.vertexID }
        let canonicalNozzle = [id(.leftRoot), id(.leftKnot), id(.leftLip), id(.rightLip), id(.rightKnot), id(.rightRoot)]
        let nozzlePath = bodyLast.point == frame.left.point ? canonicalNozzle : Array(canonicalNozzle.reversed())
        var edges = Array(repeating: EdgeSource.generatedAttachment, count: points.count)
        for i in 0..<(body.count - 1) {
            let edge: Int, from: Double
            switch body[i].source {
            case .originalOuterVertex(let index): edge = index; from = 0
            case .originalOuterEdge(let index, let fraction): edge = index; from = fraction
            default: throw PreparationError.cutDrift
            }
            let to: Double
            if case .originalOuterEdge(_, let fraction) = body[i + 1].source { to = fraction } else { to = 1 }
            edges[i] = .originalOuterEdge(edge: edge, fromFraction: from, toFraction: to)
        }
        let midpoint = (frame.left.point + frame.right.point) / 2
        let appliedRecipe = Recipe(referenceRecipeID: recipe.referenceRecipeID, referenceSHA256: recipe.referenceSHA256,
                                   transitionHeightMeters: h, transitionSegments: recipe.transitionSegments)
        return Self(cut: cut, recipe: appliedRecipe, outer: points, vertexSources: samples.map(\.source), edgeSources: edges,
                    holes: cut.holes, holeOriginalVertexIndices: cut.holes.map { Array($0.indices) },
                    holeOriginalEdgeIndices: cut.holes.map { Array($0.indices) }, arithmeticGuardMeters: boundaryGuard,
                    semantics: Semantics(orderedMarks: marks, nozzleVertices: nozzlePath,
                                         lips: [id(.leftLip), id(.rightLip)], knot: [id(.leftKnot), id(.rightKnot)],
                                         nozzleRoots: [nozzlePath.first!, nozzlePath.last!], outwardAxis: frame.outwardAxis),
                    actualCutMidpoint: midpoint, cutMidpointLateralOffsetMeters: (midpoint - frame.cutCenter).dot(frame.rightAxis),
                    appliedTubeLengthMultiplier: multiplier)
    }

    private static func distance(_ a: Vector2, _ b: Vector2) -> Double { hypot(a.x - b.x, a.y - b.y) }
    private static func cross(_ a: Vector2, _ b: Vector2) -> Double { a.x * b.y - a.y * b.x }
    private static func signedArea(_ p: [Vector2]) -> Double { p.indices.reduce(0) { $0 + cross(p[$1], p[($1 + 1) % p.count]) } / 2 }
    private static func segmentDistance(_ p: Vector2, _ a: Vector2, _ b: Vector2) -> Double {
        let v = b - a
        let t = min(1, max(0, (p - a).dot(v) / v.dot(v)))
        return distance(p, a + v * t)
    }
    private static func touches(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2, _ eps: Double) -> Bool {
        guard max(a.x, b.x) + eps >= min(c.x, d.x), max(c.x, d.x) + eps >= min(a.x, b.x),
              max(a.y, b.y) + eps >= min(c.y, d.y), max(c.y, d.y) + eps >= min(a.y, b.y) else { return false }
        if min(min(segmentDistance(a, c, d), segmentDistance(b, c, d)), min(segmentDistance(c, a, b), segmentDistance(d, a, b))) <= eps { return true }
        let ab = b - a, cd = d - c
        return ((cross(ab, c - a) > 0) != (cross(ab, d - a) > 0)) && ((cross(cd, a - c) > 0) != (cross(cd, b - c) > 0))
    }
    private static func simple(_ p: [Vector2], _ eps: Double) -> Bool {
        guard p.count >= 3, p.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), signedArea(p).isFinite,
              abs(signedArea(p)) > eps * eps else { return false }
        for i in p.indices {
            let j = (i + 1) % p.count, k = (i + 2) % p.count
            let edge = p[j] - p[i], next = p[k] - p[j]
            guard distance(p[i], p[j]) > eps else { return false }
            if abs(cross(edge, next)) <= eps * (hypot(edge.x, edge.y) + hypot(next.x, next.y)), edge.dot(next) < 0 { return false }
            for m in p.indices where m > i {
                let n = (m + 1) % p.count
                if m == j || n == i { continue }
                if touches(p[i], p[j], p[m], p[n], eps) { return false }
            }
        }
        return true
    }
    private static func loopsTouch(_ a: [Vector2], _ b: [Vector2], _ eps: Double) -> Bool {
        a.indices.contains { i in b.indices.contains { j in touches(a[i], a[(i + 1) % a.count], b[j], b[(j + 1) % b.count], eps) } }
    }

    static func samplingPreservesTopology(outer: [Vector2], holes: [[Vector2]],
                                          originalOuter: [Vector2], originalHoles: [[Vector2]]) -> Bool {
        guard holes.count == originalHoles.count, outer.count >= 3 else { return false }
        let magnitude = outer.reduce(1e-9) { max($0, abs($1.x), abs($1.y)) }
        let epsilon = magnitude * Double.ulpOfOne * 128
        guard simple(outer, epsilon), (signedArea(outer) > 0) == (signedArea(originalOuter) > 0) else { return false }
        for (index, hole) in holes.enumerated() {
            guard simple(hole, epsilon), (signedArea(hole) > 0) == (signedArea(originalHoles[index]) > 0),
                  hole.allSatisfy({ strictInside($0, outer, epsilon) }), !loopsTouch(outer, hole, epsilon) else { return false }
            for other in holes.prefix(index) {
                guard !loopsTouch(hole, other, epsilon), !strictInside(hole[0], other, epsilon),
                      !strictInside(other[0], hole, epsilon) else { return false }
            }
        }
        return true
    }
    private static func strictInside(_ p: Vector2, _ loop: [Vector2], _ eps: Double) -> Bool {
        guard loop.indices.allSatisfy({ segmentDistance(p, loop[$0], loop[($0 + 1) % loop.count]) > eps }) else { return false }
        var inside = false
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) { inside.toggle() }
        }
        return inside
    }
}
