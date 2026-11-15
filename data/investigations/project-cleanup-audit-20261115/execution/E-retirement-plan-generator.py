import pathlib,json,collections,datetime,os
ROOT=pathlib.Path('~/Documents/Dev/BalloonSpace');T=ROOT/'data/investigations/project-cleanup-audit-20261115';P=T/'preservation'; out=T/'execution/E-retirement-plan.json'
e=['data/investigations/','data/exports/','data/archives/','data/test-data/','data/tmp/','data/build-evidence/','data/tests/','data/source-candidates/']; protected=('data/investigations/project-cleanup-audit-20261115/','data/investigations/external-audit-20261114/solution-a/')
runs=sorted((P/'runs').glob('*/collection-summary.json')) if (P/'runs').exists() else []
run=runs[-1].parent if runs else None
if run:
 summary=json.loads((run/'collection-summary.json').read_text()); counters=summary.get('counters',{})
 if not counters.get('finished_at'):raise SystemExit('source collection not finished')
else:
 run=P/'runs/__not_collected__';counters={}
prog=json.loads((P/'archive-sources/progress.json').read_text()); ap=json.loads((P/'archive-sources/plan.json').read_text());
if prog['carriers']!=len(ap['carriers']):raise SystemExit('archive collection not finished')
def lines(p):
 if not p.exists():return
 with p.open() as f:
  for x in f:
   if x.strip():yield json.loads(x)
source={}
for n in ('source-manifest.jsonl','document-manifest.jsonl','config-manifest.jsonl'):
 for r in lines(run/n):source[r['source_path']]=r
extra_ver=P/'E-extra-source/verification.json'
if extra_ver.exists() and json.loads(extra_ver.read_text()).get('verified_all_sha256') is True:
 for m in lines(P/'E-extra-source/members.jsonl'):
  m['actual_identity']={**m['original_metadata'],'size':m['size']};m['_index']='preservation/E-extra-source/members.jsonl';source[m['source_path']]=m
unknown={}
for n in ('unknown-configs.jsonl','unknown-archives.jsonl','collection-errors.jsonl','changed-since-scan.jsonl'):
 for r in lines(run/n):unknown[r['path']]=n+': '+str(r.get('reason',r.get('error','未完成核对')))
summaries={r['source_path']:r for r in lines(run/'condition-summaries.jsonl')}
remaining={}
rv=P/'remaining-inputs/verification.json'
if rv.exists() and json.loads(rv.read_text()).get('body_readback_verified') is True:
 for r in lines(P/'remaining-inputs/members.jsonl'):remaining[r['source_path']]=r
for path in set(source)|set(remaining):
 if unknown.get(path,'').startswith('unknown-configs.jsonl'):unknown.pop(path,None)
carriers={r['path']:r for r in lines(P/'archive-sources/carriers.jsonl')}
# Carrier extraction supersedes “no adjacent manifest” when successful; actual errors remain protected.
for p,c in carriers.items():
 if c['status']=='ok' and unknown.get(p,'').startswith('unknown-archives.jsonl'):unknown.pop(p,None)
if counters.get('errors',0):print('collector errors',counters['errors'])
code={'.swift','.swiftfrag','.swiftfragment','.inc','.py','.sh','.bash','.c','.cc','.cpp','.h','.hpp','.metal','.m','.mm','.rs','.js','.ts','.tsx','.go','.java','.kt','.patch','.diff','.sql'}
bin_ext={'.o','.a','.dylib','.so','.pcm','.swiftmodule','.swiftdoc','.swiftsourceinfo','.dia','.d','.profraw','.pyc','.bc','.metallib','.air','.exe','.class'}
log_ext={'.log','.stderr','.stdout','.out','.time','.trace','.profraw'}
report_ext={'.md','.markdown','.rst','.pdf','.docx','.html'}
art_ext={'.svg','.psd','.ai','.sketch','.icns'}
archives=('.tar.xz','.tar.gz','.tgz','.tar','.zip')
asset_names=('assets/','artwork/','art-source/','source-art/','approved','approval','reference-art','original-art','illustration')
input_names=('fixture','initial','input','seed','profile','setting','parameter','config','reference','recipe','checkpoint','baseline','obstacle','snapshot','birth','geometry','mesh')
generated=('derivedsources','deriveddata','generatedsources','discoveredtests','module-cache','modulecache','swiftpm','build-cache','build.db','.build/','/build/','/builds/','/node_modules/','/vendor/')
raw_names=('trajectory','frames/','frame-array','trace','/raw/','/logs/','runtime.stdout','/renders/','/images/','/screenshots/','/captures/')
cache_names=('cli-cache','module-cache','build-cache','nested-build-evidence')
move=[];hold=[];stats=collections.defaultdict(lambda:collections.Counter()); seen=set(); retained=collections.Counter(); changed=0
for line in (T/'project-scan.ndjson').open():
 r=json.loads(line);rel=r.get('path','')
 if r.get('kind')!='file' or not rel.startswith(tuple(e)) or rel.startswith(protected):continue
 absname=str(ROOT/rel)
 if absname in seen:continue
 seen.add(absname);size=r['logical_bytes'];allocated=r['allocated_bytes'];low=rel.lower();ext=pathlib.PurePosixPath(low).suffix;base=pathlib.PurePosixPath(low).name; group='/'.join(rel.split('/')[:2]);reason=None; block=None;ref=None
 # current source indices and output identity are stronger than old scan.
 if low.endswith(archives) and any(t in low for t in cache_names):
  reason='已明确分类的旧编译或模块缓存归档'
 elif low.endswith('.gz') and not low.endswith(archives) and (any(t in low for t in ('/logs/','stdout.raw','stderr.raw','.rec.jsonl.gz','.log.gz','.stderr.gz','.stdout.gz','.build__','build-off__','build-on__','build-legacy__','build-material__','release.yaml.gz','description.json.gz','file-manifest','-entries.jsonl.gz','-times.jsonl.gz','-postmove-entries','source-and-image-after.json.gz','source-before.json.gz','image-before.json.gz','protected-after.json.gz','protected-before.json.gz','construction.jsonl.gz','bundle-pool-materialization','loose-object-files','deprecated-safety-root-20261014','cache-candidate-members')) or low.endswith('derivedsources__resource_bundle_accessor.swift.gz')):
  reason='历史压缩日志、结果序列或生成构建副本'
 elif absname in unknown and not (low.endswith(archives) and absname in carriers and carriers[absname]['status']=='ok'):
  block=unknown[absname]
 elif low.endswith(archives):
  c=carriers.get(absname)
  if c and c['status']!='ok':block='归档读取失败：'+str(c.get('error','unknown'))
  elif any(x in low for x in ('git-history','git-history','git-bundle','git-objects','git-object','git-maintenance','worktree-conservation','recovery-git')) and not any(x in low for x in cache_names):block='可能含Git历史，须核对历史保全后再处理'
  elif c and c['status']=='ok':reason='归档直接源码、输入与报告成员已按清单提取；嵌套载荷需结合最终保全门';ref='preservation/archive-sources/carriers.jsonl'
  elif any(x in low for x in cache_names):reason='编译、对象或模块缓存归档，非必要实验输入'
  else:block='未见成功提取回执，可能含唯一源码或条件'
 elif ext in report_ext or ext in art_ext or any(x in low for x in asset_names):retained['报告及艺术源']+=1
 elif absname in remaining and ext not in code:
  m=remaining[absname];ident=m.get('original_metadata',{})
  if m.get('size')==size and ident.get('device')==r['device'] and ident.get('inode')==r['inode'] and ident.get('mtime_ns')==r['mtime_ns']:
   reason='小型配置、初态或输入已在内容池精确保全';ref={'source_index':'preservation/remaining-inputs/members.jsonl','sha256':m.get('sha256'),'pool_path':m.get('pool_path'),'packed_pool':'preservation/remaining-inputs/pool.tar.xz'}
  else:block='已收输入映射与扫描身份不一致'
 elif ext in code or base in ('package.swift','package.resolved','makefile','dockerfile','.gitignore'):
  if any(x in low for x in generated):reason='生成的源码或构建副本'
  elif absname in source:
   m=source[absname];ident=m.get('actual_identity') or m.get('scan_identity') or {}
   if ident.get('size',m.get('size'))==size and ident.get('mtime_ns',r['mtime_ns'])==r['mtime_ns']:
    reason='源码或补丁已在内容池中建立映射';ref={'source_index':m.get('_index','preservation/runs/'+run.name+'/source-manifest.jsonl'),'sha256':m.get('sha256'),'pool_path':m.get('pool_path'),'packed_pool':'pool.tar.xz（与pool同级，需先核对应载体验证）'}
   else:block='源码映射与扫描身份不一致'
  else:block='源码未见精确保全映射'
 elif ext in bin_ext or any(x in low for x in generated):reason='编译对象、模块或生成缓存'
 elif '.app/contents/' in low or '/.tmp-native/temporarydirectory.' in low or base=='.keep-directory':reason='旧应用包、临时构建目录的生成物'
 elif ext.lower() in ('.exit','.pid','.bgra8','.mask-r8','.u32','.raw','.swiftfilelist','.ips','.rgba16f','.r8','.timestamp','.size'):reason='历史运行状态、构建清单或图像原始输出'
 elif ext in ('.sha256','.defines','.sources','.modulemap','.pyi','.orig','.before') or base=='sha256sums':retained['源码副本、配置及校验记录']+=1
 elif ext in log_ext:reason='历史运行日志全文；结论与条件由现有报告、专题索引承接'
 elif ext in ('.png','.jpg','.jpeg','.gif','.mp4','.mov','.tiff'):
  if any(x in low for x in input_names) and not any(x in low for x in raw_names):retained['可能的输入图像']+=1
  else:reason='历史输出图像、帧或视频；保留已有结论及资产源'
 elif ext in ('.csv','.tsv','.jsonl','.ndjson'):
  if absname in summaries:reason='原始轨迹或序列；已提取条件摘要';ref='preservation/runs/'+run.name+'/condition-summaries.jsonl'
  elif any(x in low for x in raw_names) and not any(x in low for x in input_names):reason='历史原始轨迹、日志或帧数组；报告保留'
  else:retained['潜在输入数据与结果摘要']+=1
 elif ext=='.gz':
  if any(x in low for x in ('cache','raw','trace','.log','stdout','stderr','frames','capture','.metrics.jsonl.gz','.build__','build-off__','build-on__','release.yaml.gz','description.json.gz')):reason='压缩历史日志、raw或缓存'
  else:block='单文件压缩载荷用途未明确'
 elif ext in ('.json','.yaml','.yml','.toml','.xml','.plist','.npz','.npy','.balloonmesh','.bytes'):
  if absname in summaries:reason='已提炼条件的历史原始数组';ref='preservation/runs/'+run.name+'/condition-summaries.jsonl'
  else:retained['配置、fixture及条件输入']+=1
 elif ext in ('.bin','.dat','.blob'):
  if any(x in low for x in input_names):retained['可能的二进制初态或输入']+=1
  elif any(x in low for x in ('raw','trace','cache','output','runtime','/logs/','render','generated','/objects/','stdout','stderr','trajectory')):reason='生成的二进制、日志或缓存'
  else:block='未知二进制，可能是唯一初态或输入'
 elif base=='.ds_store' or ext in ('.tmp','.lock'):reason='临时文件或系统生成元数据'
 elif ext=='.txt':retained['文本说明或结果']+=1
 else:
  if any(x in low for x in ('/raw/','/logs/','stdout','stderr','/cache/','/build/')):reason='历史原始输出或缓存'
  elif ext=='':
   try:
    with open(absname,'rb') as f:magic=f.read(4)
    if magic in (b'\xcf\xfa\xed\xfe',b'\xfe\xed\xfa\xcf',b'\xca\xfe\xba\xbe',b'\x7fELF'):reason='由文件magic识别的旧构建可执行物'
    else:block='用途未明确，保留原件待审'
   except OSError:block='用途未明确，保留原件待审'
  else:block='用途未明确，保留原件待审'
 if reason:
  try:
   st=os.lstat(absname)
   if (st.st_dev,st.st_ino,st.st_size,st.st_mtime_ns)!=(r['device'],r['inode'],size,r['mtime_ns']):block='扫描后身份变化，须重新确认';reason=None;changed+=1
  except OSError as ex:block='当前路径不可读取：'+str(ex);reason=None;changed+=1
 if reason:
  row={'path':absname,'logical_bytes':size,'allocated_bytes':allocated,'device':r['device'],'inode':r['inode'],'mtime_ns':r['mtime_ns'],'mode':r['mode'],'reason':reason}
  if ref:row['preserved_reference']=ref
  move.append(row);stats[group]['files']+=1;stats[group]['logical_bytes']+=size;stats[group]['allocated_bytes_sum_not_unique']+=allocated
 elif block:
  hold.append({'path':absname,'logical_bytes':size,'allocated_bytes':allocated,'reason':block})
 else:stats[group]['retained_files']+=1;stats[group]['retained_logical_bytes']+=size
confirmed_retained=[{**r,'reason':'用户决定保留：旧Git整理保全、版本映射与value-subset来源材料'} for r in hold if r['reason']=='可能含Git历史，须核对历史保全后再处理']
hold=[r for r in hold if r['reason']!='可能含Git历史，须核对历史保全后再处理']
alloc_unique={}
for x in move:alloc_unique.setdefault((x['device'],x['inode']),x['allocated_bytes'])
obj={'generated_at':datetime.datetime.now().astimezone().isoformat(),'scope':'E八根；排除本审计专题和新solution-a','status':'proposed_partial_waiting_source_index' if not counters.get('finished_at') else 'proposed_only','source_scan':'project-scan.ndjson','source_run':str(run),'source_collection_finished_at':counters.get('finished_at'),'source_collection_errors':counters.get('errors'),'e_extra_source_verification':json.loads(extra_ver.read_text()) if extra_ver.exists() else None,'remaining_inputs_verification':json.loads(rv.read_text()) if rv.exists() else None,'archive_progress':prog,'archive_carrier_errors':[c for c in carriers.values() if c['status']!='ok'],'retirement_count':len(move),'retirement_logical_bytes_sum':sum(x['logical_bytes'] for x in move),'retirement_allocated_bytes_sum_not_unique':sum(x['allocated_bytes'] for x in move),'retirement_allocated_bytes_unique_inode_upper_bound':sum(alloc_unique.values()),'allocation_note':'unique inode仅去除硬链接重复，APFS共享、快照及其他链接未扣除；迁移同卷不释放物理空间','retained_category_counts':dict(retained),'groups':{k:dict(v) for k,v in stats.items()},'confirmed_retained':confirmed_retained,'confirmed_retained_logical_bytes':sum(r['logical_bytes'] for r in confirmed_retained),'unresolved_count':len(hold),'changed_since_scan_count':changed,'retirement_files':move,'unresolved':hold}
out.write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n');print(json.dumps({k:obj[k] for k in ('retirement_count','retirement_logical_bytes_sum','unresolved_count','changed_since_scan_count','source_collection_errors')},ensure_ascii=False))
