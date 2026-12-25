import Foundation
import Testing
@testable import BalloonCore
@testable import BalloonMeshKit

@Suite("Unified Asset v2 (7 Families)")
struct UnifiedAssetV2Tests {
    private let families: [(name: String, expectHoles: Int, expectCenterline: Bool)] = [
        ("round", 0, false),
        ("heart", 0, false),
        ("bunny", 0, false),
        ("notes", 0, true),
        ("rabbit-cookie", 0, false),
        ("donut", 1, false),
        ("treble", 1, false),
    ]

    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test("All 7 committed v2 assets satisfy Schema v2 invariants, positive harmonic interior, and monotonic legacy bridge")
    func testAllSevenFamiliesInvariantsAndResample() throws {
        let root = repoRoot()
        for fam in families {
            let url = root.appendingPathComponent("Resources/meshes-v2/\(fam.name).balloonmesh2")
            let v2 = try BalloonMeshAssetV2.load(try Data(contentsOf: url))

            #expect(v2.schema == BalloonMeshAssetV2.schemaVersion)
            #expect(v2.shape == fam.name)
            #expect(v2.loops.count == 1 + fam.expectHoles)

            let oc = v2.loops[0].count
            // 1. Edge length floor >= 0.40 mm across outer non-knot and hole loops
            let outerMinMM = (v2.restEdgeLengths[3..<(oc - 3)].min() ?? 0.0) * 1000.0
            #expect(outerMinMM >= 0.40, "\(fam.name) outerMinMM=\(outerMinMM)")
            if fam.expectHoles > 0 {
                let hs = v2.loops[1].start, hc = v2.loops[1].count
                let holeMinMM = (v2.restEdgeLengths[hs..<(hs + hc)].min() ?? 0.0) * 1000.0
                #expect(holeMinMM >= 0.40, "\(fam.name) holeMinMM=\(holeMinMM)")
            }

            // 2. Body-only moldWeight: strictly 0 on nozzle + neck
            for i in 0...10 {
                #expect(v2.moldWeight[i] == 0.0)
                #expect(v2.moldWeight[oc - 1 - i] == 0.0)
            }

            // 3. Positive hole-aware harmonic weights & exact linear reproduction
            let std = v2.referenceOutlines.standard
            for (ii, w) in v2.interior.meanValueWeights.enumerated() {
                var sum = 0.0
                var recon = Vector2.zero
                for (idx, wt) in zip(w.indices, w.weights) {
                    #expect(wt >= 0.0, "\(fam.name) negative weight \(wt)")
                    sum += wt
                    recon += std[idx] * wt
                }
                #expect(abs(sum - 1.0) < 1e-6)
                #expect(recon.distance(to: v2.interior.interiorPoints[ii]) < 1e-4)
            }

            // 4. All interior triangles strictly CCW
            let allStd = std + v2.interior.interiorPoints
            for t in v2.interior.triangles {
                #expect((allStd[t[1]] - allStd[t[0]]).cross(allStd[t[2]] - allStd[t[0]]) > 0)
            }

            // 5. Pinned area-weighted uvCentroid & JSON round-trip
            let encoded = try v2.jsonData()
            let decoded = try BalloonMeshAssetV2.load(encoded)
            #expect(decoded == v2)
            let legacy = v2.toLegacyAsset()
            #expect(legacy.uvCentroid.distance(to: v2.uvCentroid) < 1e-12)
            for tbl in legacy.areaTables {
                for k in 1..<tbl.values.count {
                    #expect(tbl.values[k] > tbl.values[k - 1])
                }
            }

            // 6. Centerline metadata on elongated `notes`
            if fam.expectCenterline {
                #expect(v2.centerlineNodes.count >= 8 && v2.centerlineNodes.count <= 16)
            }

            // 7. SmoothAssetResampler round-trips cleanly from legacy projection
            let resampled = try SmoothAssetResampler.resample(rawAsset: legacy, shapeOverride: fam.name)
            #expect(resampled.loops.count == v2.loops.count)
            #expect(resampled.interior.triangles.count > 0)
        }
    }
}
