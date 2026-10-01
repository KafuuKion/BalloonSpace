from pathlib import Path
from datetime import datetime, timezone
import json, re, hashlib, plistlib
HERE=Path(__file__).resolve().parent; ROOT=HERE.parents[1]
records=re.split(r'(?m)^bundle id:',(HERE/'readonly-launchservices-owned-records.txt').read_text())[1:]
summary=[]
for body in records:
    fields={}
    for key in ['path','name','identifier','version','displayVersion','bundle flags','reg date']:
        match=re.search(r'^'+re.escape(key)+r':\s*(.*)$',body,re.M)
        fields[key]=match.group(1) if match else None
    path=re.sub(r' \(0x[0-9a-f]+\)$','',fields['path'])
    fields['path']=path; fields['path_exists_at_review']=Path(path).exists()
    summary.append(fields)
(HERE/'readonly-launchservices-owned-summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n')
source_ranges={
 'Sources/BalloonSpace/main.swift':[(1,13)],
 'Sources/BalloonSpace/AppDelegate.swift':[(2470,2495),(2855,2910)],
 'Sources/BalloonSpace/IPCServer.swift':[(10,42)],
 'scripts/build_app.sh':[(5,31),(72,105)],
 'scripts/run_app.sh':[(1,19)],
 'packaging/Info.plist':[(1,40)],
}
manifest=[]
out=HERE/'readonly-identity-code-evidence';out.mkdir(exist_ok=True)
for rel,ranges in source_ranges.items():
    path=ROOT/rel; raw=path.read_bytes(); lines=raw.decode().splitlines()
    excerpts=[]
    for start,end in ranges:
        excerpts.append(f'{rel}:{start}-{min(end,len(lines))}')
        excerpts.extend(f'{i}: {lines[i-1]}' for i in range(start,min(end,len(lines))+1))
    dest=out/(rel.replace('/','__')+'.txt');dest.write_text('\n'.join(excerpts)+'\n')
    manifest.append({'source':rel,'sha256':hashlib.sha256(raw).hexdigest(),'ranges':ranges,'evidence':str(dest.relative_to(HERE))})
(HERE/'readonly-identity-code-manifest.json').write_text(json.dumps({'captured_at_utc':datetime.now(timezone.utc).isoformat(),'source_changed':False,'files':manifest},ensure_ascii=False,indent=2)+'\n')
print('Captured',len(summary),'owned LS records and',len(manifest),'source excerpts without edits.')
