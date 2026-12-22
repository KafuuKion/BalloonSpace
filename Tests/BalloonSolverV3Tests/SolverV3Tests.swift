import Foundation
import Testing
@testable import BalloonCore
@testable import BalloonSolverV3

@Suite("BalloonSolverV3 Core Physics Tests")
struct SolverV3Tests {

    private func loadAsset(_ name: String) throws -> BalloonMeshAssetV2 {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent("Resources/meshes-v2/\(name).balloonmesh2")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(BalloonMeshAssetV2.self, from: data)
    }

    @Test("All 7 unified v2 assets simulate smoothly under bilateral horizontal squeeze hsqz100")
    func testAllSevenFamiliesHsqz100() throws {
        let names = ["round", "heart", "bunny", "notes", "rabbit-cookie", "donut", "treble"]
        for name in names {
            let asset = try loadAsset(name)
            let b = SolverV3Balloon(asset: asset, initialLinearScale: 4.2)
            let world = SolverV3World(balloons: [b])

            var loX = Double.infinity, hiX = -Double.infinity, loY = Double.infinity
            for p in b.positions { loX = min(loX, p.x); hiX = max(hiX, p.x); loY = min(loY, p.y) }
            let halfW0 = 0.5 * (hiX - loX)
            let midX = 0.5 * (loX + hiX)

            for stepIdx in 0..<45 {
                let f = Double(stepIdx) / 44.0
                let halfCur = halfW0 * (1.02 - 0.44 * f)
                let walls = [
                    WallObstacleV3.floor(y: loY - 0.002),
                    WallObstacleV3.leftWall(x: midX - halfCur),
                    WallObstacleV3.rightWall(x: midX + halfCur),
                ]
                world.step(dt: 1.0 / 60.0, walls: walls)
                for p in b.positions {
                    #expect(!p.x.isNaN && !p.y.isNaN)
                    for w in walls {
                        #expect(w.evaluate(p).distance > -0.0001)
                    }
                }
            }

            if b.loops.count > 1 && !b.restHoleAreas.isEmpty {
                let lp = b.loops[1]
                var a = 0.0
                for k in 0..<lp.count {
                    let p = b.positions[lp.start + k]
                    let q = b.positions[lp.start + (k + 1) % lp.count]
                    a += p.x * q.y - q.x * p.y
                }
                let holeArea = abs(0.5 * a)
                #expect(holeArea > b.restHoleAreas[0] * 0.30, "Hole collapsed on \(name)")
            }
        }
    }

    @Test("Two-balloon coupled IPC produces zero crossing penetration and tight gap")
    func testTwoBalloonTightContact() throws {
        let a1 = try loadAsset("round")
        let a2 = try loadAsset("heart")
        let b1 = SolverV3Balloon(id: 1, asset: a1, initialLinearScale: 4.2)
        let b2 = SolverV3Balloon(id: 2, asset: a2, initialLinearScale: 4.2)

        func boxOf(_ b: SolverV3Balloon) -> (minX: Double, maxX: Double, minY: Double) {
            var lx = Double.infinity, hx = -Double.infinity, ly = Double.infinity
            for p in b.positions { lx = min(lx, p.x); hx = max(hx, p.x); ly = min(ly, p.y) }
            return (lx, hx, ly)
        }
        let bb1 = boxOf(b1), bb2 = boxOf(b2)
        let s1 = bb1.maxX - bb1.minX, s2 = bb2.maxX - bb2.minX
        for i in 0..<b1.vertexCount { b1.positions[i].x -= bb1.maxX + 0.002 }
        for i in 0..<b2.vertexCount { b2.positions[i].x -= bb2.minX - 0.002 }
        let floorY = min(bb1.minY, bb2.minY) - 0.003

        let world = SolverV3World(balloons: [b1, b2])
        for stepIdx in 0..<50 {
            let ramp = min(1.0, Double(stepIdx) / 29.0)
            let halfPlate = (0.52 - 0.11 * ramp) * (s1 + s2)
            let walls = [
                WallObstacleV3.floor(y: floorY),
                WallObstacleV3.leftWall(x: -halfPlate),
                WallObstacleV3.rightWall(x: halfPlate),
            ]
            world.step(dt: 1.0 / 60.0, walls: walls)
        }

        func pointToSegDist(_ p: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
            let ab = b - a
            let denom = ab.x * ab.x + ab.y * ab.y
            let t = denom > 1e-18 ? max(0.0, min(1.0, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / denom)) : 0.0
            let q = a + t * ab
            let d = p - q
            return sqrt(d.x * d.x + d.y * d.y)
        }
        func segsCross(_ p1: SIMD2<Double>, _ p2: SIMD2<Double>, _ q1: SIMD2<Double>, _ q2: SIMD2<Double>) -> Bool {
            func orient(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Double {
                (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            }
            let d1 = orient(p1, p2, q1), d2 = orient(p1, p2, q2)
            let d3 = orient(q1, q2, p1), d4 = orient(q1, q2, p2)
            return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
        }

        var minGap = Double.infinity
        var interCrossings = 0
        let oc1 = b1.loops[0], oc2 = b2.loops[0]
        for i in 0..<oc1.count {
            let p1 = b1.positions[oc1.start + i]
            let p2 = b1.positions[oc1.start + (i + 1) % oc1.count]
            for j in 0..<oc2.count {
                let q1 = b2.positions[oc2.start + j]
                let q2 = b2.positions[oc2.start + (j + 1) % oc2.count]
                minGap = min(minGap, pointToSegDist(p1, q1, q2))
                minGap = min(minGap, pointToSegDist(q1, p1, p2))
                if segsCross(p1, p2, q1, q2) { interCrossings += 1 }
            }
        }
        #expect(interCrossings == 0)
        #expect(minGap < 0.0010)
    }

    @Test("Notes balloon supports 1D directional fill forward and reverse")
    func testNotesDirectionalFill() throws {
        let asset = try loadAsset("notes")
        let bFwd = SolverV3Balloon(id: 1, asset: asset, material: .r23Bathtub, initialLinearScale: 1.5)
        let bRev = SolverV3Balloon(id: 2, asset: asset, material: .r23Bathtub, initialLinearScale: 1.5)
        let wFwd = SolverV3World(balloons: [bFwd])
        let wRev = SolverV3World(balloons: [bRev])
        let lastNode = max(0, bRev.gas.centerline.count - 1)

        var sawFwdGradient = false, sawRevGradient = false
        for f in 0..<40 {
            let sc = 1.5 + Double(f) * 0.05
            bFwd.setInflationScale(sc, aroundNode: 0)
            bRev.setInflationScale(sc, aroundNode: lastNode)
            wFwd.step(dt: 1.0 / 60.0, walls: [])
            wRev.step(dt: 1.0 / 60.0, walls: [])
            if let first = bFwd.gas.nodePressures.first, let last = bFwd.gas.nodePressures.last, first > last + 150.0 {
                sawFwdGradient = true
            }
            if let first = bRev.gas.nodePressures.first, let last = bRev.gas.nodePressures.last, last > first + 150.0 {
                sawRevGradient = true
            }
        }
        #expect(sawFwdGradient)
        #expect(sawRevGradient)
    }

    @Test("Softness 0 freezes shape and Softness 100 stays bounded without NaN")
    func testSoftnessExtremes() throws {
        let asset = try loadAsset("bunny")
        let frozen = SolverV3Balloon(asset: asset, initialLinearScale: 4.2)
        frozen.softness = 0.0
        let pos0 = frozen.positions
        let wF = SolverV3World(balloons: [frozen])
        wF.step(dt: 1.0 / 60.0, walls: [])
        #expect(frozen.positions == pos0)

        let ultraSoft = SolverV3Balloon(asset: asset, initialLinearScale: 4.2)
        ultraSoft.softness = 100.0
        let minYSoft = ultraSoft.positions.map(\.y).min() ?? -0.5
        let wS = SolverV3World(balloons: [ultraSoft])
        for _ in 0..<30 {
            wS.step(dt: 1.0 / 60.0, walls: [WallObstacleV3.floor(y: minYSoft - 0.005)])
        }
        for p in ultraSoft.positions {
            #expect(!p.x.isNaN && !p.y.isNaN)
        }
        #expect(ultraSoft.lastArea <= ultraSoft.restNetArea * asset.lambdaMax * asset.lambdaMax * 1.15)
    }

    @Test("R23 custom curve tail stays strictly smooth above lambdaTail")
    func testR23TailContinuity() {
        let mat = LatexMaterialV3.r23Bathtub
        let lt = mat.lambdaTail
        let (t0, dt0) = mat.tensionAndSlope(lambda: lt - 1e-5)
        let (t1, dt1) = mat.tensionAndSlope(lambda: lt + 1e-5)
        #expect(abs(t1 - t0) < 5.0)
        #expect(dt0 > 0 && dt1 > 0)
        let (tFar, dtFar) = mat.tensionAndSlope(lambda: lt + 1.5)
        #expect(tFar > t1 && dtFar > dt1)
        #expect(!tFar.isNaN)
    }
}
