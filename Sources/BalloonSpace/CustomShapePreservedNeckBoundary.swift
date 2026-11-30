import BalloonCore
import BalloonMeshKit

/// Recognize a single authored cap and bind its existing vertices to the nozzle contract.
/// A successful recognition leaves the outer boundary and every hole untouched.
enum CustomShapePreservedNeckBoundary {
    static let revision = "selected-svg-neck-cap-v1"
    typealias Boundary = CustomShapeStandardNeckBoundary

    static func recognize(_ input: CustomShapeGeometryInput) throws -> Boundary.Semantics {
        guard case .preserveSVGNeck(let region) = input.selection else { throw unrecognized }
        guard input.conversionRecipe.neckLengthMultiplier == 1 else {
            throw CustomShapeGenerationFailure(code: "preserved_neck_length", reason: "保留原颈部时请将颈长保持为 1.00 倍。需要改变管长时可选择标准气嘴。")
        }
        let outer = input.outer
        let width = input.conversionRecipe.bodyBoundsSVG.width * input.conversionRecipe.metersPerSVGUnit
        let height = input.conversionRecipe.bodyBoundsSVG.height * input.conversionRecipe.metersPerSVGUnit
        let epsilon = max(width, height) * Double.ulpOfOne * 128
        let regionIDs = Array(region.indices)
        let selected = outer.map { point in
            Triangulator.pointInPolygon(point, region, indices: regionIDs) || region.indices.contains { edge in
                let closest = PolygonMath.closestPoint(on: region[edge], region[(edge + 1) % region.count], to: point)
                return closest.distance(to: point) <= epsilon
            }
        }
        let entries = outer.indices.filter { selected[$0] && !selected[($0 + outer.count - 1) % outer.count] }
        guard entries.count == 1, let entry = entries.first else { throw unrecognized }
        let arc = Array((0..<outer.count).lazy.map { (entry + $0) % outer.count }.prefix { selected[$0] })
        // Keep a shoulder on each side of the six consecutive nozzle vertices.
        guard arc.count >= 8, outer.count - arc.count >= 3 else { throw unrecognized }
        let first = outer[arc[0]], last = outer[arc[arc.count - 1]]
        let chord = last - first
        let span = chord.length
        guard span > epsilon else { throw unrecognized }
        let origin = (first + last) / 2
        let perpendicular = Vector2(x: -chord.y / span, y: chord.x / span)
        let signedOffsets = arc.dropFirst().dropLast().map { (outer[$0] - origin).dot(perpendicular) }
        let positive = signedOffsets.allSatisfy { $0 > epsilon }
        guard positive || signedOffsets.allSatisfy({ $0 < -epsilon }) else { throw unrecognized }
        let axis = positive ? perpendicular : -perpendicular
        let right = Vector2(x: -axis.y, y: axis.x)
        let heights = arc.map { (outer[$0] - origin).dot(axis) }
        let caps = (3..<(arc.count - 4)).compactMap { lipStart -> (index: Int, height: Double)? in
            let lipEnd = lipStart + 1
            // Both authored sidelines must advance root -> knot -> lip.
            guard heights[lipStart] - heights[lipStart - 1] > epsilon,
                  heights[lipStart - 1] - heights[lipStart - 2] > epsilon,
                  heights[lipEnd] - heights[lipEnd + 1] > epsilon,
                  heights[lipEnd + 1] - heights[lipEnd + 2] > epsilon,
                  abs((outer[arc[lipEnd]] - outer[arc[lipStart]]).dot(right)) > epsilon else { return nil }
            return (lipStart, min(heights[lipStart], heights[lipEnd]))
        }.sorted { $0.height > $1.height }
        guard let cap = caps.first,
              caps.count == 1 || cap.height - caps[1].height > epsilon else { throw unrecognized }
        let nozzle = Array(arc[(cap.index - 2)...(cap.index + 3)])
        let firstSideIsLeft = (outer[nozzle[0]] - outer[nozzle[5]]).dot(right) < 0
        let roles: [Boundary.Role] = [.leftRoot, .leftKnot, .leftLip, .rightLip, .rightKnot, .rightRoot]
        let canonical = firstSideIsLeft ? nozzle : Array(nozzle.reversed())
        var marks = zip(roles, canonical).map { Boundary.Mark(role: $0.0, vertexID: $0.1) }
        marks.append(.init(role: .leftBodyJoin, vertexID: firstSideIsLeft ? arc[0] : arc[arc.count - 1]))
        marks.append(.init(role: .rightBodyJoin, vertexID: firstSideIsLeft ? arc[arc.count - 1] : arc[0]))
        return .init(orderedMarks: marks.sorted { $0.vertexID < $1.vertexID }, nozzleVertices: nozzle,
                     lips: [canonical[2], canonical[3]], knot: [canonical[1], canonical[4]],
                     nozzleRoots: [nozzle[0], nozzle[5]], outwardAxis: axis)
    }

    private static let unrecognized = CustomShapeGenerationFailure(code: "preserved_neck_unavailable",
        reason: "选区未明确包含可用的单一气嘴。请调整原颈部选区，或明确选择标准气嘴。原草稿已保留。")
}
