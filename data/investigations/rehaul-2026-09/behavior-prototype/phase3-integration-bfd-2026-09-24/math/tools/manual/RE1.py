# RE1 (P3-E1, design E.4): the added mass C_a rho v_i is counted in the weight (m_w,i = latex + content - rho v_i + C_a rho v_i). Named E2.
FILE = 'WorldGas.swift'
REPLACEMENTS = [
('            weight[i] = l + (content - displaced) * volumeShares[i]',
 '            weight[i] = l + (content - displaced + added) * volumeShares[i]'),
]
