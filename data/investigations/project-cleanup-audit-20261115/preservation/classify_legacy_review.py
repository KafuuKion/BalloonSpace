#!/usr/bin/env python3
"""Classify the previous unselected path/OID list using bytes; no Git writes."""
import collections,hashlib,json,os,pathlib,subprocess
P=pathlib.Path(__file__).resolve().parent; L=P/'legacy-git'; ROOT=P.parents[3]
STORES={'candidate':'~/Documents/Codex/2026-10-03/task/recovered-native/candidate/.git','readback':'~/Documents/Codex/2026-10-03/task/recovered-native/bundle-readback.git'}
env=dict(os.environ,GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1');items={}
for line in (L/'review-paths.jsonl').open():
 r=json.loads(line);items[(r['path'],r['oid'])]=r
children={n:subprocess.Popen(['/usr/bin/git','--git-dir='+p,'cat-file','--batch'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,env=env) for n,p in STORES.items()}
def read(r):
 c=children[r['store']];c.stdin.write((r['oid']+'\n').encode());c.stdin.flush();h=c.stdout.readline().decode().split()
 if len(h)!=3:raise RuntimeError(h)
 b=c.stdout.read(int(h[2]));assert c.stdout.read(1)==b'\n';return b
records=[];counts=collections.Counter();summary_root=L/'event-summaries';summary_root.mkdir(exist_ok=True)
for idx,r in enumerate(items.values(),1):
 p=r['path'];low=p.lower();ext=pathlib.PurePosixPath(low).suffix;b=read(r);sha=hashlib.sha256(b).hexdigest();result='';reason='';extra={}
 if ext in ('.icns','.psd'):
  target=ROOT/p
  same=target.is_file() and hashlib.sha256(target.read_bytes()).hexdigest()==sha
  if same:result='reference_main_art';reason='主树同路径SHA256一致，保留该受保护艺术源';extra['main_path']=str(target)
  else:result='preserve_body';reason='艺术源在主树未核到同内容，保留精确内容'
 elif ext=='.ndjson':
  lines=b.splitlines();parsed=[]
  for line in lines:
   try:parsed.append(json.loads(line))
   except (ValueError,UnicodeDecodeError):pass
  if len(b)<=128*1024:
   result='preserve_body';reason='小型事件或条件序列，保留精确原文'
  elif parsed:
   chosen=[]
   for i,row in enumerate(parsed):
    if not isinstance(row,dict):continue
    event=str(row.get('event',row.get('type',''))).lower()
    if i<3 or any(w in event for w in ('start','command','input','birth','setting','config','summary','finish','failure','error','reject')):
     if len(json.dumps(row,ensure_ascii=True))<=16384 and len(chosen)<97:chosen.append({'line':i+1,'value':row})
   for i in range(max(0,len(parsed)-3),len(parsed)):
    row=parsed[i]
    if isinstance(row,dict) and len(json.dumps(row,ensure_ascii=True))<=16384 and not any(x['line']==i+1 for x in chosen):chosen.append({'line':i+1,'value':row})
   value={'source_path':p,'git_blob':r['oid'],'source_sha256':sha,'record_count':len(lines),'parsed_count':len(parsed),'selection':'首尾与命令、配置、失败及结束等记录，最多100条','records':chosen}
   (summary_root/(r['oid']+'.json')).write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n')
   result='event_summary';reason='较大事件/数值序列，保留条件和结果摘要及源身份';extra['summary']='event-summaries/'+r['oid']+'.json'
  else:result='unknown_preserve_body';reason='无法解析的事件文件，暂保精确原文'
 elif b.startswith((b'\xcf\xfa\xed\xfe',b'\xfe\xed\xfa\xcf',b'\xca\xfe\xba\xbe',b'\x7fELF',b'\x89PNG\r\n\x1a\n')):
  result='binary_output';reason='按文件magic识别的编译产物或图像输出'
 elif b.startswith((b'PK\x03\x04',b'\x1f\x8b',b'\xfd7zXZ')):
  result='unknown_preserve_body';reason='压缩格式未按内容确认用途，保留精确原文'
 elif b.startswith(b'bplist00') or b.lstrip().startswith((b'{',b'[')):
  try:
   if b.startswith(b'bplist00'):
    import plistlib;plistlib.loads(b)
   else:json.loads(b)
   result='preserve_body';reason='已解析的小型JSON或二进制plist输入/配置'
  except Exception:result='unknown_preserve_body';reason='疑似结构化配置未解析，保留精确原文'
 elif len(b)<=2*1024*1024:
  try:
   b.decode('utf-8');result='preserve_body';reason='小文本、代码、输入、路径或校验记录，保留精确原文'
  except UnicodeDecodeError:result='unknown_preserve_body';reason='未识别的小型二进制，保留精确原文'
 else:result='unknown_preserve_body';reason='用途未明，保留精确原文'
 records.append({'path':p,'oid':r['oid'],'store':r['store'],'bytes':len(b),'sha256':sha,'decision':result,'reason':reason,**extra});counts[result]+=1
 if idx%200==0:print('classified',idx,'/',len(items),flush=True)
for c in children.values():c.stdin.close();c.stdout.close();assert c.wait()==0
out={'unique_path_oid_count':len(records),'decision_counts':dict(counts),'decisions':records,'note':'event_summary保留条件及结果代表记录；未知项先保原body。重新执行exporter将preserve_body和unknown_preserve_body纳入snapshot。'}
(P/'legacy-review-decisions.json').write_text(json.dumps(out,ensure_ascii=False,indent=2)+'\n');print(dict(counts),flush=True)
