#!/usr/bin/env python3
"""Create review-only batches from audited metadata; never execute them."""
import csv,json,pathlib,collections
p=pathlib.Path(__file__).resolve().parent;root=p.parents[2];main=str(root)
s=json.loads((p/'audit-summary.json').read_text());project=json.loads((p/'project-scan.json').read_text())['roots'][0]
g={x['path']:x for x in project['groups']}
locations=list(csv.DictReader((p/'location-inventory.csv').open()))
apps=list(csv.DictReader((p/'app-inventory.csv').open()))
keep_apps={main+'/build/BalloonSpace-1.2.2.app',main+'/build/BalloonSpace-1.3.0.app',
 '~/.gemini/antigravity/worktrees/BalloonSpace/external_audit_solutions/build/BalloonSpace-SVGNextCandidate-1.5.17.app'}
with (p/'app-decisions.csv').open('w') as f:
    w=csv.DictWriter(f,fieldnames=[*apps[0].keys(),'decision','reason']);w.writeheader()
    for a in apps:
        keep=a['path'] in keep_apps
        w.writerow(dict(a,decision='retain' if keep else 'retire_after_approval',reason='1.2.2对照/1.3.0正式交付/1.5.17最新候选' if keep else '已由当前候选/正式包替代，保留结论与源码定位后舍弃旧二进制'))
batches=[]
def add(batch,path,allocated,action,retain,loss):
    batches.append(dict(batch=batch,path=path,allocated_bytes=int(allocated),planned_action=action,retained_content=retain,discarded_content=loss))
add('A',main+'/data/build-cache',g['data/build-cache']['allocated_bytes'],'delete_stopped_cache_after_approval','构建脚本、profile、源身份、使用说明与ledger摘要','原编译中间值和缓存字节')
protected=sum(int(a['allocated_bytes']) for a in apps if a['path'] in keep_apps and a['path'].startswith(main+'/build/'))
add('B',main+'/build',g['build']['allocated_bytes']-protected,'delete_except_two_retained_apps','BalloonSpace-1.2.2.app、BalloonSpace-1.3.0.app；移入最新1.5.17候选','其他中间App、调试产物和旧候选二进制')
for rel in [x for x in g if x.startswith('data/worktrees/') and x.count('/')==2]:
    add('C',main+'/'+rel,g[rel]['allocated_bytes'],'extract_then_git_worktree_remove','有用dirty补丁、结论、仍有价值源码定位','重复检出、旧环境及无用中间值')
for loc in locations:
    if loc['category'] in ['codex_external_worktrees','gemini_worktree']:
        add('C',loc['path'],loc['allocated_bytes'],'extract_then_supported_worktree_retirement','有用源码差异、分支和结论；Gemini最新App及交付记录','重复检出、旧环境及无用中间值')
    elif loc['category']=='codex_carriers':
        add('D',loc['path'],loc['allocated_bytes'],'extract_then_retire_carrier_or_git_checkout','必要dirty增量、关键结果；有价值Git增量统一纳入主库','已弃用环境、载体副本、缓存及旧common object stores')
    elif loc['category'] in ['project_trash_batches','project_temporary_files']:
        add('F',loc['path'],loc['allocated_bytes'],'delete_exact_project_batch_after_approval','必要诊断摘要或现有已验证恢复来源','精确列明的本项目Trash批次/停止临时文件')
for rel in ['data/investigations','data/exports','data/archives','data/test-data','data/tmp','data/build-evidence','data/tests','data/source-candidates']:
    add('E',main+'/'+rel,g[rel]['allocated_bytes'],'select_useful_content_then_retire_obsolete_payloads','当前结论、必要源/差异、批准资产来源、少量必要输入；规划总保留1–2GiB','过时完整源快照、轨迹、旧App/模块、恢复测试副本和无价值carrier')
add('F',main+'/.git/cursor',g['.git/cursor']['allocated_bytes'],'delete_local_code_index_after_approval','源代码及Git历史','旧本地代码索引')
add('G',main+'/.git/objects',g['.git/objects']['allocated_bytes'],'targeted_history_rewrite_review','普通源码历史、当前分支/发布/必要输入、旧→新映射','批准清单内旧大数据及无用对象；此数为审计池大小而非回收承诺')
with (p/'review-batches.csv').open('w') as f:
    w=csv.DictWriter(f,fieldnames=list(batches[0]));w.writeheader();w.writerows(batches)
# Large-object candidates are metadata/path based proposals. Inferred names and
# unknown blobs stay explicit; no blanket prune or payload loss is authorized.
git=json.loads((p/'git-object-classification.json').read_text())
suffixes=('.zip','.xz','.gz','.bundle','.o','.a','.pcm','.swiftmodule','.swiftdoc','.npz','.csv','.bgra8')
candidates=[]
for item in git['large_blobs']:
    path=item.get('path') or ''
    if not path:continue
    code_cache=path.split('/')[0].startswith('.build')
    allowed_scope=path.startswith(('data/investigations/','data/exports/','handover/','__deprecated/'))
    if code_cache or (allowed_scope and (path.lower().endswith(suffixes) or '.dsym/' in path.lower())):
        candidates.append(item)
(p/'git-large-object-candidates.json').write_text(json.dumps({'status':'review_only','selection':'>=1MiB old archive/cache/trajectory payloads; ordinary Sources/Tests/Resources history excluded; inferred paths labelled',
 'objects':candidates,'count':len(candidates),'logical_bytes':sum(x['logical_bytes'] for x in candidates),'object_disk_bytes':sum(x['object_disk_bytes'] for x in candidates),
 'unmapped_retained_for_now':{'count':git['unmapped_count'],'object_disk_bytes':git['unmapped_disk_bytes']},
 'execution_gate':'用户批准具体批次后，先在隔离bare事务副本上形成旧→新映射及源守恒结果，再交付可执行变更；当前不改写。'},ensure_ascii=False,indent=2)+'\n')
by_batch=collections.Counter()
for x in batches:by_batch[x['batch']]+=x['allocated_bytes']
print(json.dumps({'review_root_count':len(batches),'batch_scope_bytes':dict(by_batch),'apps':len(apps),'apps_retained':len(keep_apps),'git_candidates':len(candidates),'git_candidate_object_disk_bytes':sum(x['object_disk_bytes'] for x in candidates)},ensure_ascii=False))
