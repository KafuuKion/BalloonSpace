"""Resolve frozen system-tmp receipt paths to exact canonical R34 payloads."""
from pathlib import Path
import json
H=Path(__file__).resolve().parent
def resolve(p):
    p=Path(p)
    mappings=json.loads((H/'RAW-PATH-MIGRATION.json').read_text())['mappings']
    if (H/'CONTINUATION-RAW-MIGRATION.json').exists():mappings+=json.loads((H/'CONTINUATION-RAW-MIGRATION.json').read_text())['mappings']
    for row in mappings:
        try:relative=p.relative_to(row['oldFrozenTmpRoot'])
        except ValueError:continue
        return Path(row['currentCanonicalRoot'])/relative
    return p
