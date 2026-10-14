#!/usr/bin/env python3
"""Preserve original README bytes, then add narrowly pinned standalone metadata controls."""
import argparse, ast, hashlib, json, os, time
from pathlib import Path

BASE = Path('~/Documents/Dev/BalloonSpace')
REPORT = Path(__file__).resolve().parent
ledger = json.loads((REPORT.parent/'archive-restore-syntax-review/repair-record.json').read_text())
template = (REPORT/'ownership-template.py').read_text()
def sha(raw): return hashlib.sha256(raw).hexdigest()
(REPORT/'readme-preimages').mkdir(exist_ok=True)
parser = argparse.ArgumentParser()
parser.add_argument('--label', action='append')
args = parser.parse_args()
record = REPORT/'recipe-repair.json'
rows = json.loads(record.read_text())['files'] if record.exists() else []
existing = {Path(r['packet']).name:r for r in rows}
for entry in ledger['files'] + [{'path':'data/archives/deflated-idle-vertex-evidence-20261014/restore_xattrs.py'}] + [{'path':row['packet']+'/restore_xattrs.py'} for row in json.loads((REPORT/'legacy-generic-recipe-census.json').read_text())['remaining']]:
    packet = (BASE/entry['path']).parent
    if args.label and packet.name not in args.label: continue
    if packet.name in existing:
        old = existing[packet.name]
        prior_readme = (packet/'README.md').read_bytes()
        assert sha(prior_readme) == old['current_readme_sha256']
        companion_path = packet/'restore_ownership.py'
        prior_companion = companion_path.read_bytes()
        assert sha(prior_companion) == old['ownership_companion_sha256']
        updated = template.replace('__MANIFEST_SHA256__', old['immutable_source_manifest_sha256']).encode()
        if updated != prior_companion:
            backups = REPORT/'ownership-v1-preimages'; backups.mkdir(exist_ok=True)
            back = backups/(packet.name+'.txt'); assert not back.exists(); back.write_bytes(prior_companion)
            readme_backups = REPORT/'readme-v1-preimages'; readme_backups.mkdir(exist_ok=True)
            readme_back = readme_backups/(packet.name+'.md'); assert not readme_back.exists(); readme_back.write_bytes(prior_readme)
            ast.parse(updated.decode(), filename=str(companion_path))
            companion_path.write_bytes(updated)
            revised_readme = prior_readme.decode().replace('rejects unexpected flags or incorrect group-0 inheritance','rejects incorrect group-0 inheritance').encode()
            (packet/'README.md').write_bytes(revised_readme)
            old.update(prior_companion_sha256=sha(prior_companion),prior_companion_preimage=str(back.relative_to(BASE)),prior_corrected_readme_sha256=sha(prior_readme),prior_corrected_readme_preimage=str(readme_back.relative_to(BASE)),ownership_companion_sha256=sha(updated),current_readme_sha256=sha(revised_readme),revision_reason='Remove zero-flags assertion outside immutable manifest promises; observe flags without modifying/normalizing them')
        continue
    before = (packet/'README.md').read_bytes()
    assert b'Current standalone recovery recipe' not in before, 'refuse duplicate repair'
    old_sha = sha(before)
    backup = REPORT/'readme-preimages'/(packet.name+'.md')
    if backup.exists(): assert backup.read_bytes() == before
    else: backup.write_bytes(before)
    manifest_raw = (packet/'source-manifest.json').read_bytes()
    source = json.loads(manifest_raw)
    gids = sorted({r['gid'] for i in source['items'] for r in i['manifest']})
    uids = sorted({r['uid'] for i in source['items'] for r in i['manifest']})
    assert uids == [504] and set(gids) <= {0,20}
    control = template.replace('__MANIFEST_SHA256__', sha(manifest_raw))
    ast.parse(control, filename=str(packet/'restore_ownership.py'))
    if (packet/'restore_ownership.py').exists(): assert (packet/'restore_ownership.py').read_text() == control
    else: (packet/'restore_ownership.py').write_text(control)
    if 0 in gids:
        prep = ('This packet mixes source GIDs 0 and 20. Create a NEW child beneath the durable '
                '`data/archives/worktree-conservation-20261014/gid0-ownership-template/` parent (UID 504/GID 0), '
                'using an absolute path for `<empty-directory>`. The preparation command requires that parent’s '
                'GID 0 and the extracted GID-0 nodes must retain it. The metadata companion legally changes only '
                'the 37 GID-20 source nodes to group 20. It never attempts to recreate group 0 by privilege escalation. '
                'Do not extract beneath an arbitrary group-20 parent.\n\n')
    else:
        prep = ('Run as original source owner UID 504. Pass an absolute NEW child path for '
                '`<empty-directory>` beneath a parent owned by that user. The preparation command creates '
                'the empty destination with GID 20 (staff), so macOS tar’s unprivileged group inheritance '
                'matches the source. It refuses any existing destination.\n\n')
    header = '# '+packet.name+'\n\n'
    current = ('## Current standalone recovery recipe — 2026-10-14\n\n'
               'This supersedes the earlier generic extraction-only recipe below. A successful tar exit '
               'does not establish owner/group conservation on macOS. These commands preserve the immutable '
               'archive and source manifest, extract into a new image, restore every stored opaque attribute, '
               'and apply/check source UID/GID, mode and exact nanosecond mtime.\n\n'+prep+
               'From this packet directory:\n\n```bash\n'
               'shasum -a 256 -c SHA256SUMS\n'
               'xz -t '+packet.name+'.tar.xz\n'
               'python3 restore_ownership.py --prepare <empty-directory>\n'
               'tar -xJpf '+packet.name+'.tar.xz -C <empty-directory>\n'
               +('python3 restore_xattrs.py <empty-directory>\n' if (packet/'restore_xattrs.py').exists() else '')+
               'python3 restore_ownership.py <empty-directory>\n```\n\n'
               'The metadata companion pins this packet’s immutable source-manifest SHA-256, checks the '
               'complete declared path/type/link inventory and original UID before mutation, walks without '
               'following symbolic links, and rejects unexpected flags or incorrect group-0 inheritance. '
               'Afterward verify all file-body hashes and literal link targets against source-manifest.json. '
               'External symbolic-link targets are not included merely because the literal link is preserved. '
               'Never execute restored products during verification. ACLs and undocumented source flags/birth '
               'times are outside this packet’s declared conservation scope.\n\n'
               'The original README byte preimage, SHA and actual old/new standalone-command receipts are '
               'indexed in [standalone restore acceptance](../../investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/README.md). '
               'The immutable archive/source-manifest/verification receipts are unchanged.\n\n'
               '## Earlier recipe and provenance — superseded for invocation\n\n')
    historical = before.decode()
    if historical.startswith(header): historical = historical[len(header):]
    after = (header+current+historical).encode()
    assert sha((packet/'README.md').read_bytes()) == old_sha
    (packet/'README.md').write_bytes(after)
    rows.append({'packet':str(packet.relative_to(BASE)), 'original_readme_sha256':old_sha,
                 'original_readme_preimage':str(backup.relative_to(BASE)), 'current_readme_sha256':sha(after),
                 'ownership_companion_sha256':sha(control.encode()), 'immutable_source_manifest_sha256':sha(manifest_raw),
                 'source_uids':uids, 'source_gids':gids, 'required_prepared_destination_gid':0 if 0 in gids else 20})
out={'schema':1,'installed_at':time.time(),'packets':len(rows),'ownership_template_sha256':sha(template.encode()),'files':rows,
     'scope':'README supersession and new manifest-pinned ownership/mode/ns-mtime companion only; no carriers or immutable verification changed'}
(REPORT/'recipe-repair.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps({'installed':len(rows),'group0_packets':sum(0 in r['source_gids'] for r in rows)}))
