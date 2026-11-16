#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
prototype="$root/data/investigations/rehaul-2026-09/behavior-prototype"
target="$root/Sources/BalloonWorld2"
files=(Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift WorldGas.swift World.swift BoundedIslandExecutor.swift P3RetreatController.swift)

if [[ ! -d "$prototype" ]]; then
    printf 'Historical prototype is missing: %s\nFind preserved sources: python3 %s/data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py --find behavior-prototype/Kernel.swift --limit 200\n' "$prototype" "$root" >&2
    exit 1
fi

different=0
for file in "${files[@]}"; do
    if ! cmp -s "$prototype/$file" "$target/$file"; then
        printf 'different: %s\n' "$file"
        different=1
    fi
done
if (( different )); then
    printf 'Historical snapshots differ; inspect the identified versions and their evidence.\n' >&2
    exit 1
fi
printf 'BalloonWorld2 snapshot matches all %s listed prototype sources.\n' "${#files[@]}"
