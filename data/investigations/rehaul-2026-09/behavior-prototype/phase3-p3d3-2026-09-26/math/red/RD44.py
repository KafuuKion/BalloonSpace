# Recoil on open outflow but omit the outflow from the gas balance. GSD4s must reject it.
FILE = 'WorldGas.swift'
REPLACEMENTS = [
('        input.total = input.scheduled + input.automatic + input.hold + input.skinLeak + input.nozzleLeak + input.recovery + input.openOutflow\n',
 '        input.total = input.scheduled + input.automatic + input.hold + input.skinLeak + input.nozzleLeak + input.recovery\n'),
]
