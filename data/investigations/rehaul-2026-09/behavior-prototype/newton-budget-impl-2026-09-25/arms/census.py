#!/usr/bin/env python3
"""newton-budget implementation NB-I1: census arm on a copy of the implemented World.swift (no solver change).

Usage: census.py <dir with World.swift>. Knobs, read once per process from the environment:
- NB_CENSUS=<path>: append one JSON line per committed or failed segment in the schema of the design's census
  (../newton-budget-2026-09-24/arms/nb.py): kind commit|fail, t0, h, depth, reason, per island solve (all of them, the
  ones an island merge replaced included) bodies, outers, stop, q (WorldOuterDiagnostic.correctionRatio), corr
  (maximumCorrection, m), decJ (newtonDecrement, J), scale (accepted step scale), frictionRows, crossRows, frictionFrames;
  on commit the committed groups and the minimum triangle area ratio (signed area over rest area) of every body.
- NB_CAP=<n>: default of WorldConfiguration.outerIterationCap (64); NB_COMMIT_AT_CAP=1: default of commitAtCap (false).
  Runners and gates that set these fields keep theirs. The references of the design are written as
  cap 8 + commitAtCap (the base: budget 8, committed as before) and cap 64 + commitAtCap (ref-b64).
With NB_CENSUS, NB_CAP and NB_COMMIT_AT_CAP unset the arm is the implementation (the census only reads diagnostics).
"""
import sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from common import edit

d = sys.argv[1]
p = f"{d}/World.swift"
helper = r'''

// MARK: newton-budget implementation census arm

enum NBI {
    static let environment = ProcessInfo.processInfo.environment
    static let cap = Int(environment["NB_CAP"] ?? "") ?? 64
    static let commitAtCap = environment["NB_COMMIT_AT_CAP"] == "1"
    nonisolated(unsafe) static var islands: [String] = []
    static let census: FileHandle? = {
        guard let path = environment["NB_CENSUS"] else { return nil }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        let handle = FileHandle(forWritingAtPath: path)
        handle?.seekToEndOfFile()
        return handle
    }()
    static var enabled: Bool { census != nil }
    static func log(_ line: String) { census?.write((line + "\n").data(using: .utf8)!) }
    static func g(_ value: Double) -> String { value.isFinite ? String(format: "%.4g", value) : "null" }
    static func list(_ values: [Double]) -> String { "[" + values.map(g).joined(separator: ",") + "]" }
}
'''
edit(p, [
("cap default", "    var outerIterationCap: Int = 64\n", "    var outerIterationCap: Int = NBI.cap\n"),
("commit default", "    var commitAtCap: Bool = false\n", "    var commitAtCap: Bool = NBI.commitAtCap\n"),
("island line", """        if stopReason == .completed && !configuration.commitAtCap { stopReason = .outerBudgetExhausted }
        return finish(stopReason, outerDiagnostics)
""", """        if stopReason == .completed && !configuration.commitAtCap { stopReason = .outerBudgetExhausted }
        if NBI.enabled {
            let o = outerDiagnostics
            NBI.islands.append("{\\"bodies\\":\\(layout.bodyIndices),\\"outers\\":\\(o.count),\\"stop\\":\\"\\(stopReason.rawValue)\\",\\"q\\":\\(NBI.list(o.map(\\.correctionRatio))),\\"corr\\":\\(NBI.list(o.map(\\.maximumCorrection))),\\"decJ\\":\\(NBI.list(o.map(\\.newtonDecrement))),\\"scale\\":\\(NBI.list(o.map(\\.acceptedStepScale))),\\"frictionRows\\":\\(NBI.list(o.map { Double($0.frictionRows) })),\\"crossRows\\":\\(NBI.list(o.map { Double($0.crossRows) })),\\"frictionFrames\\":\\(friction.count)}")
        }
        return finish(stopReason, outerDiagnostics)
"""),
("segment start", """    mutating func advanceSegment(h: Double, gravity: Vec2, splitDepth: Int) -> SegmentOutcome {
        let cpuStarted = clock()
""", """    mutating func advanceSegment(h: Double, gravity: Vec2, splitDepth: Int) -> SegmentOutcome {
        let cpuStarted = clock()
        NBI.islands = []
"""),
("fail line", """        func failure(_ reason: WorldStopReason, iterate: [[Vec2]], event: WorldSeedConstraint?) -> SegmentOutcome {
""", """        func failure(_ reason: WorldStopReason, iterate: [[Vec2]], event: WorldSeedConstraint?) -> SegmentOutcome {
            if NBI.enabled {
                NBI.log("{\\"kind\\":\\"fail\\",\\"t0\\":\\(time),\\"h\\":\\(h),\\"depth\\":\\(splitDepth),\\"reason\\":\\"\\(reason.rawValue)\\",\\"islands\\":[\\(NBI.islands.joined(separator: ","))]}")
            }
"""),
("commit line", """        return .committed(diagnostic)
""", """        if NBI.enabled {
            let ratios = bodies.indices.map { b -> Double in
                let rest = bodies[b].kernel.reference.restPositions
                return bodies[b].kernel.reference.triangleConstraints.reduce(Double.infinity) { worst, t in
                    let indices = [t.i0, t.i1, t.i2]
                    return min(worst, Geometry.signedArea(positions: x[b], indices: indices) / Geometry.signedArea(positions: rest, indices: indices))
                }
            }
            NBI.log("{\\"kind\\":\\"commit\\",\\"t0\\":\\(time - h),\\"h\\":\\(h),\\"depth\\":\\(splitDepth),\\"reason\\":\\"\\(solution.stopReason.rawValue)\\",\\"groups\\":\\(solution.islands),\\"minTriangleRatio\\":\\(NBI.list(ratios)),\\"islands\\":[\\(NBI.islands.joined(separator: ","))]}")
        }
        return .committed(diagnostic)
"""),
])
open(p, "a").write(helper)
