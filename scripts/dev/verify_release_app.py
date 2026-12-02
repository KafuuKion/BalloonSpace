#!/usr/bin/env python3
"""Read-only structural verification for a packaged BalloonSpace macOS app."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable


IDENTITY_KEYS = (
    "CFBundleIdentifier",
    "CFBundleExecutable",
    "CFBundleName",
    "CFBundlePackageType",
    "CFBundleShortVersionString",
    "CFBundleVersion",
    "CFBundleIconFile",
    "LSMinimumSystemVersion",
)
TREE_STATES = ("clean", "dirty", "unknown")
SVG_PROFILE = "nc7-ordinary1x-daily-svg"


def sha256(path: Path) -> str | None:
    try:
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()
    except OSError:
        return None


def check(name: str, expected: Any, actual: Any, passed: bool, **details: Any) -> dict[str, Any]:
    return {
        "name": name,
        "passed": bool(passed),
        "expected": expected,
        "actual": actual,
        **details,
    }


def load_plist(path: Path) -> tuple[dict[str, Any], str | None]:
    try:
        with path.open("rb") as stream:
            value = plistlib.load(stream)
        if not isinstance(value, dict):
            return {}, "plist root is not a dictionary"
        return value, None
    except (OSError, plistlib.InvalidFileException, ValueError) as exc:
        return {}, str(exc)


def read_build_info(path: Path) -> tuple[dict[str, str], str | None]:
    values: dict[str, str] = {}
    try:
        for line in path.read_text(encoding="utf-8").splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                values[key] = value
        return values, None
    except OSError as exc:
        return {}, str(exc)


def release_source_contract(repo_root: Path) -> tuple[str, Path, dict[str, Any], str | None]:
    """Resolve the same source-selected bundle identity as scripts/build_app.sh."""
    packaging = repo_root / "packaging"
    base_path = packaging / "Info.plist"
    base, base_error = load_plist(base_path)
    profile_path = packaging / "liquid" / "build-profile.json"
    if profile_path.is_file():
        flags = set(json.loads(profile_path.read_text(encoding="utf-8"))["modules"]["BalloonSpace"])
        if {"BALLOONSPACE_NC7_ORDINARY1X_DAILY", "BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE"} <= flags:
            template = packaging / "SVGNext-Info.plist"
            plist, error = load_plist(template)
            # The SVG build places the source icon from the base template into the bundle.
            plist["CFBundleIconFile"] = base.get("CFBundleIconFile")
            return SVG_PROFILE, template, plist, error
    return "generic", base_path, base, base_error


def versioned_bundle_name(profile: str, version: str) -> str:
    prefix = "BalloonSpace-SVGNextCandidate" if profile == SVG_PROFILE else "BalloonSpace"
    return f"{prefix}-{version}.app"


def source_inputs_sha256(repo_root: Path, icon_filename: str, profile: str = "generic") -> str:
    icon_name = icon_filename if icon_filename.endswith(".icns") else f"{icon_filename}.icns"
    paths = [
        repo_root / "Package.swift",
        repo_root / "Package.resolved",
        repo_root / "packaging" / "Info.plist",
        repo_root / "packaging" / "liquid" / "build-profile.json",
        repo_root / "scripts" / "build_app.sh",
        repo_root / "scripts" / "package_resources.sh",
        repo_root / "Resources" / icon_name,
    ]
    source_dirs = ["Sources", "Resources/meshes", "Resources/MenuBar"]
    if profile == SVG_PROFILE:
        paths.extend(repo_root / path for path in (
            "packaging/SVGNext-Info.plist", "scripts/package_svg_python_runtime.py",
        ))
        source_dirs.extend(("Resources/NC7", "Resources/R141Owned", "packaging/svg-next", "packaging/liquid/Resources"))
    for directory in (repo_root / path for path in source_dirs):
        if directory.is_dir():
            paths.extend(path for path in directory.rglob("*") if path.is_file() and not path.is_symlink())

    unique_paths = {path for path in paths if path.is_file() and not path.is_symlink()}
    ordered = sorted(unique_paths, key=lambda path: os.fsencode(path.relative_to(repo_root).as_posix()))
    fingerprint = hashlib.sha256()
    for path in ordered:
        content_hash = sha256(path)
        if content_hash is None:
            continue
        relative = path.relative_to(repo_root).as_posix()
        fingerprint.update(f"{relative}\t{content_hash}\n".encode("utf-8"))
    return fingerprint.hexdigest()


def add_asset_inventory(
    checks: list[dict[str, Any]],
    name: str,
    source_dir: Path,
    bundle_dir: Path,
    pattern: str,
    required_names: tuple[str, ...] = (),
) -> None:
    sources = {path.name: path for path in source_dir.glob(pattern) if path.is_file()}
    bundled = {path.name: path for path in bundle_dir.glob(pattern) if path.is_file()}
    source_names = sorted(sources)
    bundle_names = sorted(bundled)
    checks.append(check(
        f"{name}_source_inventory_nonempty",
        "at least one file",
        source_names,
        bool(source_names) and all(required in source_names for required in required_names),
        source_directory=str(source_dir),
        required_names=list(required_names),
    ))
    checks.append(check(
        f"{name}_inventory_matches",
        source_names,
        bundle_names,
        source_names == bundle_names and all(required in bundle_names for required in required_names),
        bundle_directory=str(bundle_dir),
    ))
    for asset_name in sorted(set(sources) | set(bundled)):
        source = sources.get(asset_name)
        bundle = bundled.get(asset_name)
        source_hash = sha256(source) if source else None
        bundle_hash = sha256(bundle) if bundle else None
        checks.append(check(
            f"{name}_{asset_name}_matches",
            source_hash,
            bundle_hash,
            source_hash is not None and source_hash == bundle_hash,
            source_path=str(source) if source else None,
            bundle_path=str(bundle) if bundle else None,
        ))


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


def verify_app(
    app_path: Path,
    repo_root: Path,
    expected_version: str,
    expected_build: str,
    expected_revision: str,
    command_runner: Callable[[list[str]], dict[str, Any]] = run_command,
) -> dict[str, Any]:
    app = app_path.expanduser().resolve()
    repo = repo_root.expanduser().resolve()
    contents = app / "Contents"
    resources = contents / "Resources"
    checks: list[dict[str, Any]] = []

    checks.append(check("repo_root_exists", True, repo.is_dir(), repo.is_dir(), path=str(repo)))
    checks.append(check("app_bundle_exists", True, app.is_dir(), app.is_dir(), path=str(app)))

    profile, source_plist_path, source_plist, source_plist_error = release_source_contract(repo)
    bundle_plist_path = contents / "Info.plist"
    bundle_plist, bundle_plist_error = load_plist(bundle_plist_path)
    checks.append(check("source_info_plist_readable", True, source_plist_error is None,
                        source_plist_error is None, path=str(source_plist_path), error=source_plist_error))
    checks.append(check("bundle_info_plist_readable", True, bundle_plist_error is None,
                        bundle_plist_error is None, path=str(bundle_plist_path), error=bundle_plist_error))
    for key in IDENTITY_KEYS:
        expected = source_plist.get(key)
        actual = bundle_plist.get(key)
        checks.append(check(f"plist_{key}", expected, actual,
                            expected is not None and actual == expected,
                            source_path=str(source_plist_path), bundle_path=str(bundle_plist_path)))

    checks.append(check("expected_version", expected_version,
                        source_plist.get("CFBundleShortVersionString"),
                        source_plist.get("CFBundleShortVersionString") == expected_version))
    checks.append(check("expected_build", expected_build, str(source_plist.get("CFBundleVersion")),
                        str(source_plist.get("CFBundleVersion")) == expected_build))
    expected_bundle_name = versioned_bundle_name(profile, expected_version)
    checks.append(check("versioned_bundle_name", expected_bundle_name, app.name, app.name == expected_bundle_name))

    build_info_path = resources / "BuildInfo.txt"
    build_info, build_info_error = read_build_info(build_info_path)
    checks.append(check("buildinfo_readable", True, build_info_error is None,
                        build_info_error is None, path=str(build_info_path), error=build_info_error))
    expected_build_info = {
        "revision": expected_revision,
        "configuration": "release",
        "bundle_identifier": source_plist.get("CFBundleIdentifier"),
        "version": expected_version,
        "build": expected_build,
    }
    for key, expected in expected_build_info.items():
        actual = build_info.get(key)
        checks.append(check(f"buildinfo_{key}", expected, actual, expected is not None and actual == str(expected),
                            path=str(build_info_path)))
    tree_state = build_info.get("source_tree_state")
    checks.append(check("buildinfo_source_tree_state", list(TREE_STATES), tree_state,
                        tree_state in TREE_STATES, path=str(build_info_path)))
    expected_inputs_hash = source_inputs_sha256(repo, str(source_plist.get("CFBundleIconFile", "")), profile)
    actual_inputs_hash = build_info.get("release_inputs_sha256")
    checks.append(check("buildinfo_release_inputs_sha256", expected_inputs_hash, actual_inputs_hash,
                        actual_inputs_hash == expected_inputs_hash, path=str(build_info_path)))

    macos = contents / "MacOS"
    executable_name = str(bundle_plist.get("CFBundleExecutable", "BalloonSpace"))
    for name in (executable_name, "balloonctl"):
        executable = macos / name
        executable_mode = bool(executable.stat().st_mode & 0o111) if executable.is_file() else False
        checks.append(check(
            f"executable_{name}",
            "present and executable",
            executable_mode,
            executable_mode,
            path=str(executable),
            sha256=sha256(executable) if executable_mode else None,
        ))

    source_meshes = repo / "Resources" / "meshes"
    bundled_meshes = resources / "meshes"
    add_asset_inventory(checks, "mesh", source_meshes, bundled_meshes, "*.balloonmesh")

    icon_filename = str(source_plist.get("CFBundleIconFile", ""))
    if not icon_filename.endswith(".icns"):
        icon_filename = f"{icon_filename}.icns"
    source_icon = repo / "Resources" / icon_filename
    bundle_icon = resources / icon_filename
    source_icon_hash = sha256(source_icon)
    bundle_icon_hash = sha256(bundle_icon)
    checks.append(check("app_icon_matches_source", source_icon_hash, bundle_icon_hash,
                        source_icon_hash is not None and source_icon_hash == bundle_icon_hash,
                        source_path=str(source_icon), bundle_path=str(bundle_icon)))

    add_asset_inventory(
        checks,
        "menu_bar_icon",
        repo / "Resources" / "MenuBar",
        resources,
        "MenuBarIcon*.png",
        required_names=("MenuBarIcon.png", "MenuBarIcon@2x.png"),
    )

    if app.is_dir():
        verify = command_runner(["codesign", "--verify", "--deep", "--strict", str(app)])
        signature_display = command_runner(["codesign", "-dv", "--verbose=4", str(app)])
    else:
        verify = {"available": False, "returncode": None, "stdout": "", "stderr": "app bundle missing"}
        signature_display = dict(verify)
    checks.append(check("codesign_verify", "codesign --verify --deep --strict succeeds", verify,
                        verify["available"] and verify["returncode"] == 0))
    checks.append(check("codesign_display", "codesign -dv --verbose=4 returns signature details",
                        signature_display,
                        signature_display["available"] and signature_display["returncode"] == 0))
    signature_text = f"{signature_display['stdout']}\n{signature_display['stderr']}"
    identifier_match = re.search(r"(?m)^Identifier=(.+)$", signature_text)
    signed_identifier = identifier_match.group(1).strip() if identifier_match else None
    expected_identifier = source_plist.get("CFBundleIdentifier")
    checks.append(check("signature_identifier_matches_plist", expected_identifier, signed_identifier,
                        signed_identifier is not None and signed_identifier == expected_identifier,
                        codesign_display=signature_display))

    return {
        "schema_version": 2,
        "checked_at_utc": datetime.now(timezone.utc).isoformat(),
        "app_path": str(app),
        "expected": {
            "version": expected_version,
            "build": expected_build,
            "revision": expected_revision,
            "bundle_identifier": expected_identifier,
        },
        "checks": checks,
        "passed": all(item["passed"] for item in checks),
        "execution_boundary": "No app executable was launched; only codesign read-only inspection commands were invoked.",
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_path", type=Path, help="Path to the .app bundle to inspect")
    parser.add_argument("--version", required=True, help="Expected CFBundleShortVersionString")
    parser.add_argument("--build", required=True, help="Expected CFBundleVersion")
    parser.add_argument("--revision", required=True, help="Expected BuildInfo revision")
    parser.add_argument("--output", required=True, type=Path, help="Destination JSON report")
    parser.add_argument("--source-root", type=Path, default=Path(__file__).resolve().parents[2],
                        help="Source checkout of the exact package being inspected (defaults to this checkout)")
    args = parser.parse_args()

    app = args.app_path.expanduser().resolve()
    output = args.output.expanduser().resolve()
    report = verify_app(app, args.source_root, args.version, args.build, args.revision)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False))
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
