from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text()
s=s.replace('a2LiquidProcessScale = initialLiquid / (10.0 * physicalQ)', 'a2LiquidProcessScale = CommandLine.arguments.contains("--physical-time") ? 1.0 : initialLiquid / (10.0 * physicalQ)',1)
needle='''            rows.append(row)
        }
    }
    return rows
'''
addition=r'''            rows.append(row)
            if f % 60 == 0 {
                let values = gas.chamberIndices.map { ci -> String in
                    let r = body.regions[ci]
                    let surface = body.liquidSurface(region: r, gravity: GasEnvironment.standardAir.gravity)
                    return String(format: "%d:V=%.2f,h=%.2f,D=%.2f", ci, gas.mixtures[ci].liquidVolume * 1e6,
                                  ((surface?.level ?? 0) - body.centroid.y) * 1000, r.meanDepth() * 1000)
                }.joined(separator: ";")
                let nz = body.nozzle!
                let lipY = (body.positions[nz.lipA].y + body.positions[nz.lipB].y) / 2
                print(String(format: "# state t=%.1f V=%.2f Q=%.2f d=%.3f lipRel=%.2f %@", row.t,
                             row.liquid * 1e6, row.flow * 1e6, row.orifice * 1000,
                             (lipY - body.centroid.y) * 1000, values))
            }
        }
    }
    return rows
'''
assert s.count(needle)==1;s=s.replace(needle,addition,1);p.write_text(s)
