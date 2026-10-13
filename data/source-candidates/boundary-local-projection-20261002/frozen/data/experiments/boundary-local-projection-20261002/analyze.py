#!/usr/bin/env python3
import collections, gzip, json, math, os, pathlib, sys
os.environ.setdefault('MPLCONFIGDIR','/tmp/boundary-projection-mpl')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

root=pathlib.Path(__file__).resolve().parent
def read(path):
    fn=gzip.open if path.suffix=='.gz' else open
    with fn(path,'rt') as f: return [json.loads(line) for line in f]
def timing(rows):
    a=sorted(r['seconds']*1000 for r in rows)
    return {'frames':len(a),'meanMS':sum(a)/len(a),'p95MS':a[math.ceil(.95*len(a))-1],'maxMS':max(a)} if a else {}
result={}
for path in sorted((root/'raw').glob('*.ndjson')):
    rows=read(path);header=rows[0];frames=[r for r in rows if r['kind']=='frame'];failure=[r for r in rows if r['kind']=='failure']
    stages=collections.defaultdict(list)
    for frame in frames:stages[frame['stage']].append(frame)
    summary={'timing':timing(frames),'completed':rows[-1]['kind']=='complete','stages':{s:timing(rs) for s,rs in stages.items()},
             'failures':[{k:v for k,v in r.items() if k not in ('positions','candidate','origin')} for r in failure]}
    if frames and 'bodies' in frames[0]:
        summary.update({'minGapMM':min(r['minGap'] for r in frames)*1000,'ccdBlockedCandidates':sum(r['ccdEvents'] for r in frames),
                        'checkedMoves':sum(r['checkedMoves'] for r in frames),'final':frames[-1]['bodies'],
                        'areaRatioMin':min(b['areaRatio'] for r in frames for b in r['bodies']),
                        'edgeRatioMin':min(b['edgeRatioMin'] for r in frames for b in r['bodies']),
                        'edgeRatioMax':max(b['edgeRatioMax'] for r in frames for b in r['bodies']),
                        'peakSpeed':max(b['maxSpeed'] for r in frames for b in r['bodies'])})
        if 'hold' in stages:
            hold=stages['hold'];a,b=hold[0]['bodies'][0],hold[-1]['bodies'][0]
            summary['hold']={'centroidNetMM':math.dist(a['centroid'],b['centroid'])*1000,
                             'startKineticJ':a['kineticJ'],'endKineticJ':b['kineticJ'],
                             'lastSpeed':b['maxSpeed'],'lastMomentum':b['momentum'],'lastAngularMomentum':b['angularMomentum'],
                             'widthRatio':b['width']/header['width']}
        if 'release' in stages:
            release=stages['release'];a,b=release[0]['bodies'][0],release[-1]['bodies'][0]
            tail=release[-60:]
            summary['release']={'startRMSmm':a['rigidFitRMSmm'],'endRMSmm':b['rigidFitRMSmm'],
                                'startKineticJ':a['kineticJ'],'endKineticJ':b['kineticJ'],
                                'centroidTravelMM':math.dist(a['centroid'],b['centroid'])*1000,
                                'lastSecondCentroidNetMM':math.dist(tail[0]['bodies'][0]['centroid'],tail[-1]['bodies'][0]['centroid'])*1000,
                                'lastSpeed':b['maxSpeed'],'lastMomentum':b['momentum'],'lastAngularMomentum':b['angularMomentum']}
        selected=[0,11,31] if 'chain' in header['scene'] else [0,59,119,239,359,599]
        snapshots=[min(frames,key=lambda r:abs(r['frame']-i)) for i in selected if i<=frames[-1]['frame']]
        if snapshots[-1]['frame']!=frames[-1]['frame']: snapshots.append(frames[-1])
        fig,axes=plt.subplots(1,len(snapshots),figsize=(4*len(snapshots),5),squeeze=False)
        colors=['#285f80','#ca6760','#608445','#8a698c']
        for ax,r in zip(axes[0],snapshots):
            p=r['positions']
            for b,rings in enumerate(header['rings']):
                for ids in rings:
                    indices=ids+[ids[0]];ax.plot([p[i][0] for i in indices],[p[i][1] for i in indices],color=colors[b],lw=1.8)
            count=sum(len(x) for x in header['masses'])
            for start in range(count,len(p),4):
                ids=list(range(start,start+4));ax.fill([p[i][0] for i in ids],[p[i][1] for i in ids],color='grey',alpha=.12)
            ax.axhline(0,color='black',lw=.8);ax.set_aspect('equal');ax.set_title(f"{r['stage']} f{r['frame']}")
            bodyPoints=[p[i] for rings in header['rings'] for ids in rings for i in ids]
            ax.set_xlim(min(x[0] for x in bodyPoints)-.03,max(x[0] for x in bodyPoints)+.03)
            ax.set_ylim(-.01,max(x[1] for x in bodyPoints)+.03)
        fig.tight_layout();fig.savefig(root/(path.stem+'-contours.png'),dpi=150);plt.close(fig)
    result[path.stem]=summary
(root/'summary.json').write_text(json.dumps(result,indent=2)+'\n')
for name,summary in result.items():
    print(name,summary['timing'],'complete',summary['completed'],'failure',summary['failures'])
