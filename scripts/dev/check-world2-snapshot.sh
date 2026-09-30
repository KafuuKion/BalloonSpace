#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
prototype="$root/data/investigations/rehaul-2026-09/behavior-prototype"
target="$root/Sources/BalloonWorld2"
files=(Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift WorldGas.swift World.swift BoundedIslandExecutor.swift P3RetreatController.swift)

different=0
for file in "${files[@]}"; do
    if ! cmp -s "$prototype/$file" "$target/$file"; then
        printf 'different: %s\n' "$file"
        different=1
    fi
done
if (( different )); then
    printf 'Review and merge prototype changes into Sources/BalloonWorld2 explicitly.\n' >&2
    exit 1
fi
printf 'BalloonWorld2 snapshot matches all %s listed prototype sources.\n' "${#files[@]}"
