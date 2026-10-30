#!/usr/bin/env python3
"""Install the repository-local staged test-data guard without replacing a hook."""
import argparse
from pathlib import Path
import subprocess

HOOK = '''#!/bin/sh
# BalloonSpace staged test-data guard, v1
set -eu
root=$(git rev-parse --show-toplevel)
common=$(git rev-parse --path-format=absolute --git-common-dir)
guard="$root/scripts/dev/check_test_data_tracking.py"
if [ ! -f "$guard" ]; then
    guard="$(dirname "$common")/scripts/dev/check_test_data_tracking.py"
fi
exec python3 "$guard" --project-root "$root"
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-root", default=".")
    args = parser.parse_args()
    root = Path(args.project_root).resolve()
    custom = subprocess.run(["git", "-C", str(root), "config", "--get", "core.hooksPath"],
                            capture_output=True, text=True)
    if custom.returncode not in (0, 1):
        raise SystemExit(custom.stderr.strip())
    if custom.returncode == 0:
        raise SystemExit("Existing core.hooksPath retained; integrate the guard with its owner.")
    common = Path(subprocess.check_output(
        ["git", "-C", str(root), "rev-parse", "--path-format=absolute", "--git-common-dir"],
        text=True).strip())
    hook = common / "hooks/pre-commit"
    if hook.exists() or hook.is_symlink():
        if hook.is_file() and not hook.is_symlink() and hook.read_text() == HOOK:
            print(f"test-data hook already installed: {hook}")
            return
        raise SystemExit(f"Existing hook retained; integrate the guard with its owner: {hook}")
    hook.parent.mkdir(parents=True, exist_ok=True)
    with hook.open("x") as handle:
        handle.write(HOOK)
    hook.chmod(0o755)
    print(f"installed test-data guard: {hook}")


if __name__ == "__main__":
    main()
