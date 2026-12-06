import sys,csv,glob,os,collections
sys.path.insert(0,os.path.join(os.path.dirname(os.path.abspath(__file__)),'../tools'))
from bsol import read
# roles.py <vsdir>: knot-needle frames (visible +, knot_mm<=15) by role of the peak vertex (per frame max standoff)
vs=sys.argv[1]
FAMS=['round','heart','donut','bunny','notes','rabbit-cookie','treble']
roleF=collections.Counter(); roleW=collections.Counter(); per=collections.defaultdict(collections.Counter)
nzc={}
for path in sorted(glob.glob(vs+'/vsp/*.events.csv')):
    name=os.path.basename(path)[:-11]; fam=next(f for f in sorted(FAMS,key=len,reverse=True) if name.startswith(f+'-'))
    if fam not in nzc:
        b=open(vs+'/ol/'+name+'.bsol','rb').read(64)
        import struct; n=struct.unpack_from('<i',b,12)[0]; nzc[fam]=list(struct.unpack_from('<%di'%n,b,16))
    nz=nzc[fam]; names=['rootA','knotA','lipA','lipB','knotB','rootB']
    best={}
    for e in csv.DictReader(open(path)):
        if e['visible']!='1' or e['sign']!='+' or float(e['knot_mm'])>15: continue
        f=int(e['frame']); st=float(e['standoff_px'])
        if f not in best or st>best[f][0]: best[f]=(st,int(e['v']),e['contact']!='0')
    for f,(st,v,c) in best.items():
        if v in nz: r=names[nz.index(v)]
        else:
            # offset from roots along index (approx, assumes contiguous indexing around 0)
            L=10**6
            da=(nz[0]-v); db=(v-nz[-1])
            r='neckA' if 0<da<40 else ('neckB' if 0<db<40 else 'other')
        roleF[r]+=1; per[name][r]+=1
        if c: roleW[r]+=1
tot=sum(roleF.values())
print('knot-needle frames',tot,' by peak-vertex role (window-contact frames):')
for r,n in roleF.most_common(): print('  %-6s %5d (%d at window)'%(r,n,roleW[r]))
for k,c in sorted(per.items(),key=lambda x:-sum(x[1].values()))[:20]: print('  ',k,dict(c))
