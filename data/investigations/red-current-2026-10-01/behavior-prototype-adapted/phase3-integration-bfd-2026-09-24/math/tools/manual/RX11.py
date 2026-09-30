# RX11 (integration): the unified ledger input leaves out admissionEnergy. P3-H rewrote the first line of `ledgerInput` as
# `let input = ...`; the changed lines are those of the ACD diff with that prefix.
FILE = 'World.swift'
REPLACEMENTS = [('        let input = externalWork + frictionInputWork + resampleEnergy + admissionEnergy + releaseEnergy + separationAdmission + separationRelease\n',
 '        let input = externalWork + frictionInputWork + resampleEnergy + releaseEnergy + separationAdmission + separationRelease\n')]
