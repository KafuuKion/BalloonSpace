import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class LocalFillAssetAdapterTests: XCTestCase {
    private struct Supplement: Decodable {
        let maxNeckDisplacement: [Vector2]?
    }

    func testNotesKernelAssetMapsToLocalFillMaterialOrderAndRejectsMissingSSF() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent("data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets")
        let assetData = try Data(contentsOf: directory.appendingPathComponent("notes.balloonmesh"))
        let asset = try BalloonMeshAsset.load(assetData)
        let supplement = try JSONDecoder().decode(Supplement.self, from: assetData)
        let displacement = try XCTUnwrap(supplement.maxNeckDisplacement)
        let sidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
                                               from: Data(contentsOf: directory.appendingPathComponent("notes.ssf.json")))
        let mesh = try P3LFAssetAdapter.make(asset: asset, sidecar: sidecar, maxNeckDisplacement: displacement)
        XCTAssertEqual(mesh.boundaryCount, 96)
        XCTAssertEqual(mesh.vertexCount, 178)
        XCTAssertEqual(mesh.triangles.count, 258)
        for (index, point) in asset.keyframes.standard.enumerated() {
            XCTAssertEqual(mesh.normal[index], Vec2(x: point.x, y: point.y))
        }
        for (index, row) in asset.interior.meanValueWeights.enumerated() {
            let mapped = zip(row.indices, row.weights).reduce(Vec2.zero) { sum, item in
                sum + mesh.normal[item.0] * item.1
            }
            XCTAssertEqual((mesh.normal[asset.vertexCount + index] - mapped).length, 0, accuracy: 1e-10)
        }
        for (original, converted) in zip(asset.interior.triangles, mesh.triangles) {
            XCTAssertEqual(original.sorted(), converted.sorted())
        }
        XCTAssertThrowsError(try P3LFAssetAdapter.make(asset: asset, sidecar: nil,
                                                        maxNeckDisplacement: displacement))
    }
}
