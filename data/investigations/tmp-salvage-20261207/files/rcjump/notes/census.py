import csv,glob,sys,os
# usage: census.py <vsp dir>... : outward / new inward visible frames over all cases
for d in sys.argv[1:]:
    fo=fi=0; po=pi=0
    for f in glob.glob(f'{d}/*.events.csv'):
        o=set();i=set()
        for r in csv.DictReader(open(f)):
            if r['visible']=='1':
                if r['sign']=='+': o.add(r['frame']); po=max(po,float(r['standoff_px']))
                elif float(r['authored_deg'])>-30: i.add(r['frame']); pi=max(pi,float(r['standoff_px']))
        fo+=len(o);fi+=len(i)
    print(os.path.basename(d.rstrip('/')),'outward',fo,'inward-new',fi)
