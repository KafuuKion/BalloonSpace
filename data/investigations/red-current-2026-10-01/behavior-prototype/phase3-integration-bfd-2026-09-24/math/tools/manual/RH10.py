# RH10 (P3-H): the separation drive's work is not booked in the ledger input. Named C15.
FILE = 'World.swift'
REPLACEMENTS = [
('        return separationDrives > 0 ? input + separationDriveWork : input\n',
 '        return input\n'),
]
