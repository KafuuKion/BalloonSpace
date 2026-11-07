"""Offline audit of actual opt-in native values. No World or solver rerun."""
from pathlib import Path
from decimal import Decimal
import base64,json,math,struct,sys
sys.path.insert(0,str(Path(__file__).resolve().parent.parent))
from resolve_raw import resolve
import numpy as np
H=Path(__file__).resolve().parent
r=json.loads((H/'RESULT.json').read_text());raw=resolve(Path(r['rawRoot']))
def cp(p):
    j=json.loads(p.read_text(),parse_float=Decimal)
    for b in j['bodies']:
        for key in ['body','gas']:b[key]=json.loads(base64.b64decode(b[key]),parse_float=Decimal)
    return j
entry=json.loads((H/'ENTRY.json').read_text())
initial=cp(raw/'initial-restored.checkpoint');terminal=cp(raw/'terminal.checkpoint')
assert initial==cp(resolve(Path(entry['sourceCheckpoint'])))
phases=next(x['rows'] for x in r['rows'] if x['kind']=='phase-capture')
captured=[]
for s in (H/'execution/run.stderr').read_text().splitlines():
    try:captured.append(json.loads(s))
    except json.JSONDecodeError:pass
systems=[x for x in captured if x.get('event')=='r141-contact-frozen-system']
directions=[x for x in captured if x.get('event')=='r141-contact-material-direction']
system=systems[0];sizes=[len(p) for p in system['positions']];offsets=np.cumsum([0]+[2*n for n in sizes]);n=system['dimension']
fields=np.zeros((offsets[-1],n))
for k,row in enumerate(system['fields']):
    a,b=row['bodyAIndex'],row['bodyBIndex'];fields[offsets[a]:offsets[a+1],k]+=np.array(row['fieldA']).reshape(-1)
    if a!=b:fields[offsets[b]:offsets[b+1],k]+=np.array(row['fieldB']).reshape(-1)
p=[np.array(x) for x in system['positions']];centers=[x.mean(axis=0) for x in p]
mass=[sum(float(x) for x in b['body']['masses']) for b in initial['bodies']]
away=(centers[0]-centers[1])/np.linalg.norm(centers[0]-centers[1])
shift=[away*.002*mass[1]/sum(mass),-away*.002*mass[0]/sum(mass)]
desired=np.concatenate([np.tile(s,len(q)) for s,q in zip(shift,p)])
coeff,_,rank,_=np.linalg.lstsq(fields,desired,rcond=None)
error=float(np.max(np.abs(fields@coeff-desired)))
c=np.array(system['c']).reshape((-1,n));target=np.array(system['target']);hard=np.array(system['hardGapRows']);margin=c@coeff-target
zero=hard[target[hard]==0];negative=zero[margin[zero]<-1e-12]
states=[x for x in r['rows'] if x['kind']=='state']
phasefacts=[]
for row in phases:
    peak=max(math.dist(q,z) for b,p0 in zip(row['bodies'],system['positions']) for q,z in zip(b['positions'],p0))
    phasefacts.append({'phase':row['phase'],'pass':row['pass'],'maximumDisplacementFromAcceptedSharedOriginM':peak})
facts={'status':'ACTUAL_NATIVE_ZERO_RESPONSE_AND_HISTORY_MISMATCH_CONFIRMED',
    'source':'existing R31 Core, one new 1/480s substep from own R34 stalled CP; existing static value capture, no callbacks',
    'fullRestorationCPEqualSource':True,
    'allAcceptedPositionBitsUnchanged':all(a['pointBits']==b['pointBits'] for a,b in zip(states[0]['bodies'],states[1]['bodies'])),
    'capturedSystems':[{'dimension':s['dimension'],'observations':s['observations'],'hardGapRows':len(s['hardGapRows']),
        'coordinateSweeps':s['coordinateSweeps'],'relativeKKT':s['coordinateMaxRelativeKKT'],'coordinateConverged':s['coordinateConverged'],
        'coefficientPeak':max(map(abs,s['coefficients'])),'materialResponseFailures':s['materialResponseFailures']} for s in systems],
    'capturedDirections':[{'eventFraction':d['geometricStepFraction'],'unlimitedPeakM':max(math.hypot(*v) for b in d['unlimitedDelta'] for v in b),
        'appliedPeakM':max(math.hypot(*v) for b in d['appliedDelta'] for v in b)} for d in directions],
    'coarseRecoveryInActualFieldSpan':{'massWeightedRequestedShiftsM':[s.tolist() for s in shift],
        'fieldRank':int(rank),'maximumReconstructionErrorM':error,'zeroTargetHardRows':len(zero),
        'zeroTargetRowsViolatedBeyond1eMinus12M':len(negative),'minimumMarginM':float(margin[zero].min()),
        'qualification':'offline least-squares representation of the existing 2mm rigid recovery in the actual captured field span; not a new QP result or admitted motion'},
    'phaseFacts':phasefacts,
    'velocityFacts':[{'id':row['id'],'beforePrediction':row['value'].get('inherited'),
        'beforePassiveFilter':row['value'].get('legacyReconstructed'),'afterNetProjectionBlend':row['value'].get('afterNetProjectionBlend')}
        for row in r['rows'] if row['kind']=='prediction-accounting'],
    'conclusion':'The event limiter accepts the already-zero field (fraction1). Existing zero-depth hard recovery rows exclude the represented coarse separating translation. Early requested pair q/history transport is then replaced by accepted q, while its history movement remains in reconstructed rigid velocity. Both solve admissibility and achieved history ownership require a coherent repair.',
    'doesNotEstablish':'A safe general replacement of initial-overlap recovery, or a product fix. Do not remove hard rows, bypass all deep-pair contacts, raise iterations/tolerances, or merge the failed candidate on this evidence alone.'}
(H/'ANALYSIS.json').write_text(json.dumps(facts,indent=2)+'\n')
print(json.dumps({k:facts[k] for k in ['status','fullRestorationCPEqualSource','allAcceptedPositionBitsUnchanged','coarseRecoveryInActualFieldSpan']}))
