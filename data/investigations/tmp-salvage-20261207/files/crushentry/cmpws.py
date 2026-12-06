# cmpws.py <offdir> <ondir>: per-case diff of wsweep rows incl. visible spikes (windowsweep/tools/summ.py --rows)
import csv, io, subprocess, sys, os
S=os.path.expandvars('$TMPDIR/balloonspace-claude/windowsweep/tools/summ.py')
def load(d):
    out=subprocess.run(['python3',S,d,'--rows'],capture_output=True,text=True).stdout
    return {(r['family'],r['motion'],r['dir'],r['height'],r['g'],r['D']):r for r in csv.DictReader(io.StringIO(out))}
a=load(sys.argv[1]); b=load(sys.argv[2])
cols=['throws','drops','failed','layerEnd','popMax_mm','pushMax_mm','areaMin','returnFrame','selfXMax','vout','vpk','vin','vipk']
diff=[k for k in a if k in b and any(a[k][c]!=b[k][c] for c in cols)]
print(f"{len(a)} cases, {len(diff)} differ")
def s(r): return f"pop {float(r['popMax_mm']):6.1f} area {float(r['areaMin']):.3f} {r['layerEnd']:6} thr {r['throws']:>3} drop {r['drops']:>3} selfX {r['selfXMax']:>2} spk out {r['vout']}/{float(r['vpk']):.1f} in {r['vin']}/{float(r['vipk']):.1f}"
for k in sorted(diff): print(f"{' '.join(k):36} | {s(a[k])} | {s(b[k])}")
for n,d in (('off',a),('on',b)):
    V=[r for r in d.values()]
    print(n,'cases with visible out spikes',sum(int(r['vout'])>0 for r in V),'frames',sum(max(0,int(r['vout'])) for r in V),'pk',max(float(r['vpk']) for r in V),
          '| in',sum(int(r['vin'])>0 for r in V),'frames',sum(max(0,int(r['vin'])) for r in V),'pk',max(float(r['vipk']) for r in V),
          '| pop>=60',sum(float(r['popMax_mm'])>=60 for r in V),'area<0.5',sum(float(r['areaMin'])<0.5 for r in V),
          'throws',sum(int(r['throws']) for r in V),'drops',sum(int(r['drops']) for r in V),'fails',sum(r['failed']=='1' for r in V))
