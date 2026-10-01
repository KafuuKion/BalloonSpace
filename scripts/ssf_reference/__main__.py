"""Safe explicit-input CLI. Run from repository root with python -m scripts.ssf_reference."""
import argparse
import hashlib
import json
import os
from pathlib import Path
from .api import generate_round, encode_json


def main():
    parser = argparse.ArgumentParser(description='Frozen round static reference only; requires a new output directory')
    for name in ('source_mesh', 'source_sidecar', 'round_final_reference_mesh', 'round_final_sidecar',
                 'q67_reference_mesh', 'q67_reference_sidecar'):
        parser.add_argument('--' + name.replace('_', '-'), type=Path, required=True)
    parser.add_argument('--output-directory', type=Path, required=True)
    args = parser.parse_args()
    target = args.output_directory.expanduser().absolute()
    # Resolve caller paths; reserve a brand-new directory exclusively. Never overwrite.
    inputs = {name: path.resolve(strict=True).read_bytes() for name, path in vars(args).items()
              if name != 'output_directory'}
    target.parent.resolve(strict=True)
    if target.exists() or target.is_symlink():
        raise FileExistsError('output directory must be new: ' + str(target))
    target.mkdir(exist_ok=False)
    # Keep failed attempts and partial outputs for review, including numerical errors.
    try:
        result = generate_round(**inputs)
        files = {'round.balloonmesh': result['mesh'], 'round.ssf.json': result['sidecar'],
                 'static-report.json': encode_json(result['report']),
                 'generation-manifest.json': encode_json({
                     'schema': 1, 'inputSHA256': result['inputSHA256'],
                     'sidecarProvenance': result['sidecarProvenance'],
                     'outputSHA256': {'round.balloonmesh': hashlib.sha256(result['mesh']).hexdigest(),
                                      'round.ssf.json': hashlib.sha256(result['sidecar']).hexdigest()},
                 })}
        for name, raw in files.items():
            with (target / name).open('xb') as handle:
                handle.write(raw)
            if (target / name).read_bytes() != raw:
                raise IOError('output readback mismatch: ' + name)
        passed = result['report']['v32Report']['passedAllWithC2']
        print(json.dumps({'outputDirectory': str(target), 'v32PassedAllWithC2': passed,
                          'originalV3Failed': result['report']['originalV3Report']['failed']}))
        return 0 if passed else 2
    except Exception as exc:
        with (target / 'failure.json').open('xb') as handle:
            handle.write(encode_json({'errorType': type(exc).__name__, 'message': str(exc)}))
        raise


if __name__ == '__main__':
    raise SystemExit(main())
