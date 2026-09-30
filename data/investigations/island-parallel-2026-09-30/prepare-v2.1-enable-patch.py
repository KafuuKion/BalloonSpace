"""Create a review artifact from frozen sources. Never edit production source files."""
from pathlib import Path
import difflib
import hashlib
import json
import subprocess
import tempfile
import plistlib
import re
import sys
import datetime

root = Path(__file__).resolve().parents[3]
output = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).parent / "v2.1-reenable-current-20260930"
if output.exists(): raise SystemExit("output evidence already exists; choose a fresh directory")
output.mkdir(parents=True, exist_ok=False)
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
plist_values = plistlib.loads(plist_before.encode())
assert plist_values["CFBundleShortVersionString"] == "2.0.0", "expected current 2.0 candidate"
# Actual file bytes are the before-image; never rewrite a hypothetical older build into it.
plist_after, version_count = re.subn(r'(<key>CFBundleShortVersionString</key>\s*<string>)2\.0\.0(</string>)', r'\g<1>2.1.0\2', plist_before)
plist_after, build_count = re.subn(r'(<key>CFBundleVersion</key>\s*<string>)[^<]+(</string>)', r'\g<1>1\2', plist_after)
assert version_count == build_count == 1
changes[plist_path] = (plist_before, plist_after)
test_path = "Tests/BalloonSpaceTests/IslandParallelProductConfigurationTests.swift"
assert not (root / test_path).exists()
retired_test_path = "__deprecated/v2.1-pending-2026-09-30/IslandParallelProductConfigurationTests.swift"
retired_test = (root / retired_test_path).read_text()
# Restore the exact public Frame/snapshot comparison fixture; retain all physical assertions.
needle = "    func testProductMakeSceneAutomaticDefaultMatchesSerialCompleteRealMeshFrames() throws {"
assert retired_test.count(needle) == 1
retired_test = retired_test.replace(needle, """    func testProductDefaultCapMatchesAvailableProcessorsAndStaysBounded() {
        let expected = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
        XCTAssertEqual(World2BackendCandidate.defaultIslandParallelism, expected)
        XCTAssertTrue((1...4).contains(World2BackendCandidate.defaultIslandParallelism))
    }

""" + needle)
changes[test_path] = ("", retired_test)
parts = []
for path, (before, after) in changes.items():
    parts.append(f"diff --git a/{path} b/{path}\n")
    if not before:
        parts.append("new file mode 100644\n")
    parts.extend(difflib.unified_diff(before.splitlines(True), after.splitlines(True),
                                    fromfile=f"a/{path}" if before else "/dev/null", tofile=f"b/{path}"))
patch_path = output / "v2.1-enable.diff"
patch_path.write_text("".join(parts))
# Check the exact current bytes in a disposable tree. The real source tree is untouched.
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
report = {"preimage": "actual current files without applying to workspace",
          "before_version": plist_values["CFBundleShortVersionString"], "before_build": plist_values["CFBundleVersion"],
          "after_version": "2.1.0", "after_build": "1",
          "generated_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
          "restored_test_source": retired_test_path,
          "restored_test_source_sha256": hashlib.sha256((root / retired_test_path).read_bytes()).hexdigest(),
          "source_head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(),
          "preimage_sha256": {path: hashlib.sha256(before.encode()).hexdigest() for path, (before, _) in changes.items() if before},
          "applied_to_workspace": False, "exit_code": check.returncode,
          "stdout": check.stdout, "stderr": check.stderr,
          "diff_sha256": hashlib.sha256(patch_path.read_bytes()).hexdigest()}
(output / "v2.1-enable-preflight.json").write_text(json.dumps(report, indent=2) + "\n")
assert check.returncode == 0, check.stderr

# Also verify applicability to the actual workspace, read-only.
actual_check = subprocess.run(["git", "apply", "--check", str(patch_path)], cwd=root, capture_output=True, text=True)
(output / "actual-workspace-check.json").write_text(json.dumps({"applied": False, "returncode": actual_check.returncode, "stdout": actual_check.stdout, "stderr": actual_check.stderr}, indent=2) + "\n")
assert actual_check.returncode == 0, actual_check.stderr
print(str(patch_path))
