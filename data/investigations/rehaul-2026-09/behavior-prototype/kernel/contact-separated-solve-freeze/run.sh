#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repository="${1:-$(git -C "$script_dir" rev-parse --show-toplevel)}"
output="${2:-$script_dir/exact-results.json}"
scratch="$(mktemp -d /private/tmp/balloon-v2-contact-separated.XXXXXX)"
adapter_commit="a06cacd7890e6213b9a9825dcf3a207cf9969cb7"
kernel_commit="e72e02ecc895ec1d806745169b6186b0160aa516"
source_root="data/investigations/rehaul-2026-09/behavior-prototype"

git -C "$repository" show "$kernel_commit:$source_root/Kernel.swift" > "$scratch/Kernel.swift"
cp "$repository/$source_root/kernel/area-weighted-contact-factorization-diagnosis/frame9-positions.json" "$scratch/frame9-positions.json"
patch "$scratch/Kernel.swift" "$repository/$source_root/kernel/area-weighted-contact-factorization-diagnosis/instrumentation.patch"
patch "$scratch/Kernel.swift" "$script_dir/separated-solve.patch"

git -C "$repository" show "$adapter_commit:$source_root/probe/AssetAdapter.swift" > "$scratch/AssetAdapter.swift"
git -C "$repository" show "$adapter_commit:$source_root/probe/Metrics.swift" > "$scratch/Metrics.swift"
git -C "$repository" show "$adapter_commit:$source_root/candidate-local-inflation/CandidateLocalInflationAdapter.swift" > "$scratch/CandidateLocalInflationAdapter.swift"
git -C "$repository" show "$adapter_commit:$source_root/candidate-shared-inflation-reference/SharedInflationAdapter.swift" > "$scratch/SharedInflationAdapter.swift"

swiftc -warnings-as-errors -O -framework Accelerate \
  "$scratch/Kernel.swift" \
  "$scratch/AssetAdapter.swift" \
  "$scratch/Metrics.swift" \
  "$scratch/CandidateLocalInflationAdapter.swift" \
  "$scratch/SharedInflationAdapter.swift" \
  "$script_dir/SeparatedDiagnosticMain.swift" \
  -module-cache-path "$scratch/module-cache" \
  -o "$scratch/contact-separated-diagnose"

"$scratch/contact-separated-diagnose" "$repository" "$scratch/frame9-positions.json" "$output"

jq -e '
  .originalStopReason == "factorizationFailed" and
  (.originalRecords | length) == 2 and
  (all(.originalRecords[]; (.numericFactorStatus | contains("-1")) and (.solveRan == false))) and
  .separated.contactRowCount == 3 and
  .separated.augmentedRowCount == 4 and
  .separated.k0SolveRan and
  (.separated.k0NumericFactorStatus | contains("rawValue: 0")) and
  .separated.smallSystemFactorStatus == "ok" and
  .separated.directionFinite and
  .separated.lambdaFinite and
  .separated.exactGradientDotDirection < 0 and
  .separated.firstEquationScaledResidual < 1e-12 and
  (all(.separated.secondEquationRows[]; (.absoluteResidual >= 0) and (.scale > 0) and (.scaledResidual < 1e-6))) and
  .moderateScaleControl.correctSolvePassed and
  .moderateScaleControl.reversedSignDetected and
  .moderateScaleControl.omittedContactDetected
' "$output" >/dev/null

echo "CONTACT-SEPARATED-CHECKS 15/15 output=$output scratch=$scratch"
