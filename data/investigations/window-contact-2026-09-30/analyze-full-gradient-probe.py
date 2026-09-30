#!/usr/bin/env python3
import json,math,statistics
from pathlib import Path
HERE=Path(__file__).resolve().parent; OUT=HERE/'current-full-gradient-render'
def read(p): return [json.loads(x) for x in p.read_text().splitlines()]
base={r['frame']:r for r in read(HERE/'bunny-ground-angle90-036-hold60.ndjson') if r.get('kind')=='frame'}
summaries=[]
for count in (22,40):
 if not (OUT/f'bunny-ground-angle90-036-frame{count}.ndjson').exists(): continue
 rows=read(OUT/f'bunny-ground-angle90-036-frame{count}.ndjson'); frames=[r for r in rows if r.get('kind')=='frame']; errors=[]
 changes={k:[] for k in ('splitCount','frozenIslands','deferrals','windowPairReading','worldTime')}
 for row in frames:
  old=base[row['frame']]
  errors.append(max(math.dist(a,b) for a,b in zip(row['boundary'],old['boundary'])))
  for k in changes:
   if row[k]!=old[k]: changes[k].append({'frame':row['frame'],'old':old[k],'new':row[k]})
 times=[x['cpuSeconds'] for x in frames]
 summaries.append({'timingMetric':'Date wall-clock elapsed, not process CPU time; CPU-named fields retain historical schema','framesRequested':count,'complete':rows[-1]['kind']=='complete','fullFrames':len(frames),'totalCPUSeconds':sum(times),'medianFrameSeconds':statistics.median(times),'maximumFrameSeconds':max(times),'maximumFrameNumber':frames[times.index(max(times))]['frame'],'splitCount':sum(x['splitCount'] for x in frames),'frozenIslands':sum(x['frozenIslands'] for x in frames),'deferrals':sum(x['deferrals'] for x in frames),'maximumBoundaryPointDifferenceToOriginal955Meters':max(errors),'stateDifferences':changes,'lastFrameContactCount':len(frames[-1]['contactDetails'])})
(OUT/'comparison-summary.json').write_text(json.dumps(summaries,indent=2)+'\n'); print(json.dumps(summaries,indent=2))
