#!/bin/bash
R=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/renderlight
BS_RL_MODE=verify BS_RL_GROUP=1 BS_RL_OUT=$R/headv $R/run_tests.sh $R/logs/verify-cw.log RenderLightHarness || exit 1
BS_RL_MODE=verify BS_RL_OUT=$R/headv $R/run_tests.sh $R/logs/verify-cw-single.log RenderLightHarness
BS_RL_MODE=timing BS_RL_TAG=final BS_RL_OUT=$R/par $R/run_tests.sh $R/logs/timing-final.log RenderLightHarness
echo done-e
