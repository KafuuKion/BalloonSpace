# RE13 (P3-E1): the fill map of p_env(t1) is not committed into the cell (the next piece reads the old pressure's map). Named EM3.
FILE = 'World.swift'
REPLACEMENTS = [
('            if b < gasPieceMaps.count, let map = gasPieceMaps[b] { cell.map = map } // P3-E1: the map of p_env(t1)\n', ''),
]
