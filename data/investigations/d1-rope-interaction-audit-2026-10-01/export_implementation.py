from pathlib import Path
from datetime import datetime, timezone
import difflib
import json
import subprocess

ROOT = Path(__file__).resolve().parents[3]
OUT = Path(__file__).resolve().parent / "implementation"
OUT.mkdir(parents=True, exist_ok=True)
PATHS = [
    "Sources/BalloonCore/ConnectionHitTest.swift", "Sources/BalloonCore/PhysicsWorld.swift",
    "Sources/BalloonCore/WorldCommand.swift", "Sources/BalloonCore/WorldSnapshot.swift",
    "Sources/BalloonSpace/ContextMenuController.swift", "Sources/BalloonSpace/InputRouter.swift",
    "Sources/BalloonSpace/LayerManager.swift", "Sources/BalloonSpace/Localization.swift",
    "Sources/BalloonSpace/World2BackendCandidate.swift", "Sources/BalloonSpace/ScopedConnectionCommandQueue.swift", "Sources/BalloonWorld2/World.swift",
    "Sources/BalloonWorld2/World2FixedScene.swift", "Tests/BalloonCoreTests/ConnectionHitTests.swift",
    "Tests/BalloonWorld2Tests/SingleConnectionDisconnectTests.swift", "Tests/BalloonSpaceTests/SingleConnectionInteractionTests.swift",
    "Tests/BalloonSpaceTests/ScopedConnectionCommandQueueTests.swift",
]
patch = []
for path in PATHS:
    result = subprocess.run(["git", "show", f"859bb58:{path}"], cwd=ROOT, text=True, capture_output=True)
    old = result.stdout if result.returncode == 0 else ""
    new = (ROOT / path).read_text()
    patch.extend(difflib.unified_diff(old.splitlines(True), new.splitlines(True), fromfile="a/" + path if old else "/dev/null", tofile="b/" + path))
    destination = OUT / "source" / path
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(new)
(OUT / "production-and-tests-change.patch").write_text("".join(patch))
manifest = {
    "prepared_at_utc": datetime.now(timezone.utc).isoformat(),
    "source_baseline": "859bb58",
    "head_at_export": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
    "owned_paths": PATHS,
    "appdelegate": "unapplied patch only; production source untouched by this task",
    "swift_or_app_execution": False,
    "new_suites": {"ConnectionHitTests": 6, "SingleConnectionDisconnectTests": 2, "SingleConnectionInteractionTests": 9, "ScopedConnectionCommandQueueTests": 3},
    "scope_refresh_points": ["initial empty scene construction", "pending archive restoration assigns a new World2FixedScene reference", "clean-scene recovery after scene=nil", "candidate replacement in AppDelegate", "legacy PhysicsWorld replacement"],
    "id_semantics": "actual per-world band.id; optional for old snapshots; actual owner reference captured at press; no saved-format changes or randomized physical metadata",
    "static_checks": ["git diff --check; no compilation or execution", "source snapshots exported from listed owned paths"],
}
(OUT / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
print(f"Exported {len(PATHS)} source/test paths; 20 tests prepared, none run.")
