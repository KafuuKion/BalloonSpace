#!/usr/bin/env python3
"""Copy an existing local Python/NumPy runtime; no installer, network, or Mach-O mutation."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from urllib.parse import unquote, urlsplit


FLOOR = 10 * 1024**3
SKIP_DIRECTORIES = {"__pycache__", "test", "tests", "idlelib", "tkinter", "turtledemo",
                    "ensurepip", "venv", "config-3.14-darwin"}
NUMPY_FOLDERS = {"numpy", "numpy-2.5.1.dist-info"}
PROBE_SOURCE = r'''import ctypes, hashlib, json, os, pathlib, ssl, sys
import _curses, _curses_panel
import compression.zstd
import numpy as np
expected = pathlib.Path(sys.argv[1]).resolve()
matrix = np.array([[3.0, 1.0], [1.0, 2.0]])
solution = np.linalg.solve(matrix, np.array([9.0, 8.0]))
assert np.allclose(solution, [2.0, 3.0])
assert np.allclose(np.linalg.svd(matrix)[1], [3.618033988749895, 1.381966011250105])
assert hashlib.sha256(b"svg-embedded-runtime").hexdigest() == "5c49a8e9d0e0757d18348f571be950daa21e9f722307612addd343857c04ca42"
encoded = compression.zstd.compress(b"local-runtime")
assert compression.zstd.decompress(encoded) == b"local-runtime"
assert sys.version_info[:2] == (3, 14) and np.__version__ == "2.5.1"
assert pathlib.Path(sys.executable).resolve() == expected / "bin/python3.14"
assert pathlib.Path(sys.prefix).resolve() == expected
assert pathlib.Path(sys.base_prefix).resolve() == expected
assert pathlib.Path(os.__file__).resolve().is_relative_to(expected)
assert pathlib.Path(np.__file__).resolve().is_relative_to(expected)
external = {name: module.__file__ for name, module in sys.modules.items()
            if name != "__main__" and getattr(module, "__file__", None)
            and getattr(getattr(module, "__spec__", None), "origin", None) != "frozen"
            and not str(module.__file__).startswith("<")
            and not pathlib.Path(module.__file__).resolve().is_relative_to(expected)}
assert not external, external
print(json.dumps({"status": "PASS_LOCAL_PYTHON_NUMPY_RUNTIME", "version": sys.version,
    "executable": sys.executable, "prefix": sys.prefix, "basePrefix": sys.base_prefix,
    "execPrefix": sys.exec_prefix, "sysPath": sys.path, "stdlib": os.__file__,
    "numpy": np.__file__, "numpyVersion": np.__version__, "linearSolve": solution.tolist(),
    "ssl": ssl.OPENSSL_VERSION, "zstdRoundtrip": True, "isolated": sys.flags.isolated,
    "dontWriteBytecode": sys.dont_write_bytecode, "externalModuleFiles": external}, sort_keys=True))
'''


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def metadata(path):
    value = path.stat()
    return dict(bytes=value.st_size, allocatedBytes=value.st_blocks * 512,
                mtimeNS=value.st_mtime_ns, mode=value.st_mode & 0o777)


def dependencies(path):
    result = subprocess.run(["/usr/bin/otool", "-L", str(path)], capture_output=True, text=True, check=True)
    return sorted({line.strip().split(" (compatibility", 1)[0]
                   for line in result.stdout.splitlines() if line.startswith("\t")})


def prepare(output, framework, provider_path):
    if output.exists():
        raise ValueError("Fresh no-clobber output required")
    if shutil.disk_usage(output.parent).free < FLOOR + 200 * 1024**2:
        raise ValueError("Keep10GiB plus200MiB copy budget")
    provider = json.loads(provider_path.read_text())
    runtime_pins = provider["numericalRuntimePins"]
    executable = Path(unquote(urlsplit(provider["python"]).path))
    if executable != framework / "bin/python3.14" or executable.is_symlink():
        raise ValueError("Expected original regular Python3.14 binary")
    if digest(executable) != provider["closurePins"]["python"]:
        raise ValueError("Pinned Python binary drift")
    selected = {"bin/python3.14": executable, "Python": framework / "Python",
                "Resources/Info.plist": framework / "Resources/Info.plist"}
    for relative in ["Resources/English.lproj/Documentation/license.html",
                     "Resources/English.lproj/Documentation/_sources/license.rst.txt"]:
        selected[relative] = framework / relative
    # The stock framework bin/python3.14 launcher execs this exact interpreter.
    # Preserve its complete signed resource set; it is run as a CLI, never opened.
    for source in (framework / "Resources/Python.app").rglob("*"):
        if source.is_symlink():
            raise ValueError("Unexpected Python CLI helper resource alias")
        if source.is_file():
            selected[str(source.relative_to(framework))] = source
    # Distribute the copied non-system libraries' own exact upstream licenses and
    # attribution texts from committed project sources; never fetch at runtime.
    license_root = Path(__file__).resolve().parents[1] / "packaging/svg-next/ThirdPartyLicenses"
    if not license_root.is_dir():
        raise ValueError("Committed third-party license sources are required")
    for source in sorted(license_root.rglob("*")):
        if source.is_symlink():
            raise ValueError("Third-party license source aliases are not admitted")
        if source.is_file():
            selected["Resources/ThirdPartyLicenses/" + str(source.relative_to(license_root))] = source
    stdlib = framework / "lib/python3.14"
    excluded = []
    for directory, directories, filenames in os.walk(stdlib, followlinks=False):
        current = Path(directory)
        relative = current.relative_to(stdlib)
        if relative.parts == ("site-packages",):
            excluded.extend(str((current / name).relative_to(framework)) for name in directories if name not in NUMPY_FOLDERS)
            directories[:] = [name for name in directories if name in NUMPY_FOLDERS]
            excluded.extend(str((current / name).relative_to(framework)) for name in filenames)
            filenames = []
        removed = [name for name in directories if name in SKIP_DIRECTORIES]
        excluded.extend(str((current / name).relative_to(framework)) for name in removed)
        directories[:] = [name for name in directories if name not in SKIP_DIRECTORIES]
        for name in filenames:
            source = current / name
            if name.endswith((".pyc", ".pyo")) or name.startswith("_tkinter.") or (current.name == "lib-dynload" and name.startswith("_test")):
                excluded.append(str(source.relative_to(framework)))
                continue
            if source.is_symlink():
                raise ValueError("Unexpected source stdlib/package symlink: " + str(source))
            selected[str(source.relative_to(framework))] = source
    for canonical, expected in runtime_pins.items():
        source = Path(canonical)
        relative = str(source.relative_to(framework))
        if not source.is_file() or source.is_symlink() or digest(source) != expected:
            raise ValueError("Original numerical runtime pin mismatch: " + canonical)
        selected[relative] = source
    native = {name for name in selected if name in ["Python", "bin/python3.14", "Resources/Python.app/Contents/MacOS/Python"]
              or name.endswith((".so", ".dylib"))}
    examined, dependency_rows = set(), []
    while native - examined:
        name = sorted(native - examined)[0]
        examined.add(name)
        source = selected[name]
        loaded = dependencies(source)
        dependency_rows.append(dict(path=name, declaredDependencies=loaded))
        for dependency in loaded:
            if dependency.startswith(("/usr/lib/", "/System/Library/")):
                continue
            if dependency.startswith(str(framework) + "/"):
                dep = Path(dependency)
                relative = str(dep.relative_to(framework))
                if relative.startswith("Frameworks/"):
                    raise ValueError("Unselected Tcl/Tk dependency: " + dependency)
                if relative not in selected:
                    if not dep.is_file() or not dep.resolve().is_relative_to(framework):
                        raise ValueError("Unresolved framework dependency: " + dependency)
                    selected[relative] = dep
                    native.add(relative)
                continue
            raise ValueError("Unresolved external native dependency: " + dependency)
    output.mkdir(parents=True, exist_ok=False)
    package = output / "CustomShapePythonRuntime"
    version = package / "Frameworks/Python.framework/Versions/3.14"
    version.mkdir(parents=True)
    source_rows, runtime_rows, licenses = [], [], []
    for relative, source in sorted(selected.items()):
        target = version / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        before, expected = metadata(source), digest(source)
        shutil.copy2(source, target, follow_symlinks=True)
        if target.is_symlink() or digest(target) != expected or metadata(source) != before:
            raise ValueError("Copy/source drift: " + relative)
        path = str(target.relative_to(package))
        row = dict(path=path, bytes=target.stat().st_size, SHA256=expected)
        runtime_rows.append(row)
        source_rows.append(dict(source=str(source), resolvedSource=str(source.resolve()), sourceMetadata=before,
                                destination=path, destinationMetadata=metadata(target), SHA256=expected,
                                sourceWasAlias=source.is_symlink(), copiedAsRegularFile=True))
        if (any(word in source.name.lower() for word in ["license", "copying"])
                or "/licenses/" in relative or relative.startswith("Resources/ThirdPartyLicenses/")):
            licenses.append(row)
    manifest = package / "RUNTIME-FILES.json"
    save(manifest, dict(schema="bundled-python-runtime/1", files=runtime_rows))
    relocation = [dict(canonicalPath=canonical, path=str((version / Path(canonical).relative_to(framework)).relative_to(package)), SHA256=expected)
                  for canonical, expected in sorted(runtime_pins.items())]
    receipt = dict(atUTC=now(), status="COPIED_PINNED_RUNTIME_NOT_PROBED", packageRoot=str(package),
                   sourceFramework=str(framework), canonicalPrefix=str(framework),
                   pythonPath="Frameworks/Python.framework/Versions/3.14/bin/python3.14",
                   versionPath="Frameworks/Python.framework/Versions/3.14", frameworksPath="Frameworks",
                   librariesPath="Frameworks/Python.framework/Versions/3.14/lib", manifestPath="RUNTIME-FILES.json",
                   manifestSHA256=digest(manifest), manifestBytes=manifest.stat().st_size,
                   files=len(runtime_rows), logicalBytes=sum(row["bytes"] for row in runtime_rows),
                   allocatedBytes=sum(row["destinationMetadata"]["allocatedBytes"] for row in source_rows),
                   pythonSHA256=digest(version / "bin/python3.14"), originalPythonSHA256=provider["closurePins"]["python"],
                   numericalRuntimePinCount=len(runtime_pins), symlinkCount=0, MachOMutations=0, signaturesChanged=False,
                   freeBytesAfterCopy=shutil.disk_usage(output).free,
                   filters=dict(excludedDirectoryNames=sorted(SKIP_DIRECTORIES), unrelatedSitePackagesExcluded=True,
                                tkinterExtensionExcluded=True, stdlibNativeTestHelpersExcluded=True),
                   probePending=True, sourceProviderManifest=str(provider_path))
    save(output / "COPY-SOURCE-PINS.json", dict(files=source_rows, excludedPaths=sorted(excluded)))
    save(output / "NATIVE-DEPENDENCIES.json", dict(files=dependency_rows))
    save(output / "LICENSES.json", dict(status="EXACT_INSTALLED_PYTHON_AND_NUMPY_LICENSE_FILES", files=licenses))
    save(output / "NUMERICAL-RUNTIME-RELOCATION.json", dict(canonicalPrefix=str(framework), files=relocation))
    (output / "PROBE-SOURCE.py").write_text(PROBE_SOURCE)
    save(output / "RUNTIME-RECEIPT.json", receipt)
    return receipt


def probe(output, name):
    if not re.fullmatch(r"probe-[0-9]{2}", name):
        raise ValueError("Expected a new probe-NN name")
    receipt = json.loads((output / "RUNTIME-RECEIPT.json").read_text())
    package = Path(receipt["packageRoot"])
    if digest(package / receipt["manifestPath"]) != receipt["manifestSHA256"]:
        raise ValueError("Prepared runtime manifest changed")
    evidence = output / name
    evidence.mkdir(exist_ok=False)
    environment = {key: value for key, value in os.environ.items()
                   if not key.startswith(("PYTHON", "DYLD_", "BALLOON_"))}
    internal = dict(DYLD_FRAMEWORK_PATH=str(package / receipt["frameworksPath"]),
                    DYLD_LIBRARY_PATH=str(package / receipt["librariesPath"]),
                    DYLD_PRINT_LIBRARIES="1", VECLIB_MAXIMUM_THREADS="1")
    environment.update(internal)
    argv = [str(package / receipt["pythonPath"]), "-I", "-B", str(output / "PROBE-SOURCE.py"),
            str(package / receipt["versionPath"])]
    with (evidence / "stdout.json").open("xb") as stdout, (evidence / "dyld-and-stderr.log").open("xb") as stderr:
        result = subprocess.run(argv, cwd=evidence, env=environment, stdout=stdout, stderr=stderr)
    text = (evidence / "dyld-and-stderr.log").read_text()
    loaded = sorted(set(re.findall(r"^dyld\[[0-9]+\]:\s+(?:<[^>]+>\s+)?(/.+)$", text, re.MULTILINE)))
    # New dyld normally prints UUID <...> before each absolute path.
    if not loaded:
        loaded = sorted({line[line.find("/"):].strip() for line in text.splitlines()
                         if line.startswith("dyld[") and "/" in line})
    local = [path for path in loaded if path.startswith(str(package) + "/")]
    non_system_external = [path for path in loaded if not path.startswith((str(package) + "/", "/usr/lib/", "/System/Library/"))]
    python_library = str(package / receipt["versionPath"] / "Python")
    row = dict(atUTC=now(), status="PASS_LOCAL_PYTHON_NUMPY_RUNTIME" if result.returncode == 0 else "FIRST_RUNTIME_PROBE_FAILURE",
               argv=argv, trustedChildEnvironment=internal, userEnvironmentRequired=False, exitCode=result.returncode,
               packageRoot=str(package), manifestSHA256=receipt["manifestSHA256"], loadedImages=loaded,
               localImages=local, nonSystemExternalImages=non_system_external,
               expectedLocalPythonLibrary=python_library, actualLocalPythonLibraryLoaded=python_library in loaded,
               stdout="stdout.json", stderr="dyld-and-stderr.log", AppStarts=0, network=False, install=False,
               MachOMutations=0, sourceFrameworkModified=False)
    if result.returncode == 0:
        row["pythonResult"] = json.loads((evidence / "stdout.json").read_text())
        if non_system_external or python_library not in loaded:
            row["status"] = "FIRST_RUNTIME_DEPENDENCY_CLOSURE_FAILURE"
    save(evidence / "PROBE-RECEIPT.json", row)
    if row["status"] != "PASS_LOCAL_PYTHON_NUMPY_RUNTIME":
        return row, 1
    receipt.update(status="PASS_COPIED_LOCAL_RUNTIME_AND_NUMPY_PROBE", probePending=False,
                   successfulProbe=str(evidence / "PROBE-RECEIPT.json"), freeBytesAfterProbe=shutil.disk_usage(output).free)
    save(output / "RUNTIME-RECEIPT.json", receipt)
    return row, 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--framework-source", type=Path, default=Path("/Library/Frameworks/Python.framework/Versions/3.14"))
    parser.add_argument("--provider-manifest", type=Path)
    parser.add_argument("--probe-existing", action="store_true")
    parser.add_argument("--probe-name", default="probe-01")
    args = parser.parse_args()
    output = args.output.absolute()
    if ".." in output.parts or output.is_symlink():
        raise ValueError("Use a new real private output path")
    if args.probe_existing:
        value, code = probe(output, args.probe_name)
    else:
        if not args.provider_manifest:
            parser.error("--provider-manifest required for a fresh copy")
        value, code = prepare(output, args.framework_source.resolve(strict=True), args.provider_manifest.resolve(strict=True)), 0
    summary_keys = ["status", "packageRoot", "manifestSHA256", "manifestBytes", "files", "logicalBytes",
                    "allocatedBytes", "exitCode", "actualLocalPythonLibraryLoaded", "nonSystemExternalImages"]
    print(json.dumps({key: value[key] for key in summary_keys if key in value}, ensure_ascii=False, indent=2))
    return code


if __name__ == "__main__":
    raise SystemExit(main())
