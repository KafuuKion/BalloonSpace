#!/bin/bash
# withknobs.sh: run the probe named by $MV_PROBE with extra knobs $MV_EXTRA appended to BS_KNOBS (for ident-g as a "probe")
exec env BS_KNOBS="${BS_KNOBS:+$BS_KNOBS,}$MV_EXTRA" "$MV_PROBE" "$@"
