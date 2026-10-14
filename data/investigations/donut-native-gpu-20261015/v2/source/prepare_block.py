"""Version2 exact bounded primitive table preparation. Not a passed GPU consumer.
Reuses one explicit scratch destination; immutable pins/recipe recorded per block.
"""
from pathlib import Path
from fractions import Fraction as Q
import argparse,json,struct,hashlib,time
import fixture_lib as pc
import v2_contract_reference as ref
R=Path(__file__).resolve().parents[1];VERSION='current-chart-fixture-metal-barycentric/2'

def build(frame,primitive,out):
 started=time.monotonic();census={x['frame']:x for x in json.loads((pc.PAYLOAD/'CURRENT-FIXTURE-CENSUS.json').read_text())};a,g,f,proofs,fields=pc.validate(frame,census[frame]);assert 0<=primitive<len(g['triangles']);owner=g['drawOwners'][primitive];assert 'patch' in owner
 pi=owner['patch'];wf=owner['worldFace'];proof=proofs[pi];corners=list(map(pc.point,proof['worldCanonical'][wf]));rows=[];headers=[];pairs=[];parents=[];bins=[];indices=[];checks=0
 def push(row):
  nonlocal checks
  transformed=ref.transform_row(row,corners)
  for q,C in zip([(Q(0),Q(0)),(Q(1),Q(0)),(Q(0),Q(1))],corners):assert pc.value(transformed,q)==pc.value(row,C);checks+=1
  rows.append(transformed)
 for b in proof['grid']['bins']:bins.append([len(indices),len(b)]);indices.extend(b)
 atlas=[pc.weight_rows(list(map(pc.point,x['points']))) for x in proof['atlasRecords']]
 for sid,source in enumerate(proof['sources']):
  cb=len(rows)
  for row in map(pc.row,source['canonicalBarycentric']):push(row)
  ub=len(rows);uv=list(map(pc.row,source['originalUV']))
  for row in uv:push(row)
  cutb=len(rows)
  for axis in range(2):
   for cut in proof['grid']['xCuts' if axis==0 else 'yCuts']:
    z=list(uv[axis]);z[2]-=pc.rational(cut);push(tuple(z))
  pairb=len(pairs)
  for record,wr in zip(proof['atlasRecords'],atlas):
   rb=len(rows)
   for row in wr:push(pc.compose(row,uv))
   pairs.append([sid,record['atlasOrdinal'],len(parents),rb]);parents.append(record['vertices']+[0])
  headers.append([cb,ub,cutb,pairb])
 blobs,_,maxbits=pc.pack_rows(rows)
 def packed(n,fmt,x):blobs[n]=b''.join(struct.pack(fmt,*z) for z in x)
 packed('headers.bin','<4I',headers);packed('patches.bin','<4I',[[0,len(headers),0,len(atlas)]]);packed('pairs.bin','<4I',pairs);packed('parents.bin','<4I',parents);packed('bins.bin','<2I',bins);packed('binIndices.bin','<I',[[i] for i in indices]);packed('fields.bin','<4f',[list(x)+[0] for x in fields])
 # Exact v1 geometry bytes, only transport tables differ. Frozen original draw ordering.
 vb=(R/f'inputs/extracted/donut-native-v2-followup-packet-r1/native-v1/prepared/current-v1-final/frame-{frame:04d}/vertices.bin').read_bytes();blobs['vertices.bin']=vb
 total=sum(map(len,blobs.values()))+16;assert total<=16*1024**2
 out.mkdir(parents=True,exist_ok=True)
 manifest={'version':VERSION,'preparationOnly':True,'frame':frame,'generation':a['generation'],'primitive':primitive,'patch':pi,'worldFace':wf,'logicalCorners':[g['drawToLogical'][x] for x in g['triangles'][primitive]],'exactCanonicalCorners':[[str(x),str(y)] for x,y in corners],'sourceIdentity':pc.SOURCE,'geometryDigest':g['geometryDigest'],'transportDigest':a['chart']['transportDigest'],'logicalFieldsSHA256':hashlib.sha256(json.dumps(f,sort_keys=True,separators=(',',':')).encode()).hexdigest(),'patchProofSHA256':hashlib.sha256((pc.PAYLOAD/f'current-fixtures/frame-{frame:04d}/typed-material-proof-{pi}.json').read_bytes()).hexdigest(),'rows':len(rows),'headers':len(headers),'pairs':len(pairs),'parents':len(parents),'bins':len(bins),'binIndices':len(indices),'maximumCoefficientBits':maxbits,'activeInputBytesIncludingUniform':total,'inputCapBytes':16*1024**2,'exactSubstitutionScalarChecks':checks,'liveOwnerAuthority':False,'shaderExecuted':False,'files':{}}
 for name,b in blobs.items():
  (out/name).write_bytes(b);manifest['files'][name]={'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}
 manifest['seconds']=time.monotonic()-started;(out/'block.json').write_text(json.dumps(manifest,indent=2)+'\n');return manifest

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--version',choices=[VERSION],required=True);p.add_argument('--frame',type=int,required=True);p.add_argument('--primitive',type=int,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args();assert a.output.resolve().is_relative_to((R/'build').resolve());m=build(a.frame,a.primitive,a.output);print(json.dumps(m))
