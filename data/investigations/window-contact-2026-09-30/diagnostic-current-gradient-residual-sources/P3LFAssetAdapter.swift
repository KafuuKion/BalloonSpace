import Foundation
import BalloonCore

/// The only bridge from a decoded Kernel asset and its SSF metadata into the local-fill prototype.
enum P3LFAssetAdapter {
    struct Sidecar: Decodable {
        struct Neck: Decodable {
            struct BandSide: Decodable { let vertices: [Int] }
            let O: [Double]
            let uJ: Double
            let u_r: Double
            let neckVertices: [Int]
            let u_B: Double?
            let bandSides: [BandSide]?
        }
        let lambdaRef: Double
        let neck: Neck?
    }

    enum AdapterError: Error, CustomStringConvertible {
        case invalid(String)
        var description: String {
            switch self { case .invalid(let message): return message }
        }
    }

    static func make(asset: BalloonMeshAsset, sidecar: Sidecar?, maxNeckDisplacement: [Vector2]?, mirror: Bool = false) throws -> P3LFMesh {
        guard !asset.shape.isEmpty else { throw AdapterError.invalid("Kernel asset shape is empty") }
        guard let sidecar else { throw AdapterError.invalid("\(asset.shape): required SSF sidecar is missing (lambdaRef and neck frame are unavailable)") }
        guard let neck = sidecar.neck else { throw AdapterError.invalid("\(asset.shape): required SSF neck frame is missing") }
        guard sidecar.lambdaRef.isFinite, sidecar.lambdaRef > 0 else {
            throw AdapterError.invalid("\(asset.shape): SSF lambdaRef must be finite and positive")
        }
        guard neck.O.count == 2, neck.O.allSatisfy(\.isFinite), neck.uJ.isFinite, neck.u_r.isFinite else {
            throw AdapterError.invalid("\(asset.shape): SSF neck frame has invalid origin or axial coordinates")
        }
        guard !neck.neckVertices.isEmpty, neck.neckVertices.allSatisfy({ $0 >= 0 && $0 < asset.vertexCount }),
              neck.bandSides?.flatMap(\.vertices).allSatisfy({ $0 >= 0 && $0 < asset.vertexCount }) ?? true else {
            throw AdapterError.invalid("\(asset.shape): SSF neck/waist indices do not match Kernel boundary order")
        }
        guard let lambdaStd = asset.chambers.first?.lambdaStd, lambdaStd.isFinite, lambdaStd > 0 else {
            throw AdapterError.invalid("\(asset.shape): Kernel asset has no valid chamber lambdaStd")
        }

        let boundaryCount = asset.vertexCount
        guard asset.keyframes.deflated.count == boundaryCount,
              asset.keyframes.standard.count == boundaryCount,
              asset.keyframes.max.count == boundaryCount else {
            throw AdapterError.invalid("\(asset.shape): keyframe boundary count does not match Kernel vertexCount")
        }
        let weights = asset.interior.meanValueWeights
        let interiorCount = asset.interior.interiorPoints.count
        guard boundaryCount > 0, weights.count == interiorCount else {
            throw AdapterError.invalid("\(asset.shape): boundary/interior order cannot be mapped: \(boundaryCount) boundary vertices, \(weights.count) weight rows, \(interiorCount) authored interior points")
        }
        let totalCount = boundaryCount + interiorCount
        for (i, row) in weights.enumerated() {
            guard !row.indices.isEmpty, row.indices.count == row.weights.count,
                  row.indices.allSatisfy({ $0 >= 0 && $0 < boundaryCount }),
                  row.weights.allSatisfy(\.isFinite), abs(row.weights.reduce(0, +) - 1) <= 1e-8 else {
                throw AdapterError.invalid("\(asset.shape): interior vertex \(boundaryCount + i) has invalid boundary weight mapping")
            }
        }

        func converted(_ point: Vector2) -> Vec2 {
            Vec2(x: mirror ? -point.x : point.x, y: point.y)
        }
        func fullFrame(_ boundary: [Vector2]) -> [Vec2] {
            let convertedBoundary = boundary.map(converted)
            return convertedBoundary + weights.map { row in
                zip(row.indices, row.weights).reduce(Vec2.zero) { $0 + convertedBoundary[$1.0] * $1.1 }
            }
        }
        let deflated = fullFrame(asset.keyframes.deflated)
        let normal = fullFrame(asset.keyframes.standard)
        let maxFrame = fullFrame(asset.keyframes.max)
        guard deflated.count == totalCount, normal.count == totalCount, maxFrame.count == totalCount else {
            throw AdapterError.invalid("\(asset.shape): generated material vertex order is incomplete")
        }
        for i in 0..<interiorCount {
            let authored = converted(asset.interior.interiorPoints[i])
            let mapped = normal[boundaryCount + i]
            guard (authored - mapped).length <= 1e-8 else {
                throw AdapterError.invalid("\(asset.shape): interior vertex \(boundaryCount + i) disagrees with its Kernel mean-value row (order/topology mismatch)")
            }
        }

        let triangles = asset.interior.triangles
        guard !triangles.isEmpty, triangles.allSatisfy({ $0.count == 3 && $0.allSatisfy { $0 >= 0 && $0 < totalCount } }) else {
            throw AdapterError.invalid("\(asset.shape): Kernel triangle indices are outside boundary-then-interior vertex order")
        }
        guard let maxNeckDisplacement, maxNeckDisplacement.count == boundaryCount else {
            throw AdapterError.invalid("\(asset.shape): required SSF maxNeckDisplacement is missing or does not match Kernel boundary order")
        }
        let maxStretch = zip(maxFrame, fullFrame(maxNeckDisplacement)).map(-)

        let loops = try asset.loops.map { loop -> [Int] in
            guard loop.start >= 0, loop.count >= 3, loop.start + loop.count <= boundaryCount else {
                throw AdapterError.invalid("\(asset.shape): Kernel boundary loop exceeds boundary vertex order")
            }
            var ids = Array(loop.start..<(loop.start + loop.count))
            if mirror { ids.reverse() }
            return ids
        }
        let originalTopology = triangles.map { $0.sorted() }
        let nozzle = asset.nozzle
        guard nozzle.lips.count == 2, nozzle.knot.count == 2,
              nozzle.vertices.allSatisfy({ $0 >= 0 && $0 < boundaryCount }),
              (nozzle.lips + nozzle.knot).allSatisfy({ $0 >= 0 && $0 < boundaryCount }) else {
            throw AdapterError.invalid("\(asset.shape): Kernel nozzle indices do not match boundary vertex order")
        }
        let axis = converted(nozzle.axis)
        let frame = P3LFNeckFrame(origin: Vec2(x: mirror ? -neck.O[0] : neck.O[0], y: neck.O[1]), axis: axis,
                                  junction: neck.uJ, knotRamp: neck.u_r, neckVertices: neck.neckVertices,
                                  waistEnd: neck.u_B,
                                  waistPolygon: neck.bandSides?.count == 2
                                    ? neck.bandSides![0].vertices + neck.bandSides![1].vertices.reversed()
                                    : [])
        let mesh = P3LFMesh(shape: asset.shape + (mirror ? "-mirror" : ""), boundaryCount: boundaryCount,
                            deflated: deflated, normal: normal, max: maxFrame, maxStretch: maxStretch,
                            triangles: triangles, loops: loops, lips: (nozzle.lips[0], nozzle.lips[1]),
                            knot: (nozzle.knot[0], nozzle.knot[1]), nozzleVertices: nozzle.vertices,
                            neckFrame: frame, lambdaStd: lambdaStd,
                            lambdaRef: sidecar.lambdaRef)
        guard mesh.triangles.count == originalTopology.count,
              zip(mesh.triangles, originalTopology).allSatisfy({ pair in pair.0.sorted() == pair.1 }) else {
            throw AdapterError.invalid("\(asset.shape): P3LFMesh triangle topology differs from Kernel asset after winding normalization")
        }
        return mesh
    }
}
