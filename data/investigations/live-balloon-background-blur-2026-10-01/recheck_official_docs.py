"""Read Apple Markdown with macOS curl and normal certificate verification."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import subprocess,json,hashlib
from datetime import datetime,timezone
HERE=Path(__file__).resolve().parent/'official-recheck-2026-10-01'
assert not HERE.exists();HERE.mkdir()
pages={'behind-window':'appkit/nsvisualeffectview/blendingmode-swift.enum/behindwindow','visual-effect-view':'appkit/nsvisualeffectview','mask-image':'appkit/nsvisualeffectview/maskimage','background-filters':'quartzcore/calayer/backgroundfilters','screen-capture':'screencapturekit/capturing-screen-content-in-macos','glass-effect-view':'appkit/nsglasseffectview'}
def fetch(item):
    name,path=item;url='https://developer.apple.com/documentation/'+path+'.md'
    r=subprocess.run(['/usr/bin/curl','--fail','--location','--silent','--show-error','--max-time','30',url],capture_output=True,timeout=40)
    record={'name':name,'url':url,'exit_code':r.returncode}
    if r.returncode:
        record['error']=r.stderr.decode('utf-8');return record
    r.stdout.decode('utf-8');(HERE/(name+'.md')).write_bytes(r.stdout)
    record.update(bytes=len(r.stdout),sha256=hashlib.sha256(r.stdout).hexdigest());return record
with ThreadPoolExecutor(max_workers=4) as executor:results=list(executor.map(fetch,pages.items()))
(HERE/'fetch.json').write_text(json.dumps({'fetched_at':datetime.now(timezone.utc).isoformat(),'documents':results},ensure_ascii=False,indent=2)+'\n')
print(json.dumps(results,ensure_ascii=False));assert all(r['exit_code']==0 for r in results)
