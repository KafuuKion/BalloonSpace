import os,sys,numpy as np
os.environ.setdefault('EXT','1')
exec(open(os.environ['TMPDIR']+'/hsb-c/hsb_final.py').read().split("if __name__")[0])
for sh in ['treble','donut']:
    lo,hi=0.05,1.0
    for _ in range(18):
        mid=0.5*(lo+hi); r=run(sh,mid,1.5,refit=True)
        if r['M']['triRatioMin']>=0.999: hi=mid
        else: lo=mid
    r=run(sh,hi,1.5,refit=True); m=r['M']
    print(sh,'rho_h(J>=1)=%.4f'%hi,'hole %.4f net %.4f minTri %.3f neg %d cross %d gap5 %.3f pathNM %.3f replay %d triRatioMin %.4f'%(m['holeRatio'],m['netRatio'],m['minTri_mm2'],m['nNeg'],m['crossings'],m['gap5_mm'],r['pathMin_NM_mm2'],r['replay21_maxCrossings'],m['triRatioMin']))
