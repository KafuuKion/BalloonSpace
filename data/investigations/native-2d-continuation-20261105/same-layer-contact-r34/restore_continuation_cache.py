"""Restore one conserved R35–R41 cache into an absent root without rebuilding."""
from pathlib import Path
import argparse,hashlib,json,os,stat,tarfile
H=Path(__file__).resolve().parent
ROOT=next(p for p in H.parents if (p/'Package.swift').exists())
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
def restore(cache,target):
    receipt=json.loads((H/'CONTINUATION-CACHE-CONSERVATION.json').read_text())
    carrier=ROOT/receipt['carrier'];inventory=ROOT/receipt['inventory']
    assert sha(carrier)==receipt['carrierSHA256'] and sha(inventory)==receipt['inventorySHA256']
    index=json.loads(inventory.read_text());assert cache in index['originalRoots']
    assert not target.exists(), 'No-clobber target must be absent'
    wanted={r['member']:r for r in index['members']}
    selected=[r for r in wanted.values() if r['cache']==cache];assert selected
    with tarfile.open(carrier,'r:xz') as archive:
        members=archive.getmembers();assert len(members)==len(wanted) and {m.name for m in members}==set(wanted)
        target.mkdir(parents=True)
        for member in members:
            row=wanted[member.name]
            assert member.isfile() and member.size==row['bytes'] and member.mode==row['mode']
            assert not Path(row['relative']).is_absolute() and '..' not in Path(row['relative']).parts
            if row['cache']!=cache:continue
            p=target/row['relative'];p.parent.mkdir(parents=True,exist_ok=True)
            with archive.extractfile(member) as src,p.open('xb') as dst:
                while chunk:=src.read(2**20):dst.write(chunk)
            os.chmod(p,row['mode']);os.utime(p,ns=(row['mtimeNS'],row['mtimeNS']))
            st=p.stat();assert sha(p)==row['sha256'] and st.st_size==row['bytes']
            assert stat.S_IMODE(st.st_mode)==row['mode'] and st.st_mtime_ns==row['mtimeNS']
    return {'cache':cache,'target':str(target),'verifiedMembers':len(selected),'originalRoot':index['originalRoots'][cache]}
if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--cache',required=True);parser.add_argument('--target',type=Path,required=True)
    args=parser.parse_args();print(json.dumps(restore(args.cache,args.target)))
