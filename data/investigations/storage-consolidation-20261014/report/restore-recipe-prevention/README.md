# Archive restore recipe syntax guard — 2026-10-14

`storage_check.py` now parses only directly scoped archive restore helpers (`restore*.py` / `preserve*.py` at topic root) and Python recipes explicitly linked by a current topic README from `recovery-recipes/`. It uses secure bounded regular-file reads and `ast.parse`; it does not execute recipes or inspect archive bodies. File, byte, and directory-entry ceilings make incomplete scans fail closed.

The full read-only checker run parsed 132 scoped helpers with zero syntax errors and a complete scan. The overall checker reported unrelated project-wide findings, recorded as codes in [the focused checker JSON](storage-check-recipes.json). Regression coverage includes the indentation-error shape, a valid linked recipe, symlink refusal, and budget exhaustion.

- `test-storage-check.log`: 41 tests passed (39 existing plus 2 new).
- `test-storage-preflight.log`: 38 tests passed.
- No files were staged or committed.
