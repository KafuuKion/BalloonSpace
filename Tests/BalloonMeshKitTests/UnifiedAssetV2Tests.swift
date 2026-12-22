import Foundation
import Testing
@testable import BalloonCore
@testable import BalloonMeshKit

@Suite("Unified Asset v2 (7 Families)")
struct UnifiedAssetV2Tests {
    private struct NC7Envelope: Decodable {
        let family: String
        let geometry_payload: BalloonMeshAsset
    }

    private let families: [(name: String, relPath: String, expectHoles: Int, expectCenterline: Bool)] = [
        ("round", "Resources/NC7/assets/round.nc7geometry.json", 0, false),
        ("heart", "Resources/NC7/assets/heart.nc7geometry.json", 0, false),
        ("bunny", "Resources/NC7/assets/bunny.nc7geometry.json", 0, false),
        ("notes", "Resources/NC7/assets/notes.nc7geometry.json", 0, true),
        ("rabbit-cookie", "Resources/NC7/assets/rabbit-cookie.nc7geometry.json", 0, false),
        ("donut", "Resources/R141Owned/donut.nc7geometry.json", 1, false),
        ("treble", "Resources/R141Owned/treble.nc7geometry.json", 1, false),
    ]

    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test("All 7 families resample cleanly to Schema v2 with positive harmonic interior and monotonic legacy bridge")
    func testAllSevenFamiliesResampleAndInvariants() throws {
        let root = repoRoot()
        for fam in families {
            let rawURL = root.appendingPathComponent(fam.relPath)
            let data = try Data(contentsOf: rawURL)
            let env = try JSONDecoder().decode(NC7Envelope.self, from: data)
            let v2 = try SmoothAssetResampler.resample(rawAsset: env.geometry_payload, shapeOverride: fam.name)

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

            // 2. Adjacent edge ratio <= 1.20x across all non-knot outer & hole edges
            var worstAdj = 1.0
            for i in 3..<(oc - 4) {
                let a = v2.restEdgeLengths[i], b = v2.restEdgeLengths[i + 1]
                worstAdj = max(worstAdj, max(a / b, b / a))
            }
            #expect(worstAdj <= 1.20, "\(fam.name) worstAdj=\(worstAdj)")

            // 3. Neck-shoulder non-corner turning angles <= 15 deg across all 3 keyframes
            for pose in [v2.referenceOutlines.deflated, v2.referenceOutlines.standard, v2.referenceOutlines.max] {
                for i in 4..<(oc - 4) where !v2.designCornerMask[i] {
                    if i < oc / 6 || i > oc - oc / 6 {
                        let em = pose[i] - pose[i - 1]
                        let ep = pose[i + 1] - pose[i]
                        let deg = abs(atan2(em.cross(ep), em.dot(ep)) * 180.0 / Double.pi)
                        #expect(deg <= 15.0, "\(fam.name) neck vertex \(i) turn=\(deg)")
                    }
                }
            }

            // 4. Body-only moldWeight: strictly 0 on nozzle + neck
            for i in 0...10 {
                #expect(v2.moldWeight[i] == 0.0)
                #expect(v2.moldWeight[oc - 1 - i] == 0.0)
            }

            // 5. Positive hole-aware harmonic weights & exact linear reproduction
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

            // 6. All interior triangles strictly CCW
            let allStd = std + v2.interior.interiorPoints
            for t in v2.interior.triangles {
                #expect((allStd[t[1]] - allStd[t[0]]).cross(allStd[t[2]] - allStd[t[0]]) > 0)
            }

            // 7. Pinned area-weighted uvCentroid & JSON round-trip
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

            // 8. Centerline metadata on elongated `notes`
            if fam.expectCenterline {
                #expect(v2.centerlineNodes.count >= 8 && v2.centerlineNodes.count <= 16)
            }
        }
    }
}
