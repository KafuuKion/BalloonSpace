#!/usr/bin/env python3
"""生成冻结末态与全程候选两个调查amalgam，不修改产品源码。"""

from pathlib import Path
import subprocess
import sys


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: build_amalgams.py OUTPUT_DIRECTORY")
    root = Path.cwd()
    output = Path(sys.argv[1])
    output.mkdir(parents=True, exist_ok=True)
    harness = root / "data/investigations/liquid-pressure-drive-candidate/liquid_pressure_drive_main.swift"
    frozen = output / "liquid_pressure_drive_frozen.swift"
    dynamic = output / "liquid_pressure_drive_dynamic.swift"
    subprocess.run(
        [sys.executable, "scripts/dev/amalgamate.py", "--harness", str(harness), "-o", str(frozen)],
        check=True,
    )
    source = frozen.read_text()
    old = "if transferLiquid(dt: dt, env: env) { syncRegions() }"
    new = "if probePressureDrivenTransferLiquid(dt: dt, env: env) { syncRegions() }"
    if source.count(old) != 1:
        raise SystemExit(f"expected exactly one product transfer call, found {source.count(old)}")
    dynamic.write_text(source.replace(old, new, 1))


if __name__ == "__main__":
    main()
