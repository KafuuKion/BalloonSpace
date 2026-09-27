import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class LocalFillAssetAdapterTests: XCTestCase {
    private struct Supplement: Decodable {
        let maxNeckDisplacement: [Vector2]?
    }

    private let shapes = ["round", "heart", "bunny", "rabbit-cookie", "donut", "notes", "treble"]

    private var assetDirectory: URL {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return root.appendingPathComponent("data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets")
    }

    private func assertPoint(_ actual: Vec2, _ expected: Vec2, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual((actual - expected).length, 1e-10, file: file, line: line)
    }

    func testSevenQ67AssetsPreserveMaterialOrderTopologyAndMaxStretch() throws {
        for shape in shapes {
            let assetData = try Data(contentsOf: assetDirectory.appendingPathComponent("\(shape).balloonmesh"))
            let asset = try BalloonMeshAsset.load(assetData)
            let supplement = try JSONDecoder().decode(Supplement.self, from: assetData)
            let displacement = try XCTUnwrap(supplement.maxNeckDisplacement, "\(shape) maxNeckDisplacement")
            let sidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
                from: Data(contentsOf: assetDirectory.appendingPathComponent("\(shape).ssf.json")))
            let mesh = try P3LFAssetAdapter.make(asset: asset, sidecar: sidecar, maxNeckDisplacement: displacement)
            let boundaryCount = asset.vertexCount
            let interiorCount = asset.interior.interiorPoints.count

            XCTAssertEqual(mesh.shape, shape)
            XCTAssertEqual(mesh.boundaryCount, boundaryCount)
            XCTAssertEqual(mesh.vertexCount, boundaryCount + interiorCount)
            XCTAssertEqual(mesh.deflated.count, mesh.vertexCount)
            XCTAssertEqual(mesh.normal.count, mesh.vertexCount)
            XCTAssertEqual(mesh.max.count, mesh.vertexCount)
            XCTAssertEqual(mesh.maxStretch.count, mesh.vertexCount)

            for i in 0..<boundaryCount {
                XCTAssertEqual(mesh.deflated[i], Vec2(x: asset.keyframes.deflated[i].x, y: asset.keyframes.deflated[i].y), "\(shape) deflated boundary \(i)")
                XCTAssertEqual(mesh.normal[i], Vec2(x: asset.keyframes.standard[i].x, y: asset.keyframes.standard[i].y), "\(shape) normal boundary \(i)")
                XCTAssertEqual(mesh.max[i], Vec2(x: asset.keyframes.max[i].x, y: asset.keyframes.max[i].y), "\(shape) max boundary \(i)")
            }
            for i in 0..<interiorCount {
                let row = asset.interior.meanValueWeights[i]
                func mapped(_ points: [Vec2]) -> Vec2 {
                    zip(row.indices, row.weights).reduce(.zero) { $0 + points[$1.0] * $1.1 }
                }
                let vertex = boundaryCount + i
                assertPoint(mesh.normal[vertex], Vec2(x: asset.interior.interiorPoints[i].x, y: asset.interior.interiorPoints[i].y))
                assertPoint(mesh.deflated[vertex], mapped(mesh.deflated))
                assertPoint(mesh.max[vertex], mapped(mesh.max))
            }

            let fullDisplacement = displacement.map { Vec2(x: $0.x, y: $0.y) } + asset.interior.meanValueWeights.map { row in
                zip(row.indices, row.weights).reduce(Vec2.zero) { $0 + Vec2(x: displacement[$1.0].x, y: displacement[$1.0].y) * $1.1 }
            }
            for i in mesh.maxStretch.indices {
                assertPoint(mesh.maxStretch[i], mesh.max[i] - fullDisplacement[i])
            }

            XCTAssertEqual(mesh.triangles.count, asset.interior.triangles.count, "\(shape) triangle count")
            for (index, source) in asset.interior.triangles.enumerated() {
                let a = mesh.normal[source[0]], b = mesh.normal[source[1]], c = mesh.normal[source[2]]
                let expected = Vec2.cross(b - a, c - a) >= 0 ? source : [source[0], source[2], source[1]]
                XCTAssertEqual(mesh.triangles[index], expected, "\(shape) triangle \(index), oriented source topology")
            }
            XCTAssertEqual(mesh.loops, try asset.loops.map { Array($0.start..<($0.start + $0.count)) }, "\(shape) boundary loop order")
        }
    }

    func testMissingOrInvalidSSFAndMaxNeckDisplacementAreRejected() throws {
        let data = try Data(contentsOf: assetDirectory.appendingPathComponent("notes.balloonmesh"))
        let asset = try BalloonMeshAsset.load(data)
        let displacement = try XCTUnwrap(try JSONDecoder().decode(Supplement.self, from: data).maxNeckDisplacement)
        let validSidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
            from: Data(contentsOf: assetDirectory.appendingPathComponent("notes.ssf.json")))

        XCTAssertThrowsError(try P3LFAssetAdapter.make(asset: asset, sidecar: nil, maxNeckDisplacement: displacement))
        let neckless = P3LFAssetAdapter.Sidecar(lambdaRef: validSidecar.lambdaRef, neck: nil)
        XCTAssertThrowsError(try P3LFAssetAdapter.make(asset: asset, sidecar: neckless, maxNeckDisplacement: displacement))
        let illegalReference = P3LFAssetAdapter.Sidecar(lambdaRef: 0, neck: validSidecar.neck)
        XCTAssertThrowsError(try P3LFAssetAdapter.make(asset: asset, sidecar: illegalReference, maxNeckDisplacement: displacement))
        XCTAssertThrowsError(try P3LFAssetAdapter.make(asset: asset, sidecar: validSidecar, maxNeckDisplacement: nil))
        XCTAssertThrowsError(try P3LFAssetAdapter.make(asset: asset, sidecar: validSidecar, maxNeckDisplacement: Array(displacement.dropLast())))
    }

    func testNotesGasAndLocalAreaTargetsMatchAtThreeKeyframes() throws {
        let data = try Data(contentsOf: assetDirectory.appendingPathComponent("notes.balloonmesh"))
        let asset = try BalloonMeshAsset.load(data)
        let displacement = try XCTUnwrap(try JSONDecoder().decode(Supplement.self, from: data).maxNeckDisplacement)
        let sidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
            from: Data(contentsOf: assetDirectory.appendingPathComponent("notes.ssf.json")))
        let mesh = try P3LFAssetAdapter.make(asset: asset, sidecar: sidecar, maxNeckDisplacement: displacement)
        let map = try P3LocalFillMap(partition: P3LFPartition.make(mesh: mesh), setting: P3LFSetting(.kappa))
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let gasTarget = try WorldGasRegistration.make(file: file).response.targetArea
        for fill in [0.0, 0.5, 1.0] {
            let gasArea = gasTarget.area(at: fill)
            XCTAssertEqual(map.totalArea.area(at: fill), gasArea, accuracy: gasArea * 1e-6)
        }
    }
}
