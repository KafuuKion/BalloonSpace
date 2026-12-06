# fam.py <base vsp> <new vsp>: knot-needle frames (visible outward within 15 mm of the knot) per family and largest scene changes
import csv,glob,os,sys,collections
FAMS=['round','heart','donut','bunny','notes','rabbit-cookie','treble']
def load(d):
    r=collections.Counter(); pk=collections.defaultdict(float)
    for p in glob.glob(os.path.join(d,'*.events.csv')):
        name=os.path.basename(p)[:-11]
        fam=next(f for f in sorted(FAMS,key=len,reverse=True) if name.startswith(f+'-'))
        k=(fam,name[len(fam)+1:]); fr=set()
        for e in csv.DictReader(open(p)):
            if e['visible']=='1' and e['sign']=='+' and float(e['knot_mm'])<=15:
                fr.add(int(e['frame'])); pk[k]=max(pk[k],float(e['standoff_px']))
        r[k]=len(fr)
    return r,pk
b,bp=load(sys.argv[1]); g,gp=load(sys.argv[2])
fam=collections.defaultdict(lambda:[0,0])
for k in set(b)|set(g): fam[k[0]][0]+=b[k]; fam[k[0]][1]+=g[k]
print(' '.join('%s %d->%d'%(f,x,y) for f,(x,y) in sorted(fam.items())))
for k in sorted(set(b)|set(g), key=lambda k: -abs(b[k]-g[k]))[:8]: print('  %-14s %-8s %4d -> %4d  peak %.1f -> %.1f'%(k[0],k[1],b[k],g[k],bp[k],gp[k]))
