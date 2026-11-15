#!/usr/bin/env python3
"""Fingerprint the same inputs used by scripts/build_app.sh, without building."""
import argparse,hashlib,json,pathlib
parser=argparse.ArgumentParser();parser.add_argument('root');parser.add_argument('--output',required=True);a=parser.parse_args()
r=pathlib.Path(a.root).resolve()
names=['Package.swift','packaging/Info.plist','packaging/SVGNext-Info.plist','packaging/liquid/build-profile.json','scripts/build_app.sh','scripts/package_resources.sh','Package.resolved','Resources/AppIcon.icns']
paths={r/n for n in names}
for name in ['Sources','Resources/meshes','Resources/MenuBar','Resources/NC7','Resources/R141Owned']:
    d=r/name
    if d.is_dir():paths.update(p for p in d.rglob('*') if p.is_file())
rows=[]
for p in sorted(paths,key=lambda p:str(p).encode()):
    if not p.is_file() or p.is_symlink():continue
    rows.append({'path':str(p.relative_to(r)),'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
blob=''.join(x['path']+'\t'+x['sha256']+'\n' for x in rows).encode()
report={'root':str(r),'release_inputs_sha256':hashlib.sha256(blob).hexdigest(),'files':rows}
pathlib.Path(a.output).write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'files':len(rows),'release_inputs_sha256':report['release_inputs_sha256']}))
