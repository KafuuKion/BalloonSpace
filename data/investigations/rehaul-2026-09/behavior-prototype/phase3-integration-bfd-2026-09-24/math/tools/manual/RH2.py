# RH2 (P3-H, design RH2): a body-window pair whose filter holds again (a return) is admitted at once, without the strict legality check. Named HD1 HD6.
FILE = 'World.swift'
REPLACEMENTS = [
('                guard check.block == nil else { continue }\n                pairAdmitted[b][k] = true\n',
 '                guard check.block == nil || old == .excluded else { continue }\n                pairAdmitted[b][k] = true\n'),
]
