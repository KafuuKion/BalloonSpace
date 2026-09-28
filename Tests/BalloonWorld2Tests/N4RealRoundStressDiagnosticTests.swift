import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class N4RealRoundStressDiagnosticTests: XCTestCase {
    /// Returns the one-based inward depth for each requested frame, including a deepest-position hold.
    private static func roundSchedule(frameCount: Int, holdFrames: Int, returnFrames: Int) -> [Int] {
        Array(1...frameCount) + Array(repeating: frameCount, count: holdFrames)
            + (0..<returnFrames).map { frameCount - $0 - 1 }
    }

    /// Full-height windows share one vertical span, so a deep inward shift makes their rectangles cross.
    /// Staggered windows split that span and keep a 1mm horizontal seam, so the same shift cannot make them intersect.
    private enum N4WindowLayout: String {
        case aligned
        case staggered
        case lid
    }

    private static func windowFrames(layout: N4WindowLayout, left: Double, right: Double,
                                     bottom: Double, top: Double, shift: Double) -> (left: BoardRect, right: BoardRect) {
        switch layout {
        case .aligned:
            return (BoardRect(x: left - 0.042 + shift, y: bottom, width: 0.04, height: top - bottom),
                    BoardRect(x: right + 0.002 - shift, y: bottom, width: 0.04, height: top - bottom))
        case .staggered:
            let seam = 0.001
            let mid = (bottom + top) / 2
            let upperY = mid + seam / 2
            return (BoardRect(x: left - 0.042 + shift, y: upperY, width: 0.04, height: top - upperY),
                    BoardRect(x: right + 0.002 - shift, y: bottom, width: 0.04,
                              height: mid - seam / 2 - bottom))
        case .lid:
            let seam = 0.001
            let thickness = 0.05
            let mid = (left + right) / 2
            let y = top + 0.002 - shift
            let leftX = left - 0.02
            let rightX = mid + seam / 2
            return (BoardRect(x: leftX, y: y, width: mid - seam / 2 - leftX, height: thickness),
                    BoardRect(x: rightX, y: y, width: right + 0.02 - rightX, height: thickness))
        }
    }

    private static func axisAlignedRectsIntersect(_ a: BoardRect, _ b: BoardRect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }

    func testRoundScheduleIncludesDeepestPositionHold() {
        XCTAssertEqual(Self.roundSchedule(frameCount: 2, holdFrames: 3, returnFrames: 2), [1, 2, 2, 2, 2, 1, 0])
    }

    func testStaggeredWindowsRemainDisjointWhenAlignedWindowsCross() {
        let left = -0.14, right = 0.14, bottom = -0.16, top = 0.16
        let crossing = 0.16
        let aligned = Self.windowFrames(layout: .aligned, left: left, right: right,
                                        bottom: bottom, top: top, shift: crossing)
        let staggered = Self.windowFrames(layout: .staggered, left: left, right: right,
                                          bottom: bottom, top: top, shift: crossing)
        let passed = Self.windowFrames(layout: .staggered, left: left, right: right,
                                       bottom: bottom, top: top, shift: 0.20)
        XCTAssertTrue(Self.axisAlignedRectsIntersect(aligned.left, aligned.right))
        XCTAssertFalse(Self.axisAlignedRectsIntersect(staggered.left, staggered.right))
        XCTAssertFalse(Self.axisAlignedRectsIntersect(passed.left, passed.right))
        XCTAssertEqual(staggered.left.minY - staggered.right.maxY, 0.001, accuracy: 1e-12)
        XCTAssertGreaterThan(staggered.left.height, 0)
        XCTAssertGreaterThan(staggered.right.height, 0)
    }

    func testLidWindowsStayDisjointWhileDescending() {
        let left = -0.14, right = 0.14, bottom = -0.16, top = 0.16
        for shift in [0.0, 0.2, 0.4] {
            let pair = Self.windowFrames(layout: .lid, left: left, right: right,
                                         bottom: bottom, top: top, shift: shift)
            XCTAssertFalse(Self.axisAlignedRectsIntersect(pair.left, pair.right))
            XCTAssertEqual(pair.right.minX - pair.left.maxX, 0.001, accuracy: 1e-12)
            XCTAssertGreaterThan(pair.left.width, 0)
            XCTAssertGreaterThan(pair.right.width, 0)
        }
    }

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

    /// Even-odd containment closes the case where the whole rectangular window lies inside the skin polygon:
    /// every skin edge can then have zero interior depth despite the obvious overlap.
    private static func strictlyInsideSkin(_ point: Vector2, boundary: [Vector2]) -> Bool {
        guard boundary.count >= 3 else { return false }
        var inside = false
        for index in boundary.indices {
            let a = boundary[index], b = boundary[(index + 1) % boundary.count]
            let delta = b - a
            let side = delta.x * (point.y - a.y) - delta.y * (point.x - a.x)
            if abs(side) <= 1e-12 && point.x >= min(a.x, b.x) && point.x <= max(a.x, b.x)
                && point.y >= min(a.y, b.y) && point.y <= max(a.y, b.y) { return false }
            if (a.y > point.y) != (b.y > point.y),
               point.x < a.x + (point.y - a.y) * delta.x / delta.y { inside.toggle() }
        }
        return inside
    }

    private static func containedWindowCorners(_ rect: BoardRect, boundary: [Vector2]) -> Int {
        let corners = [Vector2(x: rect.minX, y: rect.minY), Vector2(x: rect.maxX, y: rect.minY),
                       Vector2(x: rect.maxX, y: rect.maxY), Vector2(x: rect.minX, y: rect.maxY)]
        return corners.filter { strictlyInsideSkin($0, boundary: boundary) }.count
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

    func testRectangularWindowFullyInsideSkinIsDetected() {
        let skin = [Vector2(x: -1, y: -1), Vector2(x: 1, y: -1),
                    Vector2(x: 1, y: 1), Vector2(x: -1, y: 1)]
        let enclosed = BoardRect(x: -0.5, y: -0.5, width: 1, height: 1)
        XCTAssertEqual(skin.indices.map { Self.rectangularEdgeInteriorDepth(skin[$0],
            skin[($0 + 1) % skin.count], rect: enclosed) }.max(), 0)
        XCTAssertEqual(Self.containedWindowCorners(enclosed, boundary: skin), 4)
        XCTAssertEqual(Self.containedWindowCorners(BoardRect(x: 2, y: 2, width: 1, height: 1),
                                                   boundary: skin), 0)
    }

    func testMovingWindowsAgainstRealRoundWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3_N4_REAL_ROUND_PROBE"] == "1" else {
            throw XCTSkip("Set P3_N4_REAL_ROUND_PROBE=1 for the real-round failure-chain probe")
        }
        let stepMillimeters = ProcessInfo.processInfo.environment["P3_N4_STEP_MM"].flatMap(Double.init) ?? 6.0
        let frameCount = ProcessInfo.processInfo.environment["P3_N4_FRAMES"].flatMap(Int.init) ?? 16
        let returnFrames = ProcessInfo.processInfo.environment["P3_N4_RETURN_FRAMES"].flatMap(Int.init) ?? 0
        let settleFrames = ProcessInfo.processInfo.environment["P3_N4_SETTLE_FRAMES"].flatMap(Int.init) ?? 0
        let reapproachFrames = ProcessInfo.processInfo.environment["P3_N4_REAPPROACH_FRAMES"].flatMap(Int.init) ?? 0
        let reapproachMillimeters = ProcessInfo.processInfo.environment["P3_N4_REAPPROACH_MM"].flatMap(Double.init) ?? 0
        let holdFrames = ProcessInfo.processInfo.environment["P3_N4_HOLD_FRAMES"].flatMap(Int.init) ?? 0
        let creepMillimeters = ProcessInfo.processInfo.environment["P3_N4_CREEP_MM"].flatMap(Double.init) ?? 0
        guard stepMillimeters.isFinite, (0.1...160).contains(stepMillimeters), (1...30).contains(frameCount) else {
            return XCTFail("P3_N4_STEP_MM must be 0.1...160 and P3_N4_FRAMES must be 1...30")
        }
        guard (0...frameCount).contains(returnFrames) else {
            return XCTFail("P3_N4_RETURN_FRAMES must be 0...P3_N4_FRAMES")
        }
        guard (0...4).contains(settleFrames) else {
            return XCTFail("P3_N4_SETTLE_FRAMES must be 0...4")
        }
        guard (0...4).contains(reapproachFrames) else {
            return XCTFail("P3_N4_REAPPROACH_FRAMES must be 0...4")
        }
        guard reapproachMillimeters.isFinite, (0...80).contains(reapproachMillimeters),
              reapproachFrames == 0 || reapproachMillimeters > 0 else {
            return XCTFail("P3_N4_REAPPROACH_MM must be 0...80, and positive when reapproach frames are requested")
        }
        guard (0...30).contains(holdFrames) else {
            return XCTFail("P3_N4_HOLD_FRAMES must be 0...30")
        }
        guard creepMillimeters.isFinite, (0...20).contains(creepMillimeters) else {
            return XCTFail("P3_N4_CREEP_MM must be 0...20")
        }
        let layout = N4WindowLayout(rawValue: ProcessInfo.processInfo.environment["P3_N4_LAYOUT"] ?? "aligned")
        guard let layout else { return XCTFail("P3_N4_LAYOUT must be aligned, staggered or lid") }
        var schedule = Self.roundSchedule(frameCount: frameCount, holdFrames: holdFrames, returnFrames: returnFrames)
        if let last = schedule.last, settleFrames > 0 {
            schedule.append(contentsOf: Array(repeating: last, count: settleFrames))
        }
        if let last = schedule.last, reapproachFrames > 0 {
            schedule.append(contentsOf: Array(repeating: last, count: reapproachFrames))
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
        let initial = Self.windowFrames(layout: layout, left: left, right: right,
                                        bottom: bottom, top: top, shift: 0)
        let initialLeft = initial.left
        let initialRight = initial.right
        let groundEnabled = ProcessInfo.processInfo.environment["P3_N4_GROUND"] == "1"
        let outlineMinY = try XCTUnwrap(outline.map(\.y).min())
        let scene = try World2FixedScene(bodies: [.init(id: 73, asset: asset)], settings: settings,
                                        obstacles: ObstacleSnapshot(windows: [
                                            WindowObstacle(id: 10, frame: initialLeft),
                                            WindowObstacle(id: 20, frame: initialRight)
                                        ]), automaticSeedDeferralEnabled: true,
                                        ground: groundEnabled ? Ground(y: outlineMinY - 0.002) : nil)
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
        record("N4_REAL_BEGIN layout=\(layout.rawValue) ground=\(groundEnabled) stepMM=\(stepMillimeters) creepMM=\(creepMillimeters) frameCount=\(frameCount) holdFrames=\(holdFrames) returnFrames=\(returnFrames) settleFrames=\(settleFrames) reapproachFrames=\(reapproachFrames) reapproachMM=\(reapproachMillimeters) requestedFrames=\(schedule.count) maxSqueeze=100 retreat=false")
        var previousLeft = initialLeft
        var previousRight = initialRight
        var successCount = 0
        for (offset, inwardIndex) in schedule.enumerated() {
            let frameIndex = offset + 1
            let motionFrames = frameCount + holdFrames + returnFrames
            let settleEnd = motionFrames + settleFrames
            let phase = frameIndex <= frameCount ? "inward"
                : frameIndex <= frameCount + holdFrames ? "hold"
                : frameIndex <= motionFrames ? "return"
                : frameIndex <= settleEnd ? "settle" : "reapproach"
            let reapproachSteps = phase == "reapproach" ? frameIndex - settleEnd : 0
            let shift = (Double(inwardIndex) * stepMillimeters
                         + (phase == "hold" ? Double(frameIndex - frameCount) * creepMillimeters : 0)
                         + Double(reapproachSteps) * reapproachMillimeters) / 1000.0
            let current = Self.windowFrames(layout: layout, left: left, right: right,
                                            bottom: bottom, top: top, shift: shift)
            let currentLeft = current.left
            let currentRight = current.right
            let windowsIntersect = Self.axisAlignedRectsIntersect(currentLeft, currentRight)
            let xSeparationMM = 1_000 * (currentRight.minX - currentLeft.maxX)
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
                let containedWindowCorners = [(10, currentLeft), (20, currentRight)].map { pair in
                    "\(pair.0):\(Self.containedWindowCorners(pair.1, boundary: boundary))"
                }.joined(separator: ",")
                record("N4_REAL frame=\(frameIndex) phase=\(phase) result=committed windowsIntersect=\(windowsIntersect) xSeparationMM=\(xSeparationMM) segments=\(frame.committedSegments) splits=\(frame.splitCount) extraF1=\(frame.extraF1Segments) q79Retries=\(frame.seedDeferralRetries) f2FrozenIslands=\(frame.frozenIslandCount) consecutiveFreeze=\(frame.finalConsecutiveFreezeCount) admittedWindows=\(frame.admittedWindowCount) windowPairs=[\(frame.windowPairReading)] f4Recoveries=\(frame.recoveryCount) windowDeferrals=\(frame.windowAdmittedToDeferredTransitions) bounded=\(frame.boundedCommits.count) contacts=\(contacts.sorted()) sampledWindowSDFmm=[\(sampledWindowSDFMillimeters)] edgeInteriorDepthMM=[\(edgeInteriorDepthMillimeters)] containedWindowCorners=[\(containedWindowCorners)] centroid=\(frame.bodies[0].massCentroid)")
                successCount += 1
                previousLeft = currentLeft
                previousRight = currentRight
            } catch {
                XCTAssertEqual(scene.snapshot(), before, "failed real-round frame must remain atomic")
                record("N4_REAL frame=\(frameIndex) phase=\(phase) result=failed error=\(error)")
                break
            }
        }
        record("N4_REAL_END committedFrames=\(successCount) requestedFrames=\(schedule.count)")
        XCTAssertEqual(successCount, schedule.count,
                       "Every requested real-round frame must commit")
    }
}
