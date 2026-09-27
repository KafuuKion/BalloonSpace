import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class N4RealRoundStressDiagnosticTests: XCTestCase {
    /// Exact maximum depth of a straight boundary edge inside an axis-aligned rectangle.
    /// Clipping finds the interval inside the rectangle; the minimum of its four affine wall distances is maximal
    /// at an interval endpoint or where two wall distances cross.
    private static func rectangularEdgeInteriorDepth(_ a: Vector2, _ b: Vector2, rect: BoardRect) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        var lower = 0.0, upper = 1.0
        for (start, slope, minimum, maximum) in [(a.x, dx, rect.minX, rect.maxX),
                                                  (a.y, dy, rect.minY, rect.maxY)] {
            if slope == 0 {
                if start < minimum || start > maximum { return 0 }
                continue
            }
            let first = (minimum - start) / slope
            let second = (maximum - start) / slope
            lower = max(lower, min(first, second))
            upper = min(upper, max(first, second))
            if lower > upper { return 0 }
        }
        let walls: [(intercept: Double, slope: Double)] = [
            (a.x - rect.minX, dx), (rect.maxX - a.x, -dx),
            (a.y - rect.minY, dy), (rect.maxY - a.y, -dy)
        ]
        var candidates = [lower, upper]
        for i in walls.indices {
            for j in walls.indices where j > i {
                let denominator = walls[i].slope - walls[j].slope
                if denominator == 0 { continue }
                let crossing = (walls[j].intercept - walls[i].intercept) / denominator
                if lower <= crossing && crossing <= upper { candidates.append(crossing) }
            }
        }
        return max(0, candidates.map { t in
            walls.map { $0.intercept + $0.slope * t }.min() ?? 0
        }.max() ?? 0)
    }

    func testRectangularEdgePenetrationDiagnosticCatchesCrossingWithoutInsideEndpoints() {
        let rect = BoardRect(x: -0.5, y: -0.5, width: 1, height: 1)
        XCTAssertEqual(Self.rectangularEdgeInteriorDepth(Vector2(x: -1, y: 0), Vector2(x: 1, y: 0), rect: rect), 0.5,
                       accuracy: 1e-12)
        XCTAssertEqual(Self.rectangularEdgeInteriorDepth(Vector2(x: -1, y: -1), Vector2(x: 1, y: 1), rect: rect), 0.5,
                       accuracy: 1e-12)
        XCTAssertEqual(Self.rectangularEdgeInteriorDepth(Vector2(x: -1, y: 0), Vector2(x: -0.4, y: 0), rect: rect), 0.1,
                       accuracy: 1e-12)
        XCTAssertEqual(Self.rectangularEdgeInteriorDepth(Vector2(x: -1, y: 0.6), Vector2(x: 1, y: 0.6), rect: rect), 0,
                       accuracy: 1e-12)
    }

    func testMovingWindowsAgainstRealRoundWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3_N4_REAL_ROUND_PROBE"] == "1" else {
            throw XCTSkip("Set P3_N4_REAL_ROUND_PROBE=1 for the real-round failure-chain probe")
        }
        let stepMillimeters = ProcessInfo.processInfo.environment["P3_N4_STEP_MM"].flatMap(Double.init) ?? 6.0
        let frameCount = ProcessInfo.processInfo.environment["P3_N4_FRAMES"].flatMap(Int.init) ?? 16
        let returnFrames = ProcessInfo.processInfo.environment["P3_N4_RETURN_FRAMES"].flatMap(Int.init) ?? 0
        guard stepMillimeters.isFinite, (0.1...20).contains(stepMillimeters), (1...30).contains(frameCount) else {
            return XCTFail("P3_N4_STEP_MM must be 0.1...20 and P3_N4_FRAMES must be 1...30")
        }
        guard (0...frameCount).contains(returnFrames) else {
            return XCTFail("P3_N4_RETURN_FRAMES must be 0...P3_N4_FRAMES")
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.maxSqueezeSlider = 100
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = false
        let outline = asset.keyframes.standard.prefix(asset.vertexCount)
        let left = try XCTUnwrap(outline.map(\.x).min())
        let right = try XCTUnwrap(outline.map(\.x).max())
        let bottom = try XCTUnwrap(outline.map(\.y).min()) - 0.02
        let top = try XCTUnwrap(outline.map(\.y).max()) + 0.02
        let initialLeft = BoardRect(x: left - 0.042, y: bottom, width: 0.04, height: top - bottom)
        let initialRight = BoardRect(x: right + 0.002, y: bottom, width: 0.04, height: top - bottom)
        let scene = try World2FixedScene(bodies: [.init(id: 73, asset: asset)], settings: settings,
                                        obstacles: ObstacleSnapshot(windows: [
                                            WindowObstacle(id: 10, frame: initialLeft),
                                            WindowObstacle(id: 20, frame: initialRight)
                                        ]), automaticSeedDeferralEnabled: true)
        let handle: FileHandle? = {
            guard let path = ProcessInfo.processInfo.environment["P3_N4_PROBE_LOG"],
                  FileManager.default.createFile(atPath: path, contents: Data()) else { return nil }
            return try? FileHandle(forWritingTo: URL(fileURLWithPath: path))
        }()
        defer { try? handle?.close() }
        func record(_ line: String) {
            print(line)
            handle?.write(Data((line + "\n").utf8))
            handle?.synchronizeFile()
        }
        record("N4_REAL_BEGIN stepMM=\(stepMillimeters) frameCount=\(frameCount) returnFrames=\(returnFrames) maxSqueeze=100 retreat=false")
        var previousLeft = initialLeft
        var previousRight = initialRight
        var successCount = 0
        for frameIndex in 1...(frameCount + returnFrames) {
            let inwardIndex = frameIndex <= frameCount ? frameIndex : 2 * frameCount - frameIndex
            let shift = Double(inwardIndex) * stepMillimeters / 1000.0
            let currentLeft = BoardRect(x: initialLeft.minX + shift, y: bottom,
                                        width: initialLeft.width, height: initialLeft.height)
            let currentRight = BoardRect(x: initialRight.minX - shift, y: bottom,
                                         width: initialRight.width, height: initialRight.height)
            let before = scene.snapshot()
            do {
                let frame = try scene.step(realElapsed: 1.0 / 240.0,
                                           obstacles: ObstacleSnapshot(windows: [
                                            WindowObstacle(id: 10, frame: currentLeft, previousFrame: previousLeft),
                                            WindowObstacle(id: 20, frame: currentRight, previousFrame: previousRight)
                                           ]))
                let snapshot = try scene.renderWorldSnapshot()
                XCTAssertEqual(snapshot.tick, frame.tick)
                XCTAssertTrue(snapshot.balloons[0].vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
                let contacts = Set(snapshot.balloons[0].contactNormals.compactMap(\.windowID))
                let boundary = frame.bodies[0].boundaryPositions
                let boundarySamples = boundary.indices.flatMap { index -> [Vector2] in
                    let a = boundary[index]
                    let b = boundary[(index + 1) % boundary.count]
                    return [a, Vector2(x: 0.5 * (a.x + b.x), y: 0.5 * (a.y + b.y))]
                }
                let sampledWindowSDFMillimeters = [(10, currentLeft), (20, currentRight)].map { pair in
                    let sdf = WindowObstacle(id: pair.0, frame: pair.1).sdf
                    let minimum = boundarySamples.map { sdf.evaluate($0).distance }.min() ?? .infinity
                    return "\(pair.0):\(1_000 * minimum)"
                }.joined(separator: ",")
                let edgeInteriorDepthMillimeters = [(10, currentLeft), (20, currentRight)].map { pair in
                    let maximum = boundary.indices.map { index in
                        Self.rectangularEdgeInteriorDepth(boundary[index],
                                                          boundary[(index + 1) % boundary.count], rect: pair.1)
                    }.max() ?? 0
                    return "\(pair.0):\(1_000 * maximum)"
                }.joined(separator: ",")
                record("N4_REAL frame=\(frameIndex) phase=\(frameIndex <= frameCount ? "inward" : "return") result=committed segments=\(frame.committedSegments) splits=\(frame.splitCount) extraF1=\(frame.extraF1Segments) q79Retries=\(frame.seedDeferralRetries) f2FrozenIslands=\(frame.frozenIslandCount) f4Recoveries=\(frame.recoveryCount) windowDeferrals=\(frame.windowAdmittedToDeferredTransitions) bounded=\(frame.boundedCommits.count) contacts=\(contacts.sorted()) sampledWindowSDFmm=[\(sampledWindowSDFMillimeters)] edgeInteriorDepthMM=[\(edgeInteriorDepthMillimeters)] centroid=\(frame.bodies[0].massCentroid)")
                successCount += 1
                previousLeft = currentLeft
                previousRight = currentRight
            } catch {
                XCTAssertEqual(scene.snapshot(), before, "failed real-round frame must remain atomic")
                record("N4_REAL frame=\(frameIndex) phase=\(frameIndex <= frameCount ? "inward" : "return") result=failed error=\(error)")
                break
            }
        }
        record("N4_REAL_END committedFrames=\(successCount) requestedFrames=\(frameCount + returnFrames)")
        XCTAssertEqual(successCount, frameCount + returnFrames,
                       "Every requested real-round frame must commit")
    }
}
