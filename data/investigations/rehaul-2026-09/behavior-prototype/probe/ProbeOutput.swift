import Foundation

struct FrameRecord: Codable {
    let shape: String
    let scene: String
    let frame: Int
    let timeSeconds: Double
    let fill: Double
    let targetState: String
    let actualNetAreaSquareMeters: Double
    let holeAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let solverPressureNewtonsPerMeter: Double
    let neckAxialLengthMeters: Double?
    let neckRootWidthMeters: Double?
    let neckLipWidthMeters: Double?
    let rigidRemovedDeformationRMSMeters: Double
    let boundaryRigidRemovedDeformationRMSMeters: Double?
    let grabFollowingErrorMeters: Double?
    let residualSpeedRMSMetersPerSecond: Double
    let boundaryResidualSpeedRMSMetersPerSecond: Double?
    let initialTrueCrossings: Int
    let trueCrossings: Int
    let newTrueCrossings: Int
    let invertedTriangleCount: Int?
    let minimumTriangleSignedAreaRatio: Double?
    let maxEdgeStrain: Double
    let maxGroundPenetrationMeters: Double
    let stateFinite: Bool
    let ringOrientationValid: Bool
    let topologyValid: Bool
    let substepsCompleted: Int
    let stepCostSeconds: Double
    let substepCostSeconds: Double?
    let failure: String?
}

struct ProbeCheck: Codable {
    let name: String
    let status: String
    let observed: Double?
    let threshold: Double?
    let detects: String
    let failureAction: String
}

struct CrossingEvidence: Codable {
    let edgeA: [Int]
    let edgeB: [Int]
    let edgeAEndpointsMeters: [[Double]]
    let edgeBEndpointsMeters: [[Double]]
}

struct SceneSummary: Codable {
    let shape: String
    let scene: String
    let status: String
    let frameCount: Int
    let grabVertex: Int?
    let grabInitialPositionMeters: [Double]?
    let checks: [ProbeCheck]
    let peakRigidRemovedDeformationMeters: Double
    let peakBoundaryRigidRemovedDeformationMeters: Double?
    let peakFollowingErrorMeters: Double?
    let peakResidualSpeedMetersPerSecond: Double
    let peakNewTrueCrossings: Int
    let peakInvertedTriangles: Int?
    let minimumTriangleSignedAreaRatio: Double?
    let peakGroundPenetrationMeters: Double
    let medianSubstepCostSeconds: Double
    let p99SubstepCostSeconds: Double
    let failure: String?
    let firstFailureFrame: Int?
    let firstFailureCrossings: [CrossingEvidence]
}

enum ProbeOutput {
    static func writeCSV(_ records: [FrameRecord], to url: URL) throws {
        var lines = ["shape,scene,frame,time_s,fill,target_state,actual_area_m2,hole_area_m2,area_goal_m2,area_residual_m2,constitutive_pressure_N_per_m,solver_pressure_N_per_m,neck_axis_m,neck_root_width_m,neck_lip_width_m,rigid_removed_deformation_rms_m,boundary_rigid_removed_deformation_rms_m,grab_following_error_m,residual_speed_rms_m_per_s,boundary_residual_speed_rms_m_per_s,initial_true_crossings,true_crossings,new_true_crossings,inverted_triangles,minimum_triangle_signed_area_ratio,max_edge_strain,max_ground_penetration_m,state_finite,ring_orientation_valid,topology_valid,substeps_completed,step_cost_s,substep_cost_s,failure"]
        lines.reserveCapacity(records.count + 1)
        for value in records {
            let columns: [String] = [
                value.shape, value.scene, String(value.frame), number(value.timeSeconds), number(value.fill), value.targetState,
                number(value.actualNetAreaSquareMeters), number(value.holeAreaSquareMeters), number(value.areaGoalSquareMeters), number(value.areaResidualSquareMeters),
                number(value.constitutivePressureNewtonsPerMeter), number(value.solverPressureNewtonsPerMeter),
                optionalNumber(value.neckAxialLengthMeters), optionalNumber(value.neckRootWidthMeters), optionalNumber(value.neckLipWidthMeters),
                number(value.rigidRemovedDeformationRMSMeters), optionalNumber(value.boundaryRigidRemovedDeformationRMSMeters), optionalNumber(value.grabFollowingErrorMeters), number(value.residualSpeedRMSMetersPerSecond), optionalNumber(value.boundaryResidualSpeedRMSMetersPerSecond),
                String(value.initialTrueCrossings), String(value.trueCrossings), String(value.newTrueCrossings), optionalInteger(value.invertedTriangleCount), optionalNumber(value.minimumTriangleSignedAreaRatio), number(value.maxEdgeStrain),
                number(value.maxGroundPenetrationMeters), String(value.stateFinite), String(value.ringOrientationValid), String(value.topologyValid),
                String(value.substepsCompleted), number(value.stepCostSeconds), optionalNumber(value.substepCostSeconds), value.failure ?? ""
            ]
            lines.append(columns.map(csvEscape).joined(separator: ","))
        }
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    static func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url)
    }

    static func writeSVG(
        positions: [Vec2],
        loops: [AssetLoop],
        asset: ProbeAsset,
        title: String,
        grabVertex: Int?,
        to url: URL
    ) throws {
        let xs = positions.map(\.x)
        let ys = positions.map(\.y)
        let minX = xs.min() ?? 0
        let maxX = xs.max() ?? 1
        let minY = ys.min() ?? 0
        let maxY = ys.max() ?? 1
        let span = max(maxX - minX, maxY - minY, 1e-9)
        let scale = 760.0 / span
        func point(_ value: Vec2) -> (Double, Double) {
            let x = 70.0 + (value.x - minX) * scale
            let y = 830.0 - (value.y - minY) * scale
            return (x, y)
        }
        var path = ""
        for loop in loops {
            for (offset, index) in loop.indices.enumerated() {
                let p = point(positions[index])
                path += offset == 0 ? "M \(number(p.0)) \(number(p.1)) " : "L \(number(p.0)) \(number(p.1)) "
            }
            path += "Z "
        }
        func circle(_ index: Int, color: String, radius: Double = 5) -> String {
            let p = point(positions[index])
            return "<circle cx=\"\(number(p.0))\" cy=\"\(number(p.1))\" r=\"\(number(radius))\" fill=\"\(color)\"/>"
        }
        var markers = ""
        for index in [asset.rootPair.0, asset.rootPair.1] { markers += circle(index, color: "#087f5b") }
        for index in [asset.lipPair.0, asset.lipPair.1] { markers += circle(index, color: "#1971c2") }
        for index in [asset.knotPair.0, asset.knotPair.1] { markers += circle(index, color: "#e8590c") }
        if let grabVertex { markers += circle(grabVertex, color: "#c2255c", radius: 7) }
        let safeTitle = title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="900" height="900" viewBox="0 0 900 900">
        <rect width="900" height="900" fill="#f8f9fa"/>
        <text x="24" y="36" font-family="-apple-system, sans-serif" font-size="18" fill="#212529">\(safeTitle)</text>
        <path d="\(path)" fill="#74c0fc" fill-opacity="0.35" fill-rule="evenodd" stroke="#1864ab" stroke-width="2"/>
        \(markers)
        <g font-family="-apple-system, sans-serif" font-size="14" fill="#343a40">
        <text x="24" y="858">root green, lip blue, knot orange, grab magenta</text>
        <text x="24" y="880">world bounds x=[\(number(minX)),\(number(maxX))]m y=[\(number(minY)),\(number(maxY))]m</text>
        </g>
        </svg>
        """
        try svg.write(to: url, atomically: true, encoding: .utf8)
    }

    static func percentile(_ values: [Double], fraction: Double) -> Double {
        guard !values.isEmpty else { return .nan }
        let sorted = values.sorted()
        let index = min(max(Int(ceil(fraction * Double(sorted.count))) - 1, 0), sorted.count - 1)
        return sorted[index]
    }

    private static func number(_ value: Double) -> String { String(format: "%.12g", locale: Locale(identifier: "en_US_POSIX"), value) }
    private static func optionalNumber(_ value: Double?) -> String { value.map(number) ?? "" }
    private static func optionalInteger(_ value: Int?) -> String { value.map(String.init) ?? "" }
    private static func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
