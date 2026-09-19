#!/usr/bin/env python3
"""Insert the one-off A2 time-scale candidate into an amalgamated liquid probe."""

from pathlib import Path
import sys


def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected one insertion point, found {count}")
    return text.replace(old, new, 1)


if len(sys.argv) != 2:
    raise SystemExit("usage: insert_time_scale.py AMALGAMATED_SWIFT")

path = Path(sys.argv[1])
source = path.read_text()

source = replace_once(
    source,
    "    private var ramps: [[GasRamp]]\n",
    "    private var ramps: [[GasRamp]]\n"
    "    // A2 scratch candidate only: fixed at the first effective liquid outflow.\n"
    "    private var a2LiquidProcessScale: Double?\n",
    "cached scale field",
)

source = replace_once(
    source,
    """                let vJet = (2.0 * dpDrive / rhoIn).squareRoot()
                let exitArea = dischargesLiquid ? orificeArea * GasNetwork.liquidOrificeAreaScale : orificeArea
                let q = orificeDischargeCoefficient * exitArea * vJet
""",
    """                let vJet = (2.0 * dpDrive / rhoIn).squareRoot()
                let physicalQ = orificeDischargeCoefficient * orificeArea * vJet
                if dischargesLiquid && a2LiquidProcessScale == nil && physicalQ > 0 {
                    let initialLiquid = totalLiquidVolume
                    a2LiquidProcessScale = initialLiquid / (10.0 * physicalQ)
                    print(String(format: "# a2_scale V0_mL=%.1f Qphysical_mLps=%.1f scale=%.6f",
                                 initialLiquid * 1e6, physicalQ * 1e6, a2LiquidProcessScale!))
                }
                let liquidScale = a2LiquidProcessScale ?? 1.0
                let exitArea = dischargesLiquid ? orificeArea * liquidScale : orificeArea
                let q = orificeDischargeCoefficient * exitArea * vJet
""",
    "nozzle flow",
)

source = replace_once(
    source,
    "            var dv = orificeDischargeCoefficient * gap * (2.0 * g * head).squareRoot() * dt\n",
    "            var dv = orificeDischargeCoefficient * gap * (2.0 * g * head).squareRoot() * dt * (a2LiquidProcessScale ?? 1.0)\n",
    "inter-chamber liquid flow",
)

path.write_text(source)
