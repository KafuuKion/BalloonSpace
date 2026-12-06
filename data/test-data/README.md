# Test output lifecycle

Run from the project root. Ordinary test data defaults to tmp:

```sh
python3 scripts/dev/test_output_paths.py path my-task --create
# <system temporary directory>/balloonspace-test-data/my-task
python3 scripts/dev/test_output_paths.py path my-task --value high --create
# data/test-data/untracked/my-task
```

Both tmp and untracked outputs are high-priority cleanup. Protect work still needed by an active task until it is recoverable. These helpers are for test outputs; unique checkpoints, source, approved assets and necessary recovery inputs keep their existing durable canonical topic and must not silently become tmp data.

Only after writing into the ignored project directory and confirming extremely high value, promote it with its source, reason and per-file SHA/size record:

```sh
python3 scripts/dev/test_output_paths.py promote my-task data/test-data/untracked/my-task \
  --very-high-value --reason "Concrete reason this evidence merits version history"
```

Promotion moves the completed directory to `data/test-data/tracked/my-task` without replacing an existing destination. It rejects tmp-to-tracked promotion and symlinked payloads. `PROMOTION.json` records provenance; the helper does not stage or commit anything. Partial failures preserve visible payloads for recovery.

The staged-data guard rejects forced staging of tmp/untracked outputs and validates promoted payloads against their staged manifest:

```sh
python3 scripts/dev/check_test_data_tracking.py
python3 scripts/dev/install_test_data_hook.py
```

The installer adds a local repository pre-commit hook without replacing an existing hook or changing global Git configuration. Each checkout installs it separately; until then the guard is not active. (2026-12-07: not installed in the `claude/2d-continuation` checkout.) Ignore rules do **not** remove already tracked historical data. This change performs no bulk migration or history rewrite. Later cleanup of superseded data keeps useful conclusions and data descriptions and follows the specific safe or irreversible batch authorization.

Prefer Luna/Terra for routine local summaries, indexing and cleanup; reserve 6.1 Sol for clearly high-difficulty work.
