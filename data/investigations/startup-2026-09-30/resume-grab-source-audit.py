from pathlib import Path
import json
import subprocess
from datetime import datetime, timezone
root = Path.cwd()
source = root / 'Sources/BalloonWorld2/World.swift'
current = source.read_bytes()
start = current.index(b'    /// Temporary grab-layer promotion keeps existing retreat causes, including queued zero-time commands.\n')
end = current.index(b'    /// Removal command (1.x `isRemoving`)', start)
base = subprocess.check_output(['git', 'show', 'e23b6e9:Sources/BalloonWorld2/World.swift'])
prototype = root / 'data/investigations/rehaul-2026-09/behavior-prototype'
mirrors = []
for path in sorted(prototype.glob('*.swift')):
    production = root / 'Sources/BalloonWorld2' / path.name
    if production.exists():
        mirrors.append({'name': path.name, 'production_matches_prototype': production.read_bytes() == path.read_bytes(), 'production_matches_e23b6e9': production.read_bytes() == subprocess.check_output(['git', 'show', f'e23b6e9:Sources/BalloonWorld2/{path.name}'])})
result = {'recordedUTC': datetime.now(timezone.utc).isoformat(), 'baseline': 'e23b6e9', 'worldOldContentExactlyPreservedAfterRemovingAddedMethod': current[:start] + current[end:] == base, 'worldAddedLines': current[start:end].count(b'\n'), 'mirrors': mirrors}
print(json.dumps(result, indent=2))
