from pathlib import Path
from datetime import datetime, timezone
import json
import subprocess

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent / "evidence"
OUT.mkdir(parents=True, exist_ok=True)
# Only source/document reads and evidence writes. No Swift, App or performance execution.
RANGES = {
    "docs/handoff/release-priorities-2026-09-19.md": [(15, 31)],
    "Sources/BalloonCore/Attachments.swift": [(185, 289)],
    "Sources/BalloonCore/PhysicsWorld.swift": [(587, 655), (2012, 2047)],
    "Sources/BalloonCore/WorldSnapshot.swift": [(242, 275)],
    "Sources/BalloonCore/WorldCommand.swift": [(132, 145)],
    "Sources/BalloonWorld2/WorldProductReadings.swift": [(12, 56)],
    "Sources/BalloonWorld2/World2FixedScene.swift": [(575, 621), (996, 1019), (1288, 1331), (1589, 1610)],
    "Sources/BalloonWorld2/World.swift": [(881, 917), (1181, 1222), (3910, 3923), (10209, 10227), (10278, 10302), (10393, 10421), (10603, 10643), (10666, 10676), (10760, 10786)],
    "Sources/BalloonSpace/InputRouter.swift": [(20, 30), (103, 138), (178, 205), (259, 308)],
    "Sources/BalloonSpace/LayerManager.swift": [(191, 196), (404, 441), (582, 602)],
    "Sources/BalloonSpace/ContextMenuController.swift": [(65, 119)],
    "Sources/BalloonSpace/BalloonRenderer.swift": [(1813, 1843)],
    "Sources/BalloonSpace/AppDelegate.swift": [(757, 781), (878, 891)],
    "Sources/BalloonSpace/World2BackendCandidate.swift": [(25, 31)],
    "Tests/BalloonCoreTests/AttachmentTests.swift": [(119, 172), (174, 205)],
    "Tests/BalloonSpaceTests/ConnectionBandTests.swift": [(7, 60)],
    "Tests/BalloonSpaceTests/World2BackendCandidateTests.swift": [(647, 655)],
    "docs/handoff/v2-world-phase3-design-2026-09-23.md": [(503, 523)],
}
for path, ranges in RANGES.items():
    lines = (ROOT / path).read_text().splitlines()
    name = path.replace("/", "__") + ".txt"
    chunks = [f"Original path: {path}\n"]
    for start, end in ranges:
        chunks.append(f"\nLines {start}-{end}\n")
        chunks.extend(f"{n}: {lines[n - 1]}\n" for n in range(start, min(end, len(lines)) + 1))
    (OUT / name).write_text("".join(chunks))
historical = subprocess.check_output(["git", "show", "9311e6a:Sources/BalloonCore/Attachments.swift"], cwd=ROOT, text=True).splitlines()
(OUT / "legacy-9311e6a-Attachments.swift.txt").write_text("Historical decision 150 commit 9311e6a, Sources/BalloonCore/Attachments.swift\n" + "".join(f"{n}: {historical[n - 1]}\n" for n in range(184, min(284, len(historical)) + 1)))
(OUT / "manifest.json").write_text(json.dumps({"captured_at_utc": datetime.now(timezone.utc).isoformat(), "head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(), "basis": "current working-tree source, including root-owned uncommitted D1/D2 changes; not a packaged-binary audit", "ranges": RANGES, "historical_commit": "9311e6a", "executed": "read-only source/document capture only; no Swift tests, app launch or performance measurement"}, ensure_ascii=False, indent=2) + "\n")
print(f"Captured {len(RANGES)} current source/document excerpts and one historical excerpt into {OUT}")
