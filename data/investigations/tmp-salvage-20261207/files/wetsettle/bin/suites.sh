#!/usr/bin/env bash
# suites.sh <label>: water suites + extra wet suites in the wetsettle worktree (testbase scratch)
W=$TMPDIR/balloonspace-claude/wetsettle
$W/bin/run_filter.sh water-$1 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests|WetOutlineValidatorTests|WetTopologySweepTests' testbase
$W/bin/run_filter.sh extra-$1 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' testbase
echo SUITESDONE-$1
