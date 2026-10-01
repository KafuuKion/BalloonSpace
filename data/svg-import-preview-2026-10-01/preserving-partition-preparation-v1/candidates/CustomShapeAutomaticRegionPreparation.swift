import Foundation
import BalloonCore
import BalloonMeshKit

/// Only prepares a standard mesh. No product default, three-state mesh, SSF or certification is supplied.
enum CustomShapeAutomaticRegionPreparation {
    static let revision = "actual-standard-boundary-preserving-auto-regions-v1-2026-10-02"
    struct RegionMaterial: Equatable {
        let lambdaStd: Double
        let thicknessScale: Double
        let maxLambdaFraction: Double
    }
    struct Prepared {
        let mesh: CustomShapeStandardMeshBuilder.Prepared
        /// Diagnostics and ID bijection in the partitioner's own temporary coordinate order.
        let partition: PreservingPartitioner.Prepared
    }
    static func prepare(boundary: CustomShapeStandardNeckBoundary, partitionOptions: PreservingPartitioner.Options,
                        regionMaterial: RegionMaterial, material: CustomShapeStandardMeshBuilder.Material,
                        triangulation: Triangulator.Options, accuracy: CustomShapeStandardMeshBuilder.Accuracy,
                        limits: CustomShapeStandardMeshBuilder.Limits) throws -> Prepared {
        guard regionMaterial.lambdaStd.isFinite, regionMaterial.lambdaStd > 0,
              regionMaterial.thicknessScale.isFinite, regionMaterial.thicknessScale > 0,
              regionMaterial.maxLambdaFraction.isFinite, regionMaterial.maxLambdaFraction > 0,
              regionMaterial.maxLambdaFraction <= 1,
              partitionOptions.defaultLambdaStd == regionMaterial.lambdaStd,
              partitionOptions.nozzleLambdaStd == material.nozzleLambdaStd,
              partitionOptions.maximumVertices <= limits.boundaryVertices,
              partitionOptions.maximumQuadraticPairs <= limits.quadraticPairs,
              partitionOptions.maximumRegions <= limits.regions,
              partitionOptions.maximumRegionEdges <= limits.regionEdges,
              boundary.outer.count <= partitionOptions.maximumVertices else { throw CustomShapeStandardMeshBuilder.PreparationError.invalidParameters }
        // Bound reconstruction before validating the real source/recipe again.
        var count = boundary.outer.count
        for hole in boundary.holes {
            guard hole.count <= partitionOptions.maximumVertices - count else { throw CustomShapeStandardMeshBuilder.PreparationError.resourceLimit }
            count += hole.count
        }
        guard count > 0, count <= partitionOptions.maximumQuadraticPairs / count else { throw CustomShapeStandardMeshBuilder.PreparationError.resourceLimit }
        guard try CustomShapeStandardNeckBoundary.prepare(cut: boundary.cut, recipe: boundary.recipe) == boundary else { throw CustomShapeStandardMeshBuilder.PreparationError.boundaryDrift }
        let semanticRoles: [CustomShapeStandardNeckBoundary.Role] = [.leftRoot, .leftKnot, .leftLip, .rightLip, .rightKnot, .rightRoot]
        var roles: [CustomShapeStandardNeckBoundary.Role: Int] = [:]
        for mark in boundary.semantics.orderedMarks {
            guard boundary.outer.indices.contains(mark.vertexID), roles[mark.role] == nil else { throw CustomShapeStandardMeshBuilder.PreparationError.invalidSemantics }
            roles[mark.role] = mark.vertexID
        }
        guard roles.count == 12, semanticRoles.allSatisfy({ roles[$0] != nil }) else { throw CustomShapeStandardMeshBuilder.PreparationError.invalidSemantics }
        let path = semanticRoles.map { roles[$0]! }
        guard Set(path) == Set(boundary.semantics.nozzleVertices),
              Set([roles[.leftLip]!, roles[.rightLip]!]) == Set(boundary.semantics.lips),
              Set([roles[.leftKnot]!, roles[.rightKnot]!]) == Set(boundary.semantics.knot),
              Set([roles[.leftRoot]!, roles[.rightRoot]!]) == Set(boundary.semantics.nozzleRoots) else { throw CustomShapeStandardMeshBuilder.PreparationError.invalidSemantics }
        var frozen = Set<Int>(), excluded = Set<Int>()
        for (id, source) in boundary.vertexSources.enumerated() {
            switch source {
            case .frozenStandardVertex(let referenceID):
                guard frozen.insert(referenceID).inserted else { throw CustomShapeStandardMeshBuilder.PreparationError.invalidSemantics }
                excluded.insert(id)
            case .generatedWaist: excluded.insert(id)
            case .originalOuterVertex, .originalOuterEdge: break
            }
        }
        guard frozen.count == 44 else { throw CustomShapeStandardMeshBuilder.PreparationError.invalidSemantics }
        excluded.insert(roles[.leftBodyJoin]!); excluded.insert(roles[.rightBodyJoin]!)
        let p = try PreservingPartitioner.partition(outer: boundary.outer, holes: boundary.holes,
                                                    nozzlePath: path, excludedOuterIDs: excluded,
                                                    outwardAxis: boundary.semantics.outwardAxis, options: partitionOptions)
        var chambers = p.plan.chambers
        for i in chambers.indices {
            chambers[i].vertexIDs = chambers[i].vertexIDs.map { p.newToOld[$0] }
            chambers[i].lambdaStd = regionMaterial.lambdaStd
            chambers[i].lambdaStdExplicit = true
            chambers[i].thicknessScale = regionMaterial.thicknessScale
            chambers[i].maxLambdaFraction = regionMaterial.maxLambdaFraction
        }
        var throats = p.plan.throats.filter { !$0.isNozzle }, sideIDs: [String: [[Int]]] = [:]
        for i in throats.indices {
            sideIDs[throats[i].name] = throats[i].sideRanges.map { $0.map { p.newToOld[$0] } }
            throats[i].vertexIDs = throats[i].vertexIDs.map { p.newToOld[$0] }
            throats[i].sideRanges = []
            throats[i].lambdaStd = regionMaterial.lambdaStd
            throats[i].thicknessScale = regionMaterial.thicknessScale
        }
        guard let nozzle = p.plan.throats.first(where: \.isNozzle), nozzle.neighbors.count == 1 else { throw CustomShapeStandardMeshBuilder.PreparationError.invalidRegions }
        let specification = CustomShapeStandardMeshBuilder.RegionSpecification(chambers: chambers, nonNozzleThroats: throats,
                                                                              nozzleNeighbor: nozzle.neighbors[0], nonNozzleSideVertexIDs: sideIDs)
        // Success requires the production directed region ledger, all real chord checks,
        // constrained interior triangulation and frozen identity validation.
        let mesh = try CustomShapeStandardMeshBuilder.prepare(boundary: boundary, regions: specification, material: material,
                                                              triangulation: triangulation, accuracy: accuracy, limits: limits)
        return Prepared(mesh: mesh, partition: p)
    }
}
