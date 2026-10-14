#!/usr/bin/env python3
"""Copy only the nine round/static modules and named reference assets, checking the source manifest."""
from pathlib import Path
import hashlib
import json
import shutil

ROOT = Path(__file__).resolve().parents[4]
BASE = ROOT / "data/svg-import-preview-2026-10-01"
OUT = BASE / "static-reference-port-v1/frozen"
INPUT = BASE / "static-reference-dependencies-v1/manifest.json"
MODULES = ["build_round_final.py", "neckchain.py", "closing_nc.py", "closing_v32.py", "ncasset.py", "ncmesh.py", "areatable_replica.py", "nc_cert.py", "ssf_certifier_rn3.py"]
REFERENCES = {
    "round-final": ("/assets/round-final/", ["round.balloonmesh", "round.ssf.json"]),
    "round-v3": ("/assets/round-v3/", ["round.balloonmesh", "round.ssf.json"]),
    "Q67": ("/ssf-q67-2026-09-25/assets/", ["round.balloonmesh", "round.ssf.json"]),
    "history": ("/results/round-final-cert.json", ["round-final-cert.json"]),
}

def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def main() -> None:
    manifest = json.loads(INPUT.read_text())
    paths = []
    for name in MODULES:
        found = [x for x in manifest["files"] if Path(x["path"]).name == name]
        assert len(found) == 1, (name, len(found))
        paths.append((found[0], OUT / "source" / name))
    for group, (marker, names) in REFERENCES.items():
        for name in names:
            found = [x for x in manifest["files"] if Path(x["path"]).name == name and marker in x["path"]]
            assert len(found) == 1, (group, name, len(found))
            paths.append((found[0], OUT / "references" / group / name))
    entries = []
    for item, dest in paths:
        src = ROOT / item["path"]
        source_data = src.read_bytes()
        assert len(source_data) == item["bytes"] and sha(source_data) == item["sha256"], src
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dest)
        frozen_data = dest.read_bytes()
        assert len(frozen_data) == item["bytes"] and sha(frozen_data) == item["sha256"], dest
        entries.append({"source": item["path"], "frozenPath": str(dest.relative_to(OUT)), "bytes": len(frozen_data), "sha256": sha(frozen_data), "role": item["role"]})
    prod = next(x for x in manifest["files"] if x["path"] == "Resources/meshes/round.balloonmesh")
    data = (ROOT / prod["path"]).read_bytes()
    assert len(data) == prod["bytes"] and sha(data) == prod["sha256"]
    entries.append({"source": prod["path"], "frozenPath": None, "bytes": len(data), "sha256": sha(data), "role": prod["role"], "copied": False})
    result = {"schema": 1, "files": entries}
    print(json.dumps(result, ensure_ascii=False, indent=2))

if __name__ == "__main__":
    main()
