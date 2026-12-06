import csv,sys
# spk.py file : compact visible spike list after 'before' phase (authored clefts excluded for inward): frame sign v:px
out=[]
for e in csv.DictReader(open(sys.argv[1])):
    if e['visible']=='1' and e['phase']!='before':
        try: a=float(e['authored_deg'])
        except ValueError: a=float('nan')
        if e['sign']=='-' and a<=-30: continue
        out.append(f"{e['frame']}{e['sign']}v{e['v']}:{float(e['standoff_px']):.1f}")
print(len(out),' '.join(out[:30]))
