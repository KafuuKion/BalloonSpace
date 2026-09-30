#!/usr/bin/env python3
"""Read-only structural verification for a packaged BalloonSpace macOS app."""

from __future__ import annotations

import argparse
import hashlib
import json
import plistlib
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


MESH_NAMES = (
    "bunny.balloonmesh",
    "donut.balloonmesh",
    "heart.balloonmesh",
    "notes.balloonmesh",
    "rabbit-cookie.balloonmesh",
    "round.balloonmesh",
    "treble.balloonmesh",
)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def check(name: str, expected: Any, actual: Any, passed: bool, **details: Any) -> dict[str, Any]:
    return {
        "name": name,
        "passed": bool(passed),
        "expected": expected,
        "actual": actual,
        **details,
    }


def run_command(argv: list[str]) -> dict[str, Any]:
    try:
        result = subprocess.run(argv, capture_output=True, text=True, check=False)
        return {
            "available": True,
            "returncode": result.returncode,
            "stdout": result.stdout.strip(),
            "stderr": result.stderr.strip(),
        }
    except OSError as exc:
        return {
            "available": False,
            "returncode": None,
            "stdout": "",
            "stderr": str(exc),
        }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_path", type=Path, help="Path to the .app bundle to inspect")
    parser.add_argument("--version", required=True, help="Expected CFBundleShortVersionString")
    parser.add_argument("--build", required=True, help="Expected CFBundleVersion")
    parser.add_argument("--revision", required=True, help="Expected BuildInfo revision")
    parser.add_argument("--output", required=True, type=Path, help="Destination JSON report")
    args = parser.parse_args()

    app = args.app_path.expanduser().resolve()
    repo_root = Path(__file__).resolve().parents[2]
    contents = app / "Contents"
    resources = contents / "Resources"
    checks: list[dict[str, Any]] = []

    checks.append(check("app_bundle_exists", True, app.is_dir(), app.is_dir(), path=str(app)))

    plist_path = contents / "Info.plist"
    plist: dict[str, Any] = {}
    plist_error = None
    try:
        with plist_path.open("rb") as stream:
            plist = plistlib.load(stream)
    except (OSError, plistlib.InvalidFileException, ValueError) as exc:
        plist_error = str(exc)
    actual_version = plist.get("CFBundleShortVersionString")
    actual_build = plist.get("CFBundleVersion")
    checks.append(check("plist_version", args.version, actual_version, actual_version == args.version, path=str(plist_path), error=plist_error))
    checks.append(check("plist_build", args.build, actual_build, str(actual_build) == args.build, path=str(plist_path), error=plist_error))

    build_info_path = resources / "BuildInfo.txt"
    build_info: dict[str, str] = {}
    build_info_error = None
    try:
        for line in build_info_path.read_text(encoding="utf-8").splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                build_info[key] = value
    except OSError as exc:
        build_info_error = str(exc)
    actual_revision = build_info.get("revision")
    actual_configuration = build_info.get("configuration")
    checks.append(check("buildinfo_revision", args.revision, actual_revision, actual_revision == args.revision, path=str(build_info_path), error=build_info_error))
    checks.append(check("buildinfo_configuration", "release", actual_configuration, actual_configuration == "release", path=str(build_info_path), error=build_info_error))

    macos = contents / "MacOS"
    for executable_name in ("BalloonSpace", "balloonctl"):
        executable = macos / executable_name
        exists_and_executable = executable.is_file() and bool(executable.stat().st_mode & 0o111) if executable.exists() else False
        binary_hash = sha256(executable) if exists_and_executable else None
        checks.append(check(
            f"executable_{executable_name}",
            {"exists": True, "executable": True, "sha256": "recorded"},
            {"exists": executable.is_file(), "executable": exists_and_executable, "sha256": binary_hash},
            exists_and_executable,
            path=str(executable),
        ))

    bundled_meshes = resources / "meshes"
    source_meshes = repo_root / "Resources" / "meshes"
    for mesh_name in MESH_NAMES:
        bundled = bundled_meshes / mesh_name
        source = source_meshes / mesh_name
        bundled_hash = sha256(bundled) if bundled.is_file() else None
        source_hash = sha256(source) if source.is_file() else None
        checks.append(check(
            f"mesh_{mesh_name}",
            {"source_sha256": source_hash, "bundle_matches_source": True},
            {"bundle_sha256": bundled_hash, "source_sha256": source_hash, "bundle_matches_source": bundled_hash is not None and bundled_hash == source_hash},
            bundled_hash is not None and source_hash is not None and bundled_hash == source_hash,
            bundle_path=str(bundled),
            source_path=str(source),
        ))

    verify = run_command(["codesign", "--verify", "--deep", "--strict", str(app)])
    signature_display = run_command(["codesign", "-dv", "--verbose=4", str(app)])
    checks.append(check(
        "codesign_verify",
        "codesign --verify --deep --strict succeeds",
        verify,
        verify["available"] and verify["returncode"] == 0,
        signature_display=signature_display,
    ))
    checks.append(check(
        "codesign_display",
        "codesign -dv --verbose=4 returns signature details",
        {
            "returncode": signature_display["returncode"],
            "stdout": signature_display["stdout"],
            "stderr": signature_display["stderr"],
        },
        signature_display["available"] and signature_display["returncode"] == 0,
    ))

    report = {
        "schema_version": 1,
        "checked_at_utc": datetime.now(timezone.utc).isoformat(),
        "app_path": str(app),
        "expected": {"version": args.version, "build": args.build, "revision": args.revision},
        "checks": checks,
        "passed": all(item["passed"] for item in checks),
    }
    output = args.output.expanduser().resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False))
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
