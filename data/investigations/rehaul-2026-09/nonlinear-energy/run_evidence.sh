#!/bin/bash
set -u

directory="data/investigations/rehaul-2026-09/nonlinear-energy"
binary="/private/tmp/balloon-unified-principles-prototype"
module_cache="/private/tmp/balloon-unified-principles-module-cache"

{
    echo "command: swiftc -O -module-cache-path ${module_cache} ${directory}/NonlinearEnergyPrototype.swift -o ${binary}"
    /usr/bin/time -p swiftc -O -module-cache-path "${module_cache}" "${directory}/NonlinearEnergyPrototype.swift" -o "${binary}"
} > "${directory}/build.log" 2>&1
build_status=$?
if [ "${build_status}" -ne 0 ]; then
    exit "${build_status}"
fi

"${binary}" --mode frozen > "${directory}/frozen-output.json"
{
    echo "command: python3 ${directory}/oracle.py --binary ${binary} --mode frozen"
    /usr/bin/time -p python3 "${directory}/oracle.py" --binary "${binary}" --mode frozen
} > "${directory}/frozen-red.log" 2>&1
frozen_status=$?
echo "exit_status=${frozen_status}" >> "${directory}/frozen-red.log"
if [ "${frozen_status}" -ne 1 ]; then
    echo "expected the frozen mechanism comparison to fail exactly the nonlinear cases" >&2
    exit 65
fi

"${binary}" --mode nonlinear > "${directory}/nonlinear-output.json"
{
    echo "command: python3 ${directory}/oracle.py --binary ${binary} --mode nonlinear"
    /usr/bin/time -p python3 "${directory}/oracle.py" --binary "${binary}" --mode nonlinear
} > "${directory}/nonlinear-green.log" 2>&1
green_status=$?
echo "exit_status=${green_status}" >> "${directory}/nonlinear-green.log"
if [ "${green_status}" -ne 0 ]; then
    exit "${green_status}"
fi

{
    echo "base_revision=8b836630b8883db774338e40e5448f92271f650e"
    uname -m
    sw_vers
    swiftc --version
    python3 --version
} > "${directory}/machine.txt"
