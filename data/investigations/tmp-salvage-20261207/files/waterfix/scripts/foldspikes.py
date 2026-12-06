import csv, sys, os
vsp, outl = sys.argv[1], sys.argv[2]
for fam in ['round','heart','treble','notes','donut','bunny','rabbit-cookie']:
    for kind in ['water','air']:
        name=f"{fam}-{kind}"
        ev=os.path.join(vsp,name+'.events.csv')
        if not os.path.exists(ev): continue
        folds=set()
        fp=os.path.join(outl,name+'.folds.txt')
        if os.path.exists(fp): folds={int(x) for x in open(fp).read().split()}
        vis={}
        for e in csv.DictReader(open(ev)):
            if e['visible']=='1':
                f=int(e['frame']); vis.setdefault((e['phase']),set()).add(f)
                if f in folds: print(f"  {name} fold-frame spike f{f} v{e['v']} {e['sign']} {e['standoff_px']} px phase {e['phase']}")
        allvis=set().union(*vis.values()) if vis else set()
        print(name, 'fold frames', len(folds), 'visible frames by phase', {k:len(v) for k,v in sorted(vis.items())}, 'visible in fold frames', len(allvis & folds), 'within 3 frames after a fold', len({f for f in allvis if any(0<=f-g<=3 for g in folds)}))
