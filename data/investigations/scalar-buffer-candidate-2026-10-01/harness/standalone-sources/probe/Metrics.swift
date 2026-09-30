import Foundation

struct BoundaryEdge: Equatable {
    let a: Int
    let b: Int
    let ring: Int
    let local: Int
    let ringCount: Int
}

struct Crossing: Codable, Equatable, Hashable {
    let edgeA0: Int
    let edgeA1: Int
    let edgeB0: Int
    let edgeB1: Int
}

struct ShapeMeasurement: Codable {
    let netAreaSquareMeters: Double
    let holeAreaSquareMeters: Double
    let rigidRemovedRMSMeters: Double
    let residualSpeedRMSMetersPerSecond: Double
    let trueCrossings: [Crossing]
}

struct TriangleMeasurement {
    let invertedCount: Int
    let minimumSignedAreaRatio: Double
}

enum ProbeGeometry {
    static func signedArea(_ positions: [Vec2], indices: [Int]) -> Double {
        guard indices.count >= 3 else { return 0 }
        var sum = 0.0
        for k in indices.indices {
            let a = positions[indices[k]]
            let b = positions[indices[(k + 1) % indices.count]]
            sum += a.x * b.y - a.y * b.x
        }
        return 0.5 * sum
    }

    static func netArea(_ positions: [Vec2], loops: [AssetLoop]) -> Double {
        var area = 0.0
        for loop in loops {
            let magnitude = abs(signedArea(positions, indices: loop.indices))
            area += loop.kind == "hole" ? -magnitude : magnitude
        }
        return area
    }

    static func holeArea(_ positions: [Vec2], loops: [AssetLoop]) -> Double {
        loops.reduce(0.0) { area, loop in
            guard loop.kind == "hole" else { return area }
            return area + abs(signedArea(positions, indices: loop.indices))
        }
    }

    static func boundaryEdges(_ loops: [AssetLoop]) -> [BoundaryEdge] {
        var edges: [BoundaryEdge] = []
        for (ringIndex, loop) in loops.enumerated() {
            for local in 0..<loop.count {
                edges.append(BoundaryEdge(
                    a: loop.start + local,
                    b: loop.start + (local + 1) % loop.count,
                    ring: ringIndex,
                    local: local,
                    ringCount: loop.count
                ))
            }
        }
        return edges
    }

    static func trueCrossings(_ positions: [Vec2], loops: [AssetLoop], epsilon: Double = 1e-10) -> [Crossing] {
        let edges = boundaryEdges(loops)
        var result: [Crossing] = []
        for i in edges.indices {
            let lhs = edges[i]
            for j in (i + 1)..<edges.count {
                let rhs = edges[j]
                if lhs.a == rhs.a || lhs.a == rhs.b || lhs.b == rhs.a || lhs.b == rhs.b { continue }
                if lhs.ring == rhs.ring {
                    let separation = abs(lhs.local - rhs.local)
                    if separation == 1 || separation == lhs.ringCount - 1 { continue }
                }
                if properIntersection(
                    positions[lhs.a], positions[lhs.b],
                    positions[rhs.a], positions[rhs.b],
                    epsilon: epsilon
                ) {
                    result.append(Crossing(edgeA0: lhs.a, edgeA1: lhs.b, edgeB0: rhs.a, edgeB1: rhs.b))
                }
            }
        }
        return result
    }

    private static func properIntersection(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2, epsilon: Double) -> Bool {
        let abC = orientation(a, b, c)
        let abD = orientation(a, b, d)
        let cdA = orientation(c, d, a)
        let cdB = orientation(c, d, b)
        if abs(abC) <= epsilon || abs(abD) <= epsilon || abs(cdA) <= epsilon || abs(cdB) <= epsilon {
            return false
        }
        return (abC > 0) != (abD > 0) && (cdA > 0) != (cdB > 0)
    }

    private static func orientation(_ a: Vec2, _ b: Vec2, _ c: Vec2) -> Double {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }

    static func distance(_ a: Vec2, _ b: Vec2) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    static func midpoint(_ positions: [Vec2], _ pair: (Int, Int)) -> Vec2 {
        Vec2(
            x: 0.5 * (positions[pair.0].x + positions[pair.1].x),
            y: 0.5 * (positions[pair.0].y + positions[pair.1].y)
        )
    }

    static func neckDimensions(_ positions: [Vec2], root: (Int, Int), lip: (Int, Int)) -> (axis: Double, root: Double, lip: Double) {
        let rootCenter = midpoint(positions, root)
        let lipCenter = midpoint(positions, lip)
        return (
            distance(rootCenter, lipCenter),
            distance(positions[root.0], positions[root.1]),
            distance(positions[lip.0], positions[lip.1])
        )
    }

    static func rigidRemovedRMS(current: [Vec2], reference: [Vec2], masses: [Double]) -> Double {
        guard current.count == reference.count, current.count == masses.count else { return .nan }
        let totalMass = masses.reduce(0, +)
        guard totalMass > 0 else { return .nan }
        var currentCenter = Vec2(x: 0, y: 0)
        var referenceCenter = Vec2(x: 0, y: 0)
        for i in current.indices {
            currentCenter.x += masses[i] * current[i].x
            currentCenter.y += masses[i] * current[i].y
            referenceCenter.x += masses[i] * reference[i].x
            referenceCenter.y += masses[i] * reference[i].y
        }
        currentCenter.x /= totalMass
        currentCenter.y /= totalMass
        referenceCenter.x /= totalMass
        referenceCenter.y /= totalMass
        var dot = 0.0
        var cross = 0.0
        for i in current.indices {
            let qx = reference[i].x - referenceCenter.x
            let qy = reference[i].y - referenceCenter.y
            let px = current[i].x - currentCenter.x
            let py = current[i].y - currentCenter.y
            dot += masses[i] * (qx * px + qy * py)
            cross += masses[i] * (qx * py - qy * px)
        }
        let angle = atan2(cross, dot)
        let cosine = cos(angle)
        let sine = sin(angle)
        var weightedSquared = 0.0
        for i in current.indices {
            let qx = reference[i].x - referenceCenter.x
            let qy = reference[i].y - referenceCenter.y
            let fittedX = currentCenter.x + cosine * qx - sine * qy
            let fittedY = currentCenter.y + sine * qx + cosine * qy
            let dx = current[i].x - fittedX
            let dy = current[i].y - fittedY
            weightedSquared += masses[i] * (dx * dx + dy * dy)
        }
        return sqrt(weightedSquared / totalMass)
    }

    static func residualSpeedRMS(positions: [Vec2], velocities: [Vec2], masses: [Double]) -> Double {
        guard positions.count == velocities.count, positions.count == masses.count else { return .nan }
        let totalMass = masses.reduce(0, +)
        guard totalMass > 0 else { return .nan }
        var center = Vec2(x: 0, y: 0)
        var translation = Vec2(x: 0, y: 0)
        for i in positions.indices {
            center.x += masses[i] * positions[i].x
            center.y += masses[i] * positions[i].y
            translation.x += masses[i] * velocities[i].x
            translation.y += masses[i] * velocities[i].y
        }
        center.x /= totalMass
        center.y /= totalMass
        translation.x /= totalMass
        translation.y /= totalMass
        var angularNumerator = 0.0
        var inertia = 0.0
        for i in positions.indices {
            let rx = positions[i].x - center.x
            let ry = positions[i].y - center.y
            let vx = velocities[i].x - translation.x
            let vy = velocities[i].y - translation.y
            angularNumerator += masses[i] * (rx * vy - ry * vx)
            inertia += masses[i] * (rx * rx + ry * ry)
        }
        let omega = inertia > 1e-18 ? angularNumerator / inertia : 0
        var weightedSquared = 0.0
        for i in positions.indices {
            let rx = positions[i].x - center.x
            let ry = positions[i].y - center.y
            let vx = velocities[i].x - translation.x + omega * ry
            let vy = velocities[i].y - translation.y - omega * rx
            weightedSquared += masses[i] * (vx * vx + vy * vy)
        }
        return sqrt(weightedSquared / totalMass)
    }

    static func measurement(current: [Vec2], reference: [Vec2], velocities: [Vec2], masses: [Double], loops: [AssetLoop]) -> ShapeMeasurement {
        ShapeMeasurement(
            netAreaSquareMeters: netArea(current, loops: loops),
            holeAreaSquareMeters: holeArea(current, loops: loops),
            rigidRemovedRMSMeters: rigidRemovedRMS(current: current, reference: reference, masses: masses),
            residualSpeedRMSMetersPerSecond: residualSpeedRMS(positions: current, velocities: velocities, masses: masses),
            trueCrossings: trueCrossings(current, loops: loops)
        )
    }

    static func triangleMeasurement(current: [Vec2], reference: [Vec2], triangles: [[Int]]) -> TriangleMeasurement {
        var invertedCount = 0
        var minimumRatio = Double.infinity
        for triangle in triangles {
            let referenceArea = signedArea(reference, indices: triangle)
            let currentArea = signedArea(current, indices: triangle)
            let ratio = currentArea / referenceArea
            if !ratio.isFinite || ratio <= 0 { invertedCount += 1 }
            minimumRatio = min(minimumRatio, ratio)
        }
        return TriangleMeasurement(invertedCount: invertedCount, minimumSignedAreaRatio: minimumRatio)
    }
}
