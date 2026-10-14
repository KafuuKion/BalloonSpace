#!/usr/bin/env python3
"""Sample only a newly launched archived-world Release XCTest process."""
import os
from pathlib import Path
import subprocess
import time

root = Path(__file__).resolve().parents[2]
directory = root / "data/investigations/startup-2026-09-30"
bundle = root / "data/build-cache/swiftpm/main/arm64-apple-macosx/release/BalloonSpacePackageTests.xctest"
xctest = subprocess.check_output(["xcrun", "--find", "xctest"], text=True).strip()
env = os.environ.copy()
env.update(VECLIB_MAXIMUM_THREADS="1", BALLOON_STARTUP_PROFILE="1", BALLOON_STARTUP_PROFILE_FRAMES="600", BALLOON_STARTUP_PROFILE_WORKERS="1", BALLOON_STARTUP_PROFILE_OUTPUT="profile-layout-energy-sample.csv")
with (directory / "layout-energy-sample-test.log").open("w") as output:
    process = subprocess.Popen([xctest, "-XCTest", "BalloonSpaceTests.StartupRecoveryTests/testArchivedStartupProfileWhenRequested", str(bundle)], cwd=root, env=env, stdout=output, stderr=subprocess.STDOUT)
    time.sleep(10)
    if process.poll() is None:
        subprocess.run(["/usr/bin/sample", str(process.pid), "3", "1", "-file", str(directory / "layout-energy-sample.txt")], check=True)
    raise SystemExit(process.wait())
