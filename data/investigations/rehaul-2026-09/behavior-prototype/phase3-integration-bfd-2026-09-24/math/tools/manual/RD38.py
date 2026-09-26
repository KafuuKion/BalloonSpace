# RD38: use standard air instead of the environment density on the uniform variable-mass path.
FILE = 'World.swift'
REPLACEMENTS = [
('let target = cell.masses(moles: cell.moles, ambientDensity: gas.settings.ambientDensity,\n                                     frozenMix: softness[b].frozenMix, snapshotRegionVolume: softness[b].snapshotRegionVolume)',
 'let target = cell.masses(moles: cell.moles, ambientDensity: WorldGasConstants.standardAirDensity,\n                                     frozenMix: softness[b].frozenMix, snapshotRegionVolume: softness[b].snapshotRegionVolume)'),
]
