#!/usr/bin/env python3
"""Prepare separate per-logical-vertex GPU impulses for every omitted contributor."""
from pathlib import Path
from fractions import Fraction as Q
import argparse
import json
import struct
import prepare_current as pc


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version',choices=[pc.VERSION],required=True)
    parser.add_argument('--prepared',type=Path,default=pc.ROOT/'prepared/current-v1-final')
    parser.add_argument('--output',type=Path,default=pc.ROOT/'prepared/impulses')
    args=parser.parse_args()
    pc.require(args.output.resolve().is_relative_to((pc.ROOT/'prepared').resolve()) and not args.output.exists(),'impulse-output-boundary')
    pc.verify_packet()
    census={x['frame']:x for x in json.loads((pc.PAYLOAD/'CURRENT-FIXTURE-CENSUS.json').read_text())}
    records=[]
    # Validate inputs before output allocation.
    for frame in pc.FRAMES:
        directory=args.prepared/f'frame-{frame:04d}'
        manifest=json.loads((directory/'manifest.json').read_text())
        b=(directory/'omitted-impulse-controls.json').read_bytes()
        pin=manifest['files']['omitted-impulse-controls.json']
        pc.require(pc.sha(b)==pin['sha256'] and len(b)==pin['bytes'],'impulse-control-pin')
        _,g,_,proofs,_=pc.validate(frame,census[frame])
        controls=json.loads(b)
        queries=[];expected=[]
        for control in controls:
            pi=control['patch'];vertex=control['logicalVertex']
            ideal=tuple(map(Q,control['canonical']))
            fp=tuple(pc.f32(x) for x in ideal)
            synthetic=[(int(i==vertex),0,0) for i in range(1418)]
            sample=pc.lookup(tuple(map(Q,fp)),proofs[pi],synthetic)
            pc.require(sample['fields'][0]>0,'rounded-impulse-support')
            queries.append(struct.pack('<2f2I',*fp,pi,vertex))
            expected.append(pc.json_exact({'patch':pi,'logicalVertex':vertex,'drawIndex':g['logicalToDraw'][vertex],'point':fp,'idealCanonical':ideal,'idealImpulse':'1/3',**sample}))
        pc.require(sorted(x['logicalVertex'] for x in expected)==sorted(g['omitted']),'complete-omitted-impulses')
        records.append((frame,b''.join(queries),expected))
    args.output.mkdir()
    receipt=[]
    for frame,b,expected in records:
        d=args.output/f'frame-{frame:04d}';d.mkdir()
        (d/'impulses.bin').write_bytes(b);pc.dump(d/'impulse-oracle.json',expected)
        manifest={'schema':'current-fixture-omitted-impulses/1','frame':frame,'sourceIdentity':pc.SOURCE,'queryCount':len(expected),'queryStride':16,'queryLayout':'float2 binary32 canonical,uint patch,uint logicalImpulseVertex','fieldOverride':'float4(vertex==logicalImpulseVertex?1:0,0,0,0)','liveOwnerAuthority':False,'files':{p.name:{'bytes':p.stat().st_size,'sha256':pc.sha(p.read_bytes())} for p in d.iterdir()}}
        pc.dump(d/'manifest.json',manifest);receipt.append({'frame':frame,'queries':len(expected),'manifestSHA256':pc.sha((d/'manifest.json').read_bytes())})
    pc.dump(args.output/'receipt.json',{'schema':'current-fixture-omitted-impulses/1','frames':receipt,'queryCount':sum(x['queries'] for x in receipt),'GPUExecuted':False,'scriptSHA256':pc.sha(Path(__file__).read_bytes())})
    print(json.dumps({'queryCount':sum(x['queries'] for x in receipt),'output':str(args.output)}))


if __name__=='__main__':main()
