#!/usr/bin/env python3
"""Recompute a completed native cohort ABBA run from NDJSON; does not contact App/IPC."""
import csv
from datetime import datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import statistics

HERE=Path(__file__).resolve().parent
EVENTS=HERE/'events.ndjson'
SUMMARY=HERE/'analysis.json'
TABLE=HERE/'measurement-samples.tsv'
EXPECTED_ARMS=[('1-disabled',False),('2-enabled',True),('3-enabled',True),('4-disabled',False)]
ENV_KEY='BALLOON_WORLD2_COHORT_ASSEMBLY'
CADENCE_KEY='BALLOON_FRAME_CADENCE_DIAGNOSTICS'
VECLIB_KEY='VECLIB_MAXIMUM_THREADS'
EXPECTED_INPUTS={
 'world':{'bytes':2240,'sha256':'796e90e78701daddad9533c704ed1eab981fb18ac7db3d8c2808f23451891f51'},
 'settings':{'bytes':9742,'sha256':'ec65f86735e7d3109b353912f52193c84ce5383216bc9b84854ccab20f32a3c1'},
}
COUNTERS=['observedFrames','committedSegments','islandSolves','framesWithExactlyOneMaximumFinalAwakeIsland','framesWithMultipleMaximumFinalAwakeIslands']


def digest(data): return hashlib.sha256(data).hexdigest()
def summarize(values):
    vals=[float(x) for x in values if isinstance(x,(int,float)) and math.isfinite(float(x))]
    if not vals:return {'n':0,'mean':None,'median':None,'min':None,'max':None}
    return {'n':len(vals),'mean':statistics.mean(vals),'median':statistics.median(vals),'min':min(vals),'max':max(vals)}
def counter_delta(a,b): return {key:b[key]-a[key] for key in COUNTERS}
def compact(obj): return json.dumps(obj,ensure_ascii=False,separators=(',',':'),sort_keys=True)
def utc_epoch(seconds): return datetime.fromtimestamp(seconds,timezone.utc).isoformat()


def main():
    raw=EVENTS.read_bytes()
    events=[json.loads(line) for line in raw.decode('utf-8').splitlines() if line.strip()]
    if not events or any(not isinstance(e,dict) or 'event' not in e for e in events): raise ValueError('invalid NDJSON event stream')
    finished=[e for e in events if e['event']=='experiment.finished']
    experiment=[e for e in events if e['event']=='experiment']
    if len(finished)!=1 or finished[0].get('success') is not True: raise ValueError('run is incomplete or experiment.finished success is not true')
    if len(experiment)!=1: raise ValueError('expected exactly one experiment record')
    meta=experiment[0]
    if (meta.get('version'),str(meta.get('build')),meta.get('revision'))!=('2.1.0','4','8730537'):
        raise ValueError('unexpected package version/build/revision')
    if meta.get('arms')!=[0,1,1,0] or meta.get('order')!='ABBA-cohort-assembly': raise ValueError('unexpected ABBA design')
    finish_by_arm={e.get('arm'):e for e in events if e['event']=='arm.exit'}
    if set(finish_by_arm)!={name for name,_ in EXPECTED_ARMS} or any(e.get('returncode')!=0 for e in finish_by_arm.values()):
        raise ValueError('each of four owned processes must exit 0')
    launch_by_arm={e.get('arm'):e for e in events if e['event']=='arm.launch'}
    if set(launch_by_arm)!={name for name,_ in EXPECTED_ARMS}: raise ValueError('missing/duplicate arm launch')
    pids=[e.get('pid') for e in launch_by_arm.values()]
    if len(set(pids))!=4 or any(not isinstance(x,int) or x<=0 for x in pids): raise ValueError('owned PID list is invalid or reused')
    for (arm,enabled),launch in zip(EXPECTED_ARMS,[launch_by_arm[n] for n,_ in EXPECTED_ARMS],strict=True):
        env=launch.get('environmentWhitelist',{})
        if env.get(ENV_KEY)!=('1' if enabled else '0') or env.get(CADENCE_KEY)!='1' or env.get(VECLIB_KEY)!='1':
            raise ValueError(f'{arm}: requested environment differs from fixed design')
    backup=[e for e in events if e['event']=='backup.complete']
    if len(backup)!=1 or backup[0].get('inputs')!={k:v['sha256'] for k,v in EXPECTED_INPUTS.items()}:
        raise ValueError('backup input SHA guards differ from the fixed user-input baseline')
    originals=json.loads((HERE/'original-manifest.json').read_text())
    input_hashes={}
    for name,want in EXPECTED_INPUTS.items():
        for suffix in ('original.bytes','paired-input.bytes'):
            path=HERE/f'{name}.{suffix}'; data=path.read_bytes()
            if len(data)!=want['bytes'] or digest(data)!=want['sha256']: raise ValueError(f'{path.name}: frozen bytes fail size/SHA guard')
        record=originals[name]
        if not record.get('exists') or record.get('sha256')!=want['sha256']: raise ValueError(f'{name}: original manifest mismatch')
        input_hashes[name]=want
    restored=[e for e in events if e['event']=='original.restored']
    if len(restored)!=2 or {e['name']:e.get('sha256') for e in restored}!={k:v['sha256'] for k,v in EXPECTED_INPUTS.items()}:
        raise ValueError('final original.restored events do not confirm exact original hashes')
    file_after=[e for e in events if e['event']=='arm.file.after']
    if len(file_after)!=8: raise ValueError('expected one post-exit world/settings record per arm')
    for e in file_after:
        if e['name']=='settings' and e['sha256']!=EXPECTED_INPUTS['settings']['sha256']:
            raise ValueError(f"{e['arm']}: settings changed after app exit")
    arm_results={}; table=[]; pings_identity=None
    for arm,enabled in EXPECTED_ARMS:
        arm_events=[e for e in events if e.get('arm')==arm]
        samples=[e for e in arm_events if e['event']=='sample']
        startup=[s for s in samples if s.get('phase')=='startup']
        measured=[s for s in samples if s.get('phase')=='measurement']
        if len(startup)<2 or len(measured)!=12: raise ValueError(f'{arm}: requires two startup samples and twelve measured samples')
        launches=[e for e in arm_events if e['event']=='arm.launch']
        if launches[0]['pid']!=next(s.get('ownedPID') for s in samples): raise ValueError(f'{arm}: sample PID differs from launched PID')
        ready=[e for e in arm_events if e['event']=='arm.ready']
        if len(ready)!=1: raise ValueError(f'{arm}: missing unique ready event')
        ready_sample=next(s for s in startup if s.get('monotonic')<=ready[0]['monotonic'])
        ready_physics=ready_sample['data']['metrics']['frameCadence']['physics']
        start_totals=ready_physics['workTotals']
        previous_totals=start_totals
        previous_sample=ready_sample
        identities=[]; labels=[]; present_rates=[]; publication_rates=[]; step_values=[]; sim_values=[]; rejects=[]
        sample_rows=[]
        for index,sample in enumerate(measured,1):
            data=sample['data']; ping=data['ping']; metrics=data['metrics']; listing=data['list']; snap=sample['cohortSnapshot']
            if snap.get('powerLevel')!=metrics.get('powerLevel'):
                raise ValueError(f'{arm}: cohort and metrics power labels disagree at sample {index}')
            if sample.get('ownedPID')!=launches[0]['pid']: raise ValueError(f'{arm}: measurement did not come from owned PID')
            if ping.get('world2CohortAssemblyParallelism') is not enabled or metrics.get('world2CohortAssemblyParallelism') is not enabled:
                raise ValueError(f'{arm}: ping/metrics cohort mode mismatch at sample {index}')
            if ping.get('world2IslandParallelism')!=4 or ping.get('world2Authority')!='published' or ping.get('world2Failure') is not None:
                raise ValueError(f'{arm}: published/cap4 check failed at sample {index}')
            if listing.get('paused') is not False or data['clock'].get('paused') is not False: raise ValueError(f'{arm}: paused sample')
            ident=[(b['id'],b['shape'],b['color']) for b in listing['balloons']]
            if len(ident)!=4: raise ValueError(f'{arm}: expected four listed balloons')
            if pings_identity is None: pings_identity=ident
            if ident!=pings_identity: raise ValueError(f'{arm}: object identity/order changed')
            identities.append(ident)
            cadence=metrics.get('frameCadence',{})
            if cadence.get('enabled') is not True or cadence.get('environmentVariable')!=CADENCE_KEY: raise ValueError(f'{arm}: cadence meter not enabled')
            physics=cadence.get('physics')
            if not isinstance(physics,dict): raise ValueError(f'{arm}: missing physics diagnostics')
            latest=physics.get('latestWork') or {}; totals=physics.get('workTotals') or {}
            if latest.get('tick')!=physics.get('lastTick'): raise ValueError(f'{arm}: latestWork tick != lastTick in same metrics snapshot')
            if totals.get('observedFrames',0)<previous_totals.get('observedFrames',0): raise ValueError(f'{arm}: workTotals regressed')
            delta=counter_delta(previous_totals,totals)
            previous_totals=totals
            previous_sample=sample
            label=metrics.get('powerLevel'); labels.append(label)
            physical_rate=physics.get('advancingPublications',{}).get('ratePerSecond')
            publication_rates.append(physical_rate)
            step=metrics.get('physicsStepMilliseconds'); step_values.append(step)
            sim_values.append(data['clock'].get('simTime'))
            rejects.append(physics.get('rejectedAttemptTotal'))
            surfaces=snap.get('normalSurfaces',[])
            if len(surfaces)!=1: raise ValueError(f'{arm}: expected one normal surface in sample {index}, got {len(surfaces)}')
            surface=surfaces[0]
            presented=surface.get('presented',{})
            present_rate=presented.get('ratePerSecond');present_rates.append(present_rate)
            sample_row={'arm':arm,'armMode':'enabled' if enabled else 'disabled','sample':index,
                'powerLabelAtMetricsSample':label,'world2CohortAssemblyParallelism':metrics.get('world2CohortAssemblyParallelism'),
                'normalSurfacePresentedRatePerSecond':present_rate,'normalSurfacePresentedEventCount':presented.get('eventCount'),
                'normalSurfacePresentedObservedSeconds':presented.get('observedSeconds'),
                'physicalAdvancingPublicationRatePerSecond':physical_rate,'physicsStepMilliseconds':step,
                'retreatSimTimeSeconds':data['clock'].get('simTime'),
                'metricsFrameTick':physics.get('lastTick'),'metricsFrameWorldTime':physics.get('lastWorldTime'),
                'latestWork':compact(latest),'workTotals':compact(totals),'workTotalsDeltaSincePreviousMetrics':compact(delta),
                'sampleStartedMonotonic':sample.get('sampleStartedMonotonic'),'sampleCompletedMonotonic':sample.get('sampleCompletedMonotonic'),
                'ipcObservationsAreSequential':True}
            table.append(sample_row);sample_rows.append(sample_row)
        if any(x is None for x in rejects) or any(x!=0 for x in rejects): raise ValueError(f'{arm}: rejected attempts missing or nonzero')
        end_totals=measured[-1]['data']['metrics']['frameCadence']['physics']['workTotals']
        total_delta=counter_delta(start_totals,end_totals)
        if total_delta['observedFrames']<=0: raise ValueError(f'{arm}: cumulative observedFrames did not advance from ready to final sample')
        rates={'normal_surface_presented_rate_per_second':summarize(present_rates),
               'physical_advancing_publication_rate_per_second':summarize(publication_rates),
               'physics_step_milliseconds':summarize(step_values)}
        full_indices=[i for i,l in enumerate(labels) if l=='full']
        idle_indices=[i for i,l in enumerate(labels) if l=='idle']
        full_rows=[r for r in sample_rows if r['powerLabelAtMetricsSample']=='full']
        idle_rows=[r for r in sample_rows if r['powerLabelAtMetricsSample']=='idle']
        full_summary={
            'sample_count':len(full_rows),'indices_1_based':[i+1 for i in full_indices],
            'contiguous':not full_indices or full_indices[-1]-full_indices[0]+1==len(full_indices),
            'power_label_scope':'label on each metrics sample only; does not classify the full prior second',
            'normal_surface_presented_rate_per_second':summarize([r['normalSurfacePresentedRatePerSecond'] for r in full_rows]),
            'physical_advancing_publication_rate_per_second':summarize([r['physicalAdvancingPublicationRatePerSecond'] for r in full_rows]),
            'physics_step_milliseconds':summarize([r['physicsStepMilliseconds'] for r in full_rows]),
            'sim_time_per_wall_rate':None if len(full_indices)<2 or not all(full_indices[i]+1==full_indices[i+1] for i in range(len(full_indices)-1)) else 'omitted: do not infer full-only clock rate from sample labels',
        }
        first=measured[0];last=measured[-1]
        endpoint_wall=last.get('sampleCompletedMonotonic')-first.get('sampleCompletedMonotonic')
        endpoint_sim=last['data']['clock']['simTime']-first['data']['clock']['simTime']
        finish_event=next(e for e in arm_events if e['event']=='arm.measurement.finished')
        if endpoint_wall<=0: raise ValueError(f'{arm}: measurement sample wall clock is not increasing')
        arm_results[arm]={
          'requested_cohort_assembly':enabled,'owned_pid':launches[0]['pid'],'process_exit_code':finish_by_arm[arm]['returncode'],
          'startup_sample_count':len(startup),'measurement_sample_count':len(measured),
          'measurement_runner_elapsed_seconds':finish_event.get('elapsedSeconds'),
          'first_to_last_measurement_sample_wall_seconds':endpoint_wall,
          'first_to_last_retreat_report_sim_seconds':endpoint_sim,
          'retreat_sim_seconds_per_sample_wall_second':endpoint_sim/endpoint_wall,
          'sim_wall_scope':'simulation time comes from sequential retreat IPC, wall time spans first-to-last sample completion; not an atomic interval boundary',
          'power_labels_at_sample':{key:labels.count(key) for key in sorted(set(labels))},
          'idle_sample_indices_1_based':[i+1 for i in idle_indices],
          'rejected_attempt_totals_all_samples':rejects,
          'rates_all_measurement_samples':rates,
          'full_labeled_measurement_subset':full_summary,
          'work_totals_ready_to_final_measurement':{'ready_totals':start_totals,'final_totals':end_totals,
              'counter_differences':total_delta,
              'high_water_fields_start_end':{k:{'start':start_totals.get(k),'end':end_totals.get(k)} for k in ('maximumSolvedIslandBodyCount','maximumFinalAwakeIslandCount')},
              'scope':'cumulative workTotals difference from final startup-ready metrics snapshot to last measurement metrics snapshot; not sum of latestWork'},
          'startup_ready_power_label':ready_sample['data']['metrics'].get('powerLevel'),
          'measurement_first_power_label':first['data']['metrics'].get('powerLevel'),
          'measurement_last_power_label':last['data']['metrics'].get('powerLevel'),
        }
    # Verify one completed arm-level 12s measurement window, and exact final restoration evidence.
    all_measurements=[e for e in events if e['event']=='sample' and e.get('phase')=='measurement']
    if len(all_measurements)!=48: raise ValueError('expected exactly 48 measurement samples across four arms')
    original_restores={e['name']:e['sha256'] for e in restored}
    final_world=digest((HERE/'world.original.bytes').read_bytes()); final_settings=digest((HERE/'settings.original.bytes').read_bytes())
    if original_restores!={k:v['sha256'] for k,v in EXPECTED_INPUTS.items()} or final_world!=EXPECTED_INPUTS['world']['sha256'] or final_settings!=EXPECTED_INPUTS['settings']['sha256']:
        raise ValueError('stored originals/restoration events do not match exact guards')
    root_review=json.loads((HERE.parent/'native'/'root-review.json').read_text())
    runner_path=HERE.parent/'native'/'run_cohort_assembly_abba.py'
    runner_sha=digest(runner_path.read_bytes())
    if root_review.get('runner_sha256')!=runner_sha: raise ValueError('run candidate runner does not match reviewed runner SHA')
    result={
      'schema':'native-cohort-assembly-abba-analysis-v1',
      'provenance':{'events_path':str(EVENTS.resolve()),'events_sha256':digest(raw),'events_bytes':len(raw),
        'runner_candidate_path':str(runner_path.resolve()),'runner_candidate_sha256':runner_sha,
        'root_reviewed_head':root_review.get('head_for_package'),'run_revision':meta.get('revision'),
        'app_path':meta.get('appPath'),'executable_sha256':meta.get('executableSHA256'),
        'version':meta.get('version'),'build':meta.get('build'),'recorded_experiment_success':finished[0]['success'],
        'input_guards':EXPECTED_INPUTS,'four_arm_process_exit_codes':{k:v['returncode'] for k,v in finish_by_arm.items()},
        'original_restore_event_hashes':original_restores,'stored_original_file_hashes':{'world':final_world,'settings':final_settings}},
      'measurement_design':{'order':[0,1,1,0],'arm_names':[a for a,_ in EXPECTED_ARMS],
        'meter':{'name':CADENCE_KEY,'value':'1 for every arm'},'veclib_request':'1 for every arm','island_cap':4,'balloon_count':4},
      'arm_results':arm_results,
      'limits':['presentedRatePerSecond和physical publication rate来自诊断窗口，present rate不是光学FPS。',
        'callback或publication计数不代表CPU占用。',
        'full/idle仅是对应metrics样本的power label，不代表前一整秒；未按标签缺口计算full-only sim/wall。',
        'IPC请求依次采集，ping、metrics、list、retreat不是原子快照；latestWork.tick与lastTick只在同一个metrics快照内核对。',
        'ABBA测时仅是此构建和此测量窗口的描述性对比，不证明统计显著性、因果收益、长期稳态或拖动手感。']
    }
    SUMMARY.write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n')
    cols=list(table[0])
    with TABLE.open('w',newline='',encoding='utf-8') as f:
        writer=csv.DictWriter(f,fieldnames=cols,delimiter='\t',lineterminator='\n');writer.writeheader();writer.writerows(table)
    print(json.dumps({'events_sha256':result['provenance']['events_sha256'],'arms':{k:{'clock_rate':v['retreat_sim_seconds_per_sample_wall_second'],'rates':v['rates_all_measurement_samples'],'full':v['full_labeled_measurement_subset']} for k,v in arm_results.items()},'work_deltas':{k:v['work_totals_ready_to_final_measurement']['counter_differences'] for k,v in arm_results.items()}},indent=2,ensure_ascii=False))

if __name__=='__main__': main()
