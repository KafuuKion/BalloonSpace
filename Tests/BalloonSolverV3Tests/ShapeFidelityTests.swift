import Testing
import Foundation
import simd
import BalloonCore
import BalloonSolverV3

@Suite("Shape Fidelity Regression Tests (All 7 Approved Families)")
struct ShapeFidelityTests {
    private static let allFamilies = ["round", "heart", "bunny", "notes", "rabbit-cookie", "donut", "treble"]

    private static var assetsV2Dir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes-v2", isDirectory: true)
    }

    private func loadAsset(_ name: String) throws -> BalloonMeshAssetV2 {
        let data = try Data(contentsOf: Self.assetsV2Dir.appendingPathComponent("\(name).balloonmesh2"))
        return try BalloonMeshAssetV2.load(data)
    }

    private func procrustesErrors(reference: [SIMD2<Double>], actual: [SIMD2<Double>]) -> (maxMM: Double, meanMM: Double) {
        let n = min(reference.count, actual.count)
        guard n >= 3 else { return (0, 0) }
        var c0 = SIMD2<Double>.zero
        var c1 = SIMD2<Double>.zero
        for i in 0..<n { c0 += reference[i]; c1 += actual[i] }
        c0 /= Double(n); c1 /= Double(n)
        var cross = 0.0, dot = 0.0
        for i in 0..<n {
            let p0 = reference[i] - c0
            let p1 = actual[i] - c1
            cross += p0.x * p1.y - p0.y * p1.x
            dot += p0.x * p1.x + p0.y * p1.y
        }
        let theta = atan2(cross, dot)
        let cs = cos(theta), sn = sin(theta)
        var maxD = 0.0
        var sumD = 0.0
        for i in 0..<n {
            let p0 = reference[i] - c0
            let target = SIMD2<Double>(cs * p0.x - sn * p0.y + c1.x, sn * p0.x + cs * p0.y + c1.y)
            let d = simd_length(actual[i] - target)
            if d > maxD { maxD = d }
            sumD += d
        }
        return (maxD * 1000.0, (sumD / Double(n)) * 1000.0)
    }

    private func countSelfCrossings(_ pts: [SIMD2<Double>], loops: [LoopInfo]) -> Int {
        var total = 0
        for lp in loops where lp.count >= 4 {
            let s = lp.start, c = lp.count
            for i in 0..<(c - 2) {
                let a0 = pts[s + i], a1 = pts[s + (i + 1) % c]
                for j in (i + 2)..<c {
                    if i == 0 && j == c - 1 { continue }
                    let b0 = pts[s + j], b1 = pts[s + (j + 1) % c]
                    if ContactIPCMath.segmentsCross(a0, a1, b0, b1) { total += 1 }
                }
            }
        }
        return total
    }

    private func loopArea(_ pts: [SIMD2<Double>], loop: LoopInfo) -> Double {
        var a2 = 0.0
        for k in 0..<loop.count {
            let p = pts[loop.start + k]
            let q = pts[loop.start + (k + 1) % loop.count]
            a2 += p.x * q.y - q.x * p.y
        }
        return 0.5 * a2
    }

    @Test("All 7 families preserve approved NC7/R141 standard silhouettes, holes, and knots free & on floor")
    func testAllSevenApprovedSilhouettes() throws {
        for fam in Self.allFamilies {
            let asset = try loadAsset(fam)

            // 1. Free (zero-g) equilibrium for 120 frames at 60 Hz
            let bFree = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            bFree.gravityAccel = 0.0
            let wFree = SolverV3World(balloons: [bFree])
            for _ in 0..<120 { wFree.step(dt: 1.0 / 60.0, walls: []) }

            let freeErr = procrustesErrors(reference: bFree.refStandard, actual: bFree.positions)
            let freeCross = countSelfCrossings(bFree.positions, loops: bFree.loops)
            let freeAreaRatio = bFree.lastArea / max(bFree.refStandardArea, 1e-8)
            let oc = bFree.loops[0].count
            let refKnotW = simd_length(bFree.refStandard[1] - bFree.refStandard[oc - 2])
            let curKnotW = simd_length(bFree.positions[1] - bFree.positions[oc - 2])

            #expect(freeCross == 0, "\(fam) free self-crossings=\(freeCross)")
            #expect(freeErr.maxMM < 6.0, "\(fam) free max Procrustes dev=\(freeErr.maxMM)mm >= 6mm")
            #expect(freeErr.meanMM < 2.5, "\(fam) free mean Procrustes dev=\(freeErr.meanMM)mm >= 2.5mm")
            #expect(freeAreaRatio > 0.95 && freeAreaRatio < 1.05, "\(fam) free area ratio=\(freeAreaRatio)")
            #expect(curKnotW >= refKnotW * 0.70 && curKnotW <= refKnotW * 1.30,
                    "\(fam) free knot width=\(curKnotW) vs ref=\(refKnotW)")

            for lIdx in 1..<bFree.loops.count {
                let hCur = -loopArea(bFree.positions, loop: bFree.loops[lIdx])
                let hRef = bFree.refStandardHoleAreas[lIdx - 1]
                #expect(hCur >= 0.85 * hRef, "\(fam) free hole[\(lIdx)] ratio=\(hCur / hRef)")
            }

            // 2. Floor-resting equilibrium for 120 frames at 60 Hz under gravity
            let bFloor = SolverV3Balloon(id: 2, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            let minY = bFloor.positions.map(\.y).min() ?? -0.5
            let floorWall = WallObstacleV3.floor(y: minY - 0.002)
            let wFloor = SolverV3World(balloons: [bFloor])
            var maxWallPenMM = 0.0
            for _ in 0..<120 {
                wFloor.step(dt: 1.0 / 60.0, walls: [floorWall])
                for p in bFloor.positions {
                    let pen = -floorWall.evaluate(p).distance * 1000.0
                    if pen > maxWallPenMM { maxWallPenMM = pen }
                }
            }
            let floorErr = procrustesErrors(reference: bFloor.refStandard, actual: bFloor.positions)
            let floorCross = countSelfCrossings(bFloor.positions, loops: bFloor.loops)

            #expect(floorCross == 0, "\(fam) floor self-crossings=\(floorCross)")
            #expect(maxWallPenMM < 0.05, "\(fam) floor maxWallPen=\(maxWallPenMM)mm")
            #expect(floorErr.meanMM < 8.0, "\(fam) floor mean Procrustes dev=\(floorErr.meanMM)mm >= 8mm")
            for lIdx in 1..<bFloor.loops.count {
                let hCur = -loopArea(bFloor.positions, loop: bFloor.loops[lIdx])
                let hRef = bFloor.refStandardHoleAreas[lIdx - 1]
                #expect(hCur >= 0.85 * hRef, "\(fam) floor hole[\(lIdx)] ratio=\(hCur / hRef)")
            }
        }
    }
}
