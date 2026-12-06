# Known-issue review 2026-12-05 (thread Q)

Scope: every `withKnownIssue` in the release suite at 3a06d9ca (BalloonCoreTests 42 tests / 51 records,
BalloonMeshKitTests 5 tests / 5 records). Baseline run: `scripts/dev/run_release_tests.sh` (release), 0
failures, all 56 records known. "ref" = the reference World most tests construct (`PhysicsWorld(settings:rng:)`);
"prod" = the App's World (`makeSharedWetReferenceFuture`, `.ownedProduction`, `stepOwned` with 4 substeps,
the `ProductionWorld` helper in ProductionReproTests.swift). Prod values below were measured on that helper.

Categories: (a) outdated expectation, (b) test-construction (non-App setup), (c) real product defect.

PLACEHOLDER
