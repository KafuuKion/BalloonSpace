#!/usr/bin/env python3
import datetime, hashlib, json, pathlib, struct, subprocess, sys
root=pathlib.Path(__file__).resolve().parents[3]
evidence=pathlib.Path(__file__).resolve().parent
tag=sys.argv[1]
binary=pathlib.Path('/tmp/boundary-projection-build/release/boundaryprobe')
trace=evidence/'raw'/(tag+'.ndjson.path')
header=evidence/'raw'/(tag+'.ndjson')
output=evidence/(tag+'-audit.json')
command=[str(binary),str(root),'audit',str(output),str(trace),str(header)]
record={'command':command,'startedUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'binarySHA256':hashlib.sha256(binary.read_bytes()).hexdigest(),'traceSHA256':hashlib.sha256(trace.read_bytes()).hexdigest()}
p=subprocess.run(command,cwd=root,capture_output=True,text=True)
record.update(exit=p.returncode,stdout=p.stdout,stderr=p.stderr,finishedUTC=datetime.datetime.now(datetime.timezone.utc).isoformat())
(evidence/(tag+'-audit-execution.json')).write_text(json.dumps(record,indent=2)+'\n')
print(p.stdout or p.stderr)
if p.returncode:raise SystemExit(p.returncode)
if len(sys.argv)>2 and sys.argv[2]=='red':
    source=bytearray(trace.read_bytes())
    _,count,n=struct.unpack_from('<QII',source,0)
    second=16+n*16
    a=struct.unpack_from('<dd',source,second+45*16);b=struct.unpack_from('<dd',source,second+46*16)
    struct.pack_into('<dd',source,second,0.5*(a[0]+b[0]),0.5*(a[1]+b[1]))
    red=evidence/'raw'/(tag+'-deliberate-crossing.path')
    red.write_bytes(source[:16+count*n*16])
    command=[str(binary),str(root),'audit',str(evidence/(tag+'-red-result.json')),str(red),str(header)]
    p=subprocess.run(command,cwd=root,capture_output=True,text=True)
    result={'command':command,'exit':p.returncode,'stdout':p.stdout,'stderr':p.stderr,
            'expectedRejected':p.returncode==2 and 'audit continuous contact' in p.stderr,
            'mutation':'second stored state: point0 placed exactly on remote edge45-46; all other points untouched',
            'binarySHA256':record['binarySHA256'],'traceSHA256':hashlib.sha256(red.read_bytes()).hexdigest()}
    (evidence/(tag+'-red-execution.json')).write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))
    if not result['expectedRejected']:raise SystemExit(3)
