#!/usr/bin/env python3
"""Compare immutable raw Metal values to independent current factorized CPU lookup."""
from array import array
from pathlib import Path
from fractions import Fraction as Q
import argparse
import hashlib
import json
import math
import struct
import time
import prepare_current as pc


class Oracle:
    def __init__(self, proof, fields):
        self.sources = [(s['ordinal'],list(map(pc.row,s['canonicalBarycentric'])),list(map(pc.row,s['originalUV']))) for s in proof['sources']]
        self.cuts = [list(map(pc.rational,proof['grid'][axis+'Cuts'])) for axis in ['x','y']]
        self.bins = proof['grid']['bins']
        self.records = [(r['atlasOrdinal'],r['vertices'],list(map(pc.point,r['points']))) for r in proof['atlasRecords']]
        self.fields = [[Q(v) for v in field] for field in fields]

    def sample(self,p):
        for sid,cb,uvrows in self.sources:
            if all(pc.value(r,p)>=0 for r in cb):break
        else:raise pc.Refusal('material-coverage-source')
        uv=tuple(pc.value(r,p) for r in uvrows)
        b=pc.first_bin(uv[0],self.cuts[0])+8*pc.first_bin(uv[1],self.cuts[1])
        for i in self.bins[b]:
            atlas,ids,t=self.records[i];w=pc.weights(uv,t)
            if min(w)>=0:
                return {'source':sid,'atlas':atlas,'parents':ids,'uv':uv,'fields':[sum(w[j]*self.fields[ids[j]][k] for j in range(3)) for k in range(3)]}
        raise pc.Refusal('material-coverage-atlas')


def load_raw(path):
    b=path.read_bytes();pc.require(len(b)==512*512*16,'raw-size:'+str(path))
    a=array('f');a.frombytes(b)
    pc.require(all(math.isfinite(x) for x in a),'nonfinite-raw:'+str(path))
    return a,{'bytes':len(b),'sha256':pc.sha(b)}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--prepared',type=Path,required=True)
    p.add_argument('--results',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--ordinary-exact-limit',type=int,default=512,help='Bound exact rational ordinary field comparisons per view; all covered ordinary owners are checked')
    args=p.parse_args();started=time.monotonic()
    pc.require(0 <= args.ordinary_exact_limit <= 512*512,'exact-limit')
    pc.require(args.output.resolve().is_relative_to((pc.ROOT/'prepared').resolve()) and not args.output.exists(),'validator-output-boundary')
    manifest=json.loads((args.prepared/'manifest.json').read_text())
    pc.require(manifest['schema']==pc.VERSION and manifest['sourceIdentity']==pc.SOURCE,'validator-version')
    for name,pin in manifest['files'].items():
        b=(args.prepared/name).read_bytes();pc.require(len(b)==pin['bytes'] and pc.sha(b)==pin['sha256'],'prepared-pin:'+name)
    pc.verify_packet()
    census={r['frame']:r for r in json.loads((pc.PAYLOAD/'CURRENT-FIXTURE-CENSUS.json').read_text())}
    frame=manifest['frame'];a,g,f,proofs,fields=pc.validate(frame,census[frame])
    oracles=[Oracle(pr,fields) for pr in proofs]
    uv=list(zip(*[iter(pc.decode(g['logicalUVDoubleWords'],64))]*2))
    local=list(zip(*[iter(pc.decode(g['drawLocalFloatWords'],32))]*2))
    ordinary_cache={}
    def ordinary_exact(face,point):
        ids=[g['drawToLogical'][x] for x in g['triangles'][face]]
        w=pc.weights(point,[tuple(map(Q,local[x])) for x in g['triangles'][face]])
        return {'source':-1,'atlas':g['drawOwners'][face]['atlas'],'uv':tuple(sum(w[j]*Q(uv[ids[j]][k]) for j in range(3)) for k in range(2)), 'fields':[sum(w[j]*Q(fields[ids[j]][k]) for j in range(3)) for k in range(3)]}
    def ordinary_float(face,point):
        if face not in ordinary_cache:
            tri=g['triangles'][face];ids=[g['drawToLogical'][x] for x in tri]
            t=[local[x] for x in tri];wr=pc.weight_rows([tuple(map(Q,x)) for x in t])
            vals=[[*uv[x],*fields[x]] for x in ids]
            ordinary_cache[face]=[[float(sum(wr[j][k]*Q(vals[j][axis]) for j in range(3))) for k in range(3)] for axis in range(5)]
        return [r[0]*point[0]+r[1]*point[1]+r[2] for r in ordinary_cache[face]]
    report={'schema':'current-fixture-raw-oracle/1','frame':frame,'sourceIdentity':pc.SOURCE,'preparedManifestSHA256':pc.sha((args.prepared/'manifest.json').read_bytes()),'liveOwnerAuthority':False,'views':[],'limitations':['Ordinary field errors use float64 evaluation of exact rational affine coefficients for every sample and a bounded exact rational subset; ordinary source ownership is checked for every covered sample.','No numerical field acceptance tolerance was supplied; errors are measurements, not an invented pass threshold.','Ideal-center raster/coverage comparison is a separate gate.']}
    witnesses=[]
    total_owner_errors=0
    for view in json.loads((args.prepared/'views.json').read_text()):
        name=view['name'];raw=[];pins={}
        for n in range(5):
            path=args.results/f'{name}-{n}.rgba32f';data,pin=load_raw(path);raw.append(data);pins[path.name]=pin
        geometry,material,sources,status,metrics=raw
        summary={'name':name,'covered':0,'patchExactSamples':0,'ordinaryOwnerSamples':0,'ordinaryExactFieldSamples':0,'ordinaryFloat64FieldSamples':0,'ownershipMismatches':0,'oracleRefusals':0,'GPURefusals':0,'maximumAbsoluteError':{'UVx':0.,'UVy':0.,'lambda':0.,'shape':0.,'distance':0.},'maximumOrdinaryExactAbsoluteError':{'UVx':0.,'UVy':0.,'lambda':0.,'shape':0.,'distance':0.},'rawPins':pins}
        for i in range(512*512):
            k=4*i
            if status[k]==0:continue
            summary['covered']+=1
            face=int(status[k])-1
            pc.require(0<=face<len(g['triangles']) and status[k]==face+1,'primitive-index')
            if status[k+1]!=0:
                summary['GPURefusals']+=1
                if len(witnesses)<20:witnesses.append({'view':name,'pixel':[i%512,i//512],'GPUError':status[k+1]})
                continue
            owner=g['drawOwners'][face]
            exact=False
            if 'patch' in owner:
                pnt=tuple(Q(x) for x in geometry[k+2:k+4])
                try:expected=oracles[owner['patch']].sample(pnt)
                except pc.Refusal as e:
                    summary['oracleRefusals']+=1
                    if len(witnesses)<20:witnesses.append({'view':name,'pixel':[i%512,i//512],'canonical':list(map(str,pnt)),'CPURefusal':str(e)})
                    continue
                summary['patchExactSamples']+=1;exact=True
            else:
                summary['ordinaryOwnerSamples']+=1
                expected={'source':-1,'atlas':owner['atlas']}
            if sources[k+2]!=expected['source'] or sources[k+3]!=expected['atlas']:
                summary['ownershipMismatches']+=1
                if len(witnesses)<20:witnesses.append({'view':name,'pixel':[i%512,i//512],'primitive':face,'GPUOwners':list(sources[k+2:k+4]),'CPUOwners':[expected['source'],expected['atlas']]})
            observed=[material[k],material[k+1],material[k+2],material[k+3],sources[k]]
            if exact:
                expected_values=[*expected['uv'],*expected['fields']]
            else:
                point=geometry[k:k+2]
                expected_values=ordinary_float(face,point)
                summary['ordinaryFloat64FieldSamples']+=1
                if summary['ordinaryExactFieldSamples']<args.ordinary_exact_limit:
                    exact_result=ordinary_exact(face,tuple(map(Q,point)))
                    ex=[*exact_result['uv'],*exact_result['fields']]
                    summary['ordinaryExactFieldSamples']+=1
                    for label,v,z in zip(summary['maximumOrdinaryExactAbsoluteError'],observed,ex):
                        error=float(abs(Q(v)-z));summary['maximumOrdinaryExactAbsoluteError'][label]=max(summary['maximumOrdinaryExactAbsoluteError'][label],error)
            for label,v,z in zip(summary['maximumAbsoluteError'],observed,expected_values):
                error=float(abs(Q(v)-z)) if exact else abs(v-z)
                summary['maximumAbsoluteError'][label]=max(summary['maximumAbsoluteError'][label],error)
        total_owner_errors+=summary['ownershipMismatches']+summary['oracleRefusals']+summary['GPURefusals']
        report['views'].append(summary)
        print(json.dumps({'frame':frame,'view':name,'patchExact':summary['patchExactSamples'],'ordinaryOwners':summary['ordinaryOwnerSamples'],'mismatches':summary['ownershipMismatches'],'CPURefusals':summary['oracleRefusals']}),flush=True)
    probe_file=args.results/'probes-results.bin'
    if probe_file.exists():
        data=probe_file.read_bytes();oracle=json.loads((args.prepared/'probe-oracle.json').read_text())
        pc.require(len(data)==80*len(oracle),'probe-output-count')
        checks={'count':len(oracle),'ownershipMismatches':0,'GPURefusals':0,'maximumAbsoluteError':0.,'sha256':pc.sha(data)}
        for i,expected in enumerate(oracle):
            vals=struct.unpack_from('<20f',data,80*i)
            pc.require(all(math.isfinite(x) for x in vals),'probe-nonfinite')
            if vals[13]!=0:checks['GPURefusals']+=1
            if vals[10]!=expected['source'] or vals[11]!=expected['atlas']:checks['ownershipMismatches']+=1
            for observed,z in zip([vals[4],vals[5],vals[6],vals[7],vals[8]],[*expected['uv'],*expected['fields']]):
                checks['maximumAbsoluteError']=max(checks['maximumAbsoluteError'],float(abs(Q(observed)-Q(z))))
        report['probes']=checks;total_owner_errors+=checks['ownershipMismatches']+checks['GPURefusals']
    report.update({'status':'EXACT_OWNERSHIP_PASS_FIELD_ERRORS_MEASURED' if total_owner_errors==0 else 'OWNERSHIP_OR_COVERAGE_REFUSAL','witnesses':witnesses,'elapsedSeconds':time.monotonic()-started,'validatorSHA256':pc.sha(Path(__file__).read_bytes())})
    pc.dump(args.output,report)
    print(json.dumps({'status':report['status'],'output':str(args.output),'seconds':report['elapsedSeconds']}))
    return int(total_owner_errors!=0)


if __name__=='__main__':
    raise SystemExit(main())
