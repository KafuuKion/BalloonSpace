#!/bin/bash
R=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/renderlight
BS_RL_MODE=verify BS_RL_GROUP=1 BS_RL_OUT=$R/headv $R/run_tests.sh $R/logs/verify-par3.log RenderLightHarness || exit 1
BS_RL_MODE=parcheck BS_RL_OUT=$R/par $R/run_tests.sh $R/logs/parcheck3.log RenderLightHarness
echo done-d
