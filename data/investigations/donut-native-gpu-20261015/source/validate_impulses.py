#!/usr/bin/env python3
"""Bounded exact CPU comparison of per-omitted-logical-vertex GPU impulses."""
from pathlib import Path
from fractions import Fraction as Q
import argparse
import json
import math
import struct
import prepare_current as pc


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--prepared',type=Path,required=True)
    p.add_argument('--raw',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    args=p.parse_args()
    pc.require(args.output.resolve().is_relative_to((pc.ROOT/'prepared').resolve()) and not args.output.exists(),'impulse-validator-output-boundary')
    manifest=json.loads((args.prepared/'manifest.json').read_text())
    pc.require(manifest['schema']=='current-fixture-omitted-impulses/1' and manifest['sourceIdentity']==pc.SOURCE,'impulse-schema')
    for name,pin in manifest['files'].items():
        b=(args.prepared/name).read_bytes();pc.require(len(b)==pin['bytes'] and pc.sha(b)==pin['sha256'],'impulse-input-pin')
    expected=json.loads((args.prepared/'impulse-oracle.json').read_text())
    data=args.raw.read_bytes();pc.require(len(data)==len(expected)*80,'impulse-readback-count')
    result={'schema':'current-fixture-omitted-impulse-oracle/1','frame':manifest['frame'],'queryCount':len(expected),'rawSHA256':pc.sha(data),'oracleManifestSHA256':pc.sha((args.prepared/'manifest.json').read_bytes()),'nonfiniteQueries':0,'GPURefusals':0,'ownershipMismatches':0,'nonpositiveImpulseQueries':0,'maximumAbsoluteError':{'UVx':0.,'UVy':0.,'impulse':0.,'shape':0.,'distance':0.},'witnesses':[],'liveOwnerAuthority':False,'fieldToleranceSpecified':False,'validatorSHA256':pc.sha(Path(__file__).read_bytes())}
    for i,e in enumerate(expected):
        x=struct.unpack_from('<20f',data,80*i)
        finite=all(math.isfinite(z) for z in x)
        mismatch=(x[10]!=e['source'] or x[11]!=e['atlas'])
        result['nonfiniteQueries']+=int(not finite);result['GPURefusals']+=int(x[13]!=0);result['ownershipMismatches']+=int(mismatch);result['nonpositiveImpulseQueries']+=int(x[6]<=0)
        if not finite or mismatch or x[13]!=0 or x[6]<=0:
            if len(result['witnesses'])<12:result['witnesses'].append({'query':i,'logicalVertex':e['logicalVertex'],'CPUOwner':[e['source'],e['atlas']],'GPUOwner':[x[10],x[11]],'GPUError':x[13],'impulse':x[6]})
        if finite:
            for label,actual,oracle in zip(result['maximumAbsoluteError'],[x[4],x[5],x[6],x[7],x[8]],[*e['uv'],*e['fields']]):
                result['maximumAbsoluteError'][label]=max(result['maximumAbsoluteError'][label],float(abs(Q(actual)-Q(oracle))))
    error=sum(result[k] for k in ['nonfiniteQueries','GPURefusals','ownershipMismatches','nonpositiveImpulseQueries'])
    result['status']='OMITTED_IMPULSE_OWNERSHIP_PASS_ERRORS_MEASURED' if not error else 'IMPULSE_REFUSAL'
    pc.dump(args.output,result)
    print(json.dumps(result))
    return int(error!=0)


if __name__=='__main__':raise SystemExit(main())
