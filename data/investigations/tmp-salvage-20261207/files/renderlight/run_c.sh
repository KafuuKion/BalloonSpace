#!/bin/bash
R=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/renderlight
BS_RL_MODE=verify BS_RL_GROUP=1 BS_RL_OUT=$R/headv $R/run_tests.sh $R/logs/verify-par2.log RenderLightHarness || exit 1
BS_RL_MODE=parcheck BS_RL_OUT=$R/par $R/run_tests.sh $R/logs/parcheck2.log RenderLightHarness
BS_RL_MODE=dumpcrowd BS_RL_OUT=$R/dumpcrowd $R/run_tests.sh $R/logs/dumpcrowd.log RenderLightHarness
