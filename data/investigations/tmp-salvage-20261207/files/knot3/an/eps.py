import csv,glob,os,sys,collections
# eps.py <vspdir> [pattern]: visible episodes per (sign, vertex): knot needles (+, knot<=15), other +, new inward (-, authored>-30)
for p in sorted(glob.glob(sys.argv[1]+'/'+(sys.argv[2] if len(sys.argv)>2 else '*')+'.events.csv')):
    ep=collections.defaultdict(list)
    for e in csv.DictReader(open(p)):
        if e['visible']!='1': continue
        try: a=float(e['authored_deg'])
        except ValueError: a=float('nan')
        if e['sign']=='-' and a<=-30: continue
        ep[(e['sign'],e['v'])].append((int(e['frame']),float(e['standoff_px']),e['contact'],e['phase'],float(e['knot_mm'])))
    for k,v in sorted(ep.items(),key=lambda x:-len(set(y[0] for y in x[1])))[:int(os.environ.get('TOP','6'))]:
        fs=[x[0] for x in v]; print('%-22s %s v%-4s %3d fr f%d-%d pk %.1f %s cont %s knot %.1f'%(os.path.basename(p)[:-11],k[0],k[1],len(set(fs)),min(fs),max(fs),max(x[1] for x in v),v[0][3],v[len(v)//2][2],v[0][4]))
