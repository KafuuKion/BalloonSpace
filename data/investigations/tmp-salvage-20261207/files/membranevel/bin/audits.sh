#!/bin/bash
# audits.sh: stage audits (dry3, pure, dryre; all families) for defaults, vxt=1, membrane mode 1; then sleep traces
M=$TMPDIR/balloonspace-claude/membranevel
MV_OUT=$M/out/a2-base MV_VARIANTS=dry3,pure,dryre $M/bin/run_filter.sh a2-base 'MembraneVelDiagTests/stageVelocityAudit'
MV_OUT=$M/out/a2-vxt1 MV_VXT=1 MV_VARIANTS=dry3,pure,dryre $M/bin/run_filter.sh a2-vxt1 'MembraneVelDiagTests/stageVelocityAudit'
MV_OUT=$M/out/a2-mtm1 MV_MODE=1 MV_VARIANTS=dry3,pure,dryre $M/bin/run_filter.sh a2-mtm1 'MembraneVelDiagTests/stageVelocityAudit'
MV_OUT=$M/out/s2-base MV_SLEEP=1 MV_VARIANTS=dry3,pure,dryre $M/bin/run_filter.sh s2-base 'MembraneVelDiagTests/settleSleep'
MV_OUT=$M/out/s2-vxt1 MV_SLEEP=1 MV_VXT=1 MV_VARIANTS=dry3,pure,dryre $M/bin/run_filter.sh s2-vxt1 'MembraneVelDiagTests/settleSleep'
echo done
