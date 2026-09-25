# RH18 (P3-H, review H1): prepareRetreatFrame does not withdraw the layer commands of an uncommitted earlier attempt (it writes each stale command back instead of the value it replaced, so the back-layer command of a failed trigger frame survives a retry that decides differently). Named H2.
FILE = 'World.swift'
REPLACEMENTS = [
('                pairFilter.pendingLayers[issued.body] = issued.prior\n',
 '                pairFilter.pendingLayers[issued.body] = issued.layer\n'),
]
