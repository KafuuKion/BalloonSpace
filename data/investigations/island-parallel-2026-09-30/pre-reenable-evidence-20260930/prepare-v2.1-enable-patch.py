"""Create a review artifact from frozen sources. Never edit production source files."""
from pathlib import Path
import difflib
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[3]
changes = {}

def change(path, replacements):
    before = (root / path).read_text()
    after = before
    for old, new in replacements:
        assert after.count(old) == 1, (path, old, after.count(old))
        after = after.replace(old, new, 1)
    changes[path] = (before, after)

change("Sources/BalloonSpace/World2BackendCandidate.swift", [
    ("    static let defaultIslandParallelism = 1\n", "    static let defaultIslandParallelism = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))\n"),
    ("    private let islandParallelism: Int\n", "    private let islandParallelism: Int\n    /// Configured upper bound, independent of the number of awake islands or occupied worker lanes.\n    var configuredIslandParallelism: Int { islandParallelism }\n"),
])
change("Sources/BalloonSpace/World2ProductSmoke.swift", [
    ("                          placements: [Placement], obstacles: ObstacleSnapshot = .empty) throws -> World2FixedScene {", "                          placements: [Placement], obstacles: ObstacleSnapshot = .empty,\n                          islandParallelism: Int = World2BackendCandidate.defaultIslandParallelism) throws -> World2FixedScene {"),
    ("        return try World2FixedScene(bodies: bodies, settings: settings, obstacles: obstacles, assets: assets)", "        return try World2FixedScene(bodies: bodies, settings: settings, obstacles: obstacles, assets: assets,\n                                    islandParallelism: islandParallelism)"),
])
change("Sources/BalloonSpace/AppDelegate.swift", [
    ("    private var world2BackendCandidate: World2BackendCandidate?\n", "    private var world2BackendCandidate: World2BackendCandidate?\n    /// Cached at startup (before IPC) or released-world reconstruction (under lock). Legacy diagnostics use nil.\n    private var world2ConfiguredIslandParallelism: Int?\n"),
    ("            world2BackendCandidate = nil\n", "            world2BackendCandidate = nil\n            world2ConfiguredIslandParallelism = nil\n"),
    ("        world2FailureReason = world2BackendCandidate?.fallbackReason\n", "        world2ConfiguredIslandParallelism = authorityRequested\n            ? world2BackendCandidate?.configuredIslandParallelism : nil\n        world2FailureReason = world2BackendCandidate?.fallbackReason\n"),
    ("    func world2DiagnosticState() -> (authority: String, isolatedPreview: Bool, failure: String?) {", "    func world2DiagnosticState() -> (authority: String, isolatedPreview: Bool, failure: String?, islandParallelism: Int?) {"),
    ("        let failure = world2FailureReason\n        lock.unlock()", "        let failure = world2FailureReason\n        let islandParallelism = world2ConfiguredIslandParallelism\n        lock.unlock()"),
    ("        return (state, world2IsolatedPreview, failure)", "        return (state, world2IsolatedPreview, failure, islandParallelism)"),
])
path = "Sources/BalloonSpace/IPCCommands.swift"
before = (root / path).read_text()
old = '                    "world2IsolatedPreview": .bool(world2.isolatedPreview),\n'
assert before.count(old) == 2
after = before.replace(old, old + '                    "world2IslandParallelism": world2.islandParallelism.map { IPCValue.number(Double($0)) } ?? .null,\n')
changes[path] = (before, after)
plist_path = "packaging/Info.plist"
plist_before = (root / plist_path).read_text()
assert '\t<key>CFBundleShortVersionString</key>\n\t<string>2.0.0</string>' in plist_before
old_build = '\t<key>CFBundleVersion</key>\n\t<string>1</string>'
previous_build = '\t<key>CFBundleVersion</key>\n\t<string>2</string>'
future_build = '\t<key>CFBundleVersion</key>\n\t<string>3</string>'
assert any(build in plist_before for build in (old_build, previous_build, future_build))
# 2.1 is paused for the real 2.0 interaction repair; re-enable only after the agreed 2.0.0 build3.
plist_before = plist_before.replace(old_build, future_build).replace(previous_build, future_build)
plist_after = plist_before.replace('\t<string>2.0.0</string>', '\t<string>2.1.0</string>')
plist_after = plist_after.replace(future_build, old_build)
changes[plist_path] = (plist_before, plist_after)
test_path = "Tests/BalloonSpaceTests/IslandParallelProductConfigurationTests.swift"
assert not (root / test_path).exists()
changes[test_path] = ("", """import Foundation
import XCTest
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

final class IslandParallelProductConfigurationTests: XCTestCase {
    private let h = 1.0 / 240.0

    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    private func requireDeterministicBackend() throws {
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else {
            throw XCTSkip("set VECLIB_MAXIMUM_THREADS=1 before process startup")
        }
    }

    // Complete public values, with IEEE-754 bits for every Double. Only observation timing may differ.
    private func exact(_ value: Any) -> String {
        if let number = value as? Double { return "d\\(number.bitPattern)" }
        let mirror = Mirror(reflecting: value)
        if mirror.children.isEmpty { return String(reflecting: value) }
        return String(reflecting: type(of: value)) + "[" + mirror.children.compactMap { child in
            if ["stepDuration", "cpuSeconds", "ledgerCPUSeconds"].contains(child.label ?? "") { return nil }
            return (child.label ?? "_") + ":" + exact(child.value)
        }.joined(separator: ",") + "]"
    }

    private func settings() -> PhysicsSettings {
        var result = PhysicsSettings()
        result.gravity = 1
        result.inflatePlacement = .nozzle
        result.deflatePlacement = .nozzleRemove
        result.autoInflatePlacement = .nozzle
        return result
    }

    private var placements: [World2ProductSmoke.Placement] {
        (0..<4).map { .init(id: $0 + 1, shape: .round, offset: Vector2(x: Double($0) * 0.8, y: 0), layer: .normal) }
    }

    func testProductMakeSceneAutomaticDefaultMatchesSerialCompleteRealMeshFrames() throws {
        try requireDeterministicBackend()
        let mesh = try asset()
        let serial = try World2ProductSmoke.makeScene(assets: [mesh], settings: settings(), placements: placements, islandParallelism: 1)
        let automatic = try World2ProductSmoke.makeScene(assets: [mesh], settings: settings(), placements: placements)
        for tick in 0..<24 {
            let reference = try serial.step(realElapsed: h, maxSubsteps: 1)
            let result = try automatic.step(realElapsed: h, maxSubsteps: 1)
            XCTAssertEqual(exact(result), exact(reference), "makeScene frame \\(tick)")
            XCTAssertEqual(result.worldTime, Double(tick + 1) * h, accuracy: 1e-12)
            XCTAssertEqual(result.bodies.count, 4)
            XCTAssertGreaterThan(result.committedSegments, 0)
            XCTAssertGreaterThan(result.islandSolveCount, 0)
            XCTAssertEqual(result.maximumFinalAwakeIslandCount, 4)
            XCTAssertEqual(result.maximumSolvedIslandBodyCount, 1)
            XCTAssertTrue(result.bodies.flatMap(\\.boundaryVelocities).contains { $0.x != 0 || $0.y != 0 })
        }

        // Smoke's existing scene has no connection tuning. Use the actual product Candidate/archive entry point,
        // without adding a test-only tuning API to Smoke or Facade.
        let serialArchive = try WorldPersistence.saved(from: serial)
        let automaticArchive = try WorldPersistence.saved(from: automatic)
        let tuning = World2BackendCandidate.defaultConnectionTuning
        let jointSerial = World2BackendCandidate(assets: [mesh], settings: settings(), connectionTuning: tuning,
                                               initialArchive: serialArchive, islandParallelism: 1)
        let jointAutomatic = World2BackendCandidate(assets: [mesh], settings: settings(), connectionTuning: tuning,
                                                  initialArchive: automaticArchive)
        let links: [WorldCommand] = [.connect(idA: 1, idB: 2), .connect(idA: 2, idB: 3), .connect(idA: 3, idB: 4)]
        let serialRestore = WorldPersistence.restoreCommands(from: serialArchive, available: [.round], colors: [.ice], limit: 4)
        let automaticRestore = WorldPersistence.restoreCommands(from: automaticArchive, available: [.round], colors: [.ice], limit: 4)
        let serialSetup = jointSerial.step(realElapsed: 0, maxSubsteps: 1, commands: serialRestore + links,
                                          obstacles: .empty, discontinuity: false)
        let automaticSetup = jointAutomatic.step(realElapsed: 0, maxSubsteps: 1, commands: automaticRestore + links,
                                                obstacles: .empty, discontinuity: false)
        guard case let .frame(serialReady, serialSnapshot) = serialSetup,
              case let .frame(automaticReady, automaticSnapshot) = automaticSetup else {
            return XCTFail("connected archive setup: serial=\\(jointSerial.fallbackReason ?? "no frame") automatic=\\(jointAutomatic.fallbackReason ?? "no frame")")
        }
        XCTAssertEqual(exact(automaticReady), exact(serialReady))
        XCTAssertEqual(exact(automaticSnapshot), exact(serialSnapshot))
        XCTAssertEqual(automaticSnapshot.connections.count, 3)
        for tick in 0..<12 {
            let left = jointSerial.step(realElapsed: h, maxSubsteps: 1, commands: [], obstacles: .empty, discontinuity: false)
            let right = jointAutomatic.step(realElapsed: h, maxSubsteps: 1, commands: [], obstacles: .empty, discontinuity: false)
            guard case let .frame(reference, referenceSnapshot) = left,
                  case let .frame(result, snapshot) = right else {
                return XCTFail("connected frame \\(tick): serial=\\(jointSerial.fallbackReason ?? "no frame") automatic=\\(jointAutomatic.fallbackReason ?? "no frame")")
            }
            XCTAssertEqual(exact(result), exact(reference), "connected complete frame \\(tick)")
            XCTAssertEqual(exact(snapshot), exact(referenceSnapshot), "connected complete snapshot excluding timing")
            XCTAssertEqual(result.worldTime, Double(tick + 1) * h, accuracy: 1e-12)
            XCTAssertEqual(result.bodies.count, 4)
            XCTAssertGreaterThan(result.committedSegments, 0)
            XCTAssertGreaterThan(result.islandSolveCount, 0)
            XCTAssertEqual(result.maximumFinalAwakeIslandCount, 1)
            XCTAssertEqual(result.maximumSolvedIslandBodyCount, 4)
            XCTAssertEqual(snapshot.connections.count, 3)
        }
    }

    func testCandidateAutomaticArchiveRestorationAndReconstructionMatchSerialCompleteFrames() throws {
        try requireDeterministicBackend()
        let mesh = try asset()
        let initial = try World2ProductSmoke.makeScene(assets: [mesh], settings: settings(), placements: placements, islandParallelism: 1)
        var archive = try WorldPersistence.saved(from: initial)
        // The second cycle models the same Candidate/archive seam used by released reconstruction;
        // App lock, cache and power lifecycle itself still require the packaged smoke test.
        for cycle in 0..<2 {
            let serial = World2BackendCandidate(assets: [mesh], settings: settings(), initialArchive: archive, islandParallelism: 1)
            let automatic = World2BackendCandidate(assets: [mesh], settings: settings(), initialArchive: archive)
            XCTAssertEqual(automatic.configuredIslandParallelism, World2BackendCandidate.defaultIslandParallelism)
            XCTAssertEqual(serial.configuredIslandParallelism, 1)
            let restore = WorldPersistence.restoreCommands(from: archive, available: [.round], colors: [.ice], limit: 4)
            XCTAssertEqual(restore.count, 4)
            for tick in 0..<12 {
                let commands: [WorldCommand] = tick == 0 ? restore : []
                let left = serial.step(realElapsed: h, maxSubsteps: 1, commands: commands, obstacles: .empty, discontinuity: false)
                let right = automatic.step(realElapsed: h, maxSubsteps: 1, commands: commands, obstacles: .empty, discontinuity: false)
                guard case let .frame(reference, referenceSnapshot) = left,
                      case let .frame(result, snapshot) = right else {
                    return XCTFail("restore cycle \\(cycle) frame \\(tick): serial=\\(serial.fallbackReason ?? "no frame") automatic=\\(automatic.fallbackReason ?? "no frame")")
                }
                XCTAssertEqual(exact(result), exact(reference), "restore complete frame")
                XCTAssertEqual(exact(snapshot), exact(referenceSnapshot), "restore complete snapshot excluding timing")
                XCTAssertEqual(result.worldTime, Double(tick + 1) * h, accuracy: 1e-12)
                XCTAssertEqual(result.bodies.count, 4)
                XCTAssertGreaterThan(result.committedSegments, 0)
                XCTAssertGreaterThan(result.islandSolveCount, 0)
                XCTAssertEqual(result.maximumFinalAwakeIslandCount, 4)
                XCTAssertEqual(result.maximumSolvedIslandBodyCount, 1)
            }
            archive = try serial.archive()
            XCTAssertEqual(try automatic.archive().balloons.count, 4)
        }
    }
}
""")
parts = []
for path, (before, after) in changes.items():
    parts.append(f"diff --git a/{path} b/{path}\n")
    if not before:
        parts.append("new file mode 100644\n")
    parts.extend(difflib.unified_diff(before.splitlines(True), after.splitlines(True),
                                    fromfile=f"a/{path}" if before else "/dev/null", tofile=f"b/{path}"))
patch_path = Path(__file__).parent / "v2.1-enable.diff"
patch_path.write_text("".join(parts))
# Check only in a disposable before-image with the agreed build3 plist. The real source tree is untouched.
with tempfile.TemporaryDirectory(prefix="balloon-v21-patch-check-") as temporary:
    virtual_root = Path(temporary)
    for path, (before, _) in changes.items():
        if not before:
            continue
        target = virtual_root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(before)
    check = subprocess.run(["git", "apply", "--check", str(patch_path)], cwd=virtual_root,
                           capture_output=True, text=True)
report = {"preimage": "current 2.0.0 build3 source tree, without applying to the workspace",
          "source_head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(),
          "preimage_sha256": {path: hashlib.sha256(before.encode()).hexdigest() for path, (before, _) in changes.items() if before},
          "applied_to_workspace": False, "exit_code": check.returncode,
          "stdout": check.stdout, "stderr": check.stderr,
          "diff_sha256": hashlib.sha256(patch_path.read_bytes()).hexdigest()}
(Path(__file__).parent / "v2.1-enable-preflight.json").write_text(json.dumps(report, indent=2) + "\n")
assert check.returncode == 0, check.stderr
