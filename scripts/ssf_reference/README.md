# Frozen round static reference

This package reproduces the existing hole-free round-final research asset from six explicitly supplied, SHA-bound reference inputs. It preserves the complete original v3 report separately from the v3.2 report. It does not import arbitrary SVG, generate a new SSF sidecar, certify local-fill physics, register shapes, or modify the app.

The original nine modules and reference bytes are frozen under data/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/. Original-versus-port hashes and the exact patch are under port-review/. Root executed the positive reconstruction, ten original round certification red controls, nine input refusals and output overwrite protection. Generated mesh bytes match the frozen reference exactly; see results.md and validation-run-v1 in that same data directory.

Run from the repository root with a Python environment containing numpy, scipy and shapely. The recorded environment was Python3.14.6, numpy2.5.1, scipy1.18.1 and shapely2.1.2. Do not invoke the frozen historical mains. The controlled CLI requires all six input paths and a brand-new output directory whose parent exists:

```bash
python3 -m scripts.ssf_reference --source-mesh PATH --source-sidecar PATH --round-final-reference-mesh PATH --round-final-sidecar PATH --q67-reference-mesh PATH --q67-reference-sidecar PATH --output-directory NEW_DIRECTORY
```

Use generate_round and certify_round from scripts.ssf_reference.api for bytes-only calls. The SSF sidecar is copied unchanged from the caller-supplied frozen reference and marked reference-copy. Certification uses process isolation because an inherited bbox branch temporarily changes a module global. Existing outputs and failed attempts are preserved.
