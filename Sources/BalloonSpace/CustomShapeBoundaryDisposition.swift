import Foundation

/// Work routing for authored boundaries, never runtime/render admission.
enum CustomShapeBoundaryDisposition: String, Codable, Sendable {
    case unclassified, repairBoundary, partitionMaterialCharts, bindMaterialChartOwnership, validateRenderContinuity, repairReferenceRenderMapping, validateDynamicContinuity
    case v3ValidationPassed

    static func read(receipt: Data, expectedMeshSHA256: String, state: String = "standard") -> Self {
        guard let object = try? JSONSerialization.jsonObject(with: receipt) as? [String: Any],
              let report = object["boundarySemantics"] as? [String: Any],
              report["schema"] as? String == "authoring-boundary-semantics/1",
              report["meshSHA256"] as? String == expectedMeshSHA256,
              report["renderAdmitted"] as? Bool == false,
              let states = report["states"] as? [String: Any],
              let boundary = states[state] as? [String: Any],
              let consistent = boundary["boundaryIncidenceConsistent"] as? Bool,
              let nonDisk = boundary["nonDiskVertices"] as? [Any],
              boundary["renderAdmitted"] as? Bool == false else { return .unclassified }
        if !consistent { return .repairBoundary }
        if !nonDisk.isEmpty { return .partitionMaterialCharts }
        if let mapping = boundary["renderChartMapping"] as? [String: Any],
           mapping["format"] as? String == "existing-render-chart-mapping-v1",
           mapping["sourceMeshSHA256"] as? String == expectedMeshSHA256,
           mapping["status"] as? String == "fullyAssigned",
           mapping["mappingComplete"] as? Bool == true,
           mapping["runtimeAdmitted"] as? Bool == false,
           let rows = mapping["unresolvedRows"] as? [Any], rows.isEmpty,
           let faces = mapping["unresolvedFaces"] as? [Any], faces.isEmpty {
            // Source-bound static evidence can route subsequent work, never
            // assert dynamic trajectories or grant runtime admission.
            if let continuity = boundary["referenceRenderContinuity"] as? [String: Any],
               continuity["sourceMeshSHA256"] as? String == expectedMeshSHA256,
               let identity = mapping["boundaryIdentitySHA256"] as? String,
               continuity["boundaryIdentitySHA256"] as? String == identity,
               continuity["scope"] as? String == "saved-keyframes-only",
               continuity["runtimeAdmitted"] as? Bool == false {
                switch continuity["status"] as? String {
                case "referenceKeyframesConsistent": return .validateDynamicContinuity
                case "referenceViolation": return .repairReferenceRenderMapping
                default: break
                }
            }
            return .validateRenderContinuity
        }
        if let ownership = boundary["materialEdgeOwnership"] as? [String: Any],
           ownership["status"] as? String == "existing-seed-material-edge-owners-bound" {
            // Boundary regions have been traced, but they are NOT UV/pressure charts.
            return .bindMaterialChartOwnership
        }
        return boundary["simpleBoundaryTopology"] as? Bool == true ? .validateRenderContinuity : .unclassified
    }
}
