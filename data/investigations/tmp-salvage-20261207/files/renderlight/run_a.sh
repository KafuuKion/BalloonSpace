#!/bin/bash
R=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/renderlight
BS_RL_MODE=dumpv BS_RL_OUT=$R/headv $R/run_tests.sh $R/logs/dumpv.log RenderLightHarness
BS_RL_MODE=pixels BS_RL_OUT=$R/pix-float $R/run_tests.sh $R/logs/pix-float.log RenderLightHarness
