"""Rebuild document evidence only. No builds, tests, simulation, IPC or source mutation."""
from pathlib import Path
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[3]
OUT = Path(__file__).resolve().parent
DECISIONS = {80, 97, 111, 112, 114, 115, 118, 122, 129, 141, 145, 170, 190, 196, 204, 214,
             243, 244, 245, 246, 247, 248, 249, 255, 256, 257, 258, 259, 260, 261, 262, 263,
             264, 265, 266, 267, 268, 269, 270, 271, 272, 280, 284, 305, 307}


def main():
    source = Path("docs/development-guide.md")
    text = (ROOT / source).read_text()
    matches = list(re.finditer(r"(?m)^(\d+)\. \*\*", text))
    rows = []
    for i, match in enumerate(matches):
        if int(match[1]) in DECISIONS:
            end = matches[i + 1].start() if i + 1 < len(matches) else len(text)
            rows.append({"decision": int(match[1]), "source": str(source),
                         "line": text[:match.start()].count("\n") + 1, "text": text[match.start():end]})
    (OUT / "historical-decisions.json").write_text(json.dumps(rows, ensure_ascii=False, indent=2))
    paths = [source, Path("docs/requirements-open-questions.md"),
             Path("docs/handoff/notes-large-force-validation-2026-09-21.md"),
             Path("data/investigations/notes-drag-intersection/README.md")]
    fable = ROOT / "data/investigations/deflated-idle-vibration/fable-release"
    paths += [p.relative_to(ROOT) for p in fable.glob("NOTES-A*.md")]
    paths.append((fable / "README.md").relative_to(ROOT))
    prototypes = ROOT / "data/investigations/rehaul-2026-09/behavior-prototype"
    paths += [p.relative_to(ROOT) for p in (prototypes / "candidate-coupled-material-step").glob("notes*/README.md")]
    paths.append((prototypes / "phase3-p3a-friction-2026-09-24/README.md").relative_to(ROOT))
    manifest = []
    for path in paths:
        raw = (ROOT / path).read_bytes()
        manifest.append({"path": str(path), "sha256": hashlib.sha256(raw).hexdigest(), "bytes": len(raw)})
    (OUT / "source-manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
