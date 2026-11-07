from pathlib import Path
from fractions import Fraction as F
from shapely.geometry import Polygon
import json,math,struct,base64
from resolve_raw import resolve
H=Path(__file__).resolve().parent;result=json.loads((H/'CANDIDATE-RESULT.json').read_text());states=[r for r in result['rows'] if r['kind']=='state']
def points(b):return [(struct.unpack('>d',int(a).to_bytes(8,'big'))[0],struct.unpack('>d',int(z).to_bytes(8,'big'))[0]) for a,z in b['pointBits']]
def edges(b):
 p=points(b);return [(p[i],p[start+(i-start+1)%count]) for start,count in b['loops'] for i in range(start,start+count)]
def orient(a,b,c):return (F(b[0])-F(a[0]))*(F(c[1])-F(a[1]))-(F(b[1])-F(a[1]))*(F(c[0])-F(a[0]))
def cross(a,b):
 out=[]
 for i,(p,q) in enumerate(edges(a)):
  for j,(r,s) in enumerate(edges(b)):
   if max(p[0],q[0])<min(r[0],s[0]) or max(r[0],s[0])<min(p[0],q[0]) or max(p[1],q[1])<min(r[1],s[1]) or max(r[1],s[1])<min(p[1],q[1]):continue
   if orient(p,q,r)*orient(p,q,s)<0 and orient(r,s,p)*orient(r,s,q)<0:out.append([i,j])
 return out
records=[]
for row in states:
 a,b=row['bodies'];pa,pb=points(a),points(b);ga,gb=Polygon(pa),Polygon(pb);assert len(a['loops'])==len(b['loops'])==1 and ga.is_valid and gb.is_valid
 distance=math.dist(a['centroid'],b['centroid']);target=.85*(a['effectiveRadius']+b['effectiveRadius'])
 selected=row['newFrame'] in [0,1,2,4,8,16,32,48,64,80,96]
 records.append({'newFrame':row['newFrame'],'simTime':row['simTime'],'centroidDistanceM':distance,'deepPairTargetM':target,'deepPairEligible':distance<target,'intersectionAreaM2':ga.intersection(gb).area,'bodyAreasM2':[ga.area,gb.area],'properCrossingsExact':cross(a,b) if selected else None,'maximumSpeed':max(x['maxSpeed'] for x in row['bodies']),'pointBitsEqualPrevious':None if row['newFrame']==0 else all(x['pointBits']==y['pointBits'] for x,y in zip(states[row['newFrame']-1]['bodies'],row['bodies']))})
print(json.dumps({'terminal':{k:v for k,v in records[-1].items() if k!='properCrossingsExact'},'exactTerminalCrossings':len(records[-1]['properCrossingsExact'])}))
# Exact full CP comparison after restore, not just physical field equality.
from decimal import Decimal
source=Path(json.loads((H/'ENTRY.json').read_text())['sourceCheckpoint']);restored=resolve(Path(result['rawRoot'])/'initial-restored.checkpoint')
def decode(p):
 j=json.loads(p.read_text(),parse_float=Decimal)
 for b in j['bodies']:
  for key in ['body','gas']:b[key]=json.loads(base64.b64decode(b[key]),parse_float=Decimal)
 return j
def differences(a,b,path=''):
 if type(a)!=type(b):return [path+':type']
 if isinstance(a,dict):return [path+':keys'] if set(a)!=set(b) else sum((differences(a[k],b[k],path+'/'+k) for k in a),[])
 if isinstance(a,list):return [path+':length'] if len(a)!=len(b) else sum((differences(x,y,path+'/'+str(i)) for i,(x,y) in enumerate(zip(a,b))),[])
 return [] if a==b else [path]
changes=differences(decode(source),decode(restored));print('RESTORE_CP_DIFFS',len(changes),changes[:30])
(H/'CANDIDATE-ANALYSIS.json').write_text(json.dumps({'scope':'one new isolated World-only candidate continuation from savedR32 after-release-positive, no closed scenario replay; candidate rejected as insufficient','nativeResult':next(r for r in result['rows'] if r['kind']=='result'),'fullDecodedRestorationCPDifferences':changes,'metrics':'exact Fraction proper crossings on emitted IEEE bits at selected states; Shapely area only a numerical independent metric, valid single-ring polygons','records':records},indent=2)+'\n')
