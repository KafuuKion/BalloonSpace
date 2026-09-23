import sys,json
for line in sys.stdin:
  if not line.startswith('{'): print(line.rstrip()); continue
  r=json.loads(line); f=lambda dct:{k:(round(v,3) if isinstance(v,float) else v) for k,v in dct.items()}
  print(r['shape'],'s0M %.4f'%r['s0M'],'rampD',f(r['rampD']),'\n   rampM',f(r['rampM']),'refit',r.get('refit') and f(r['refit']))
  for t in 'DM':
    x=r[t]; print(' ',t,'net %.4f'%x['netRatio'],'hole',x['holeRatio'] and round(x['holeRatio'],4),'minTri(runtime) %.3f neg %d | formula %.3f neg %d | mvcDev %.2f | cross %d gap %.3f gap5 %.3f triRatioMin %.4f bodyRMS %.1e nFar %d'%(x['minTri_mm2'],x['nNeg'],x['minTriFormula_mm2'],x['nNegFormula'],x['mvcVsFormula_mm'],x['crossings'],x['gap_mm'],x['gap5_mm'],x['triRatioMin'],x['bodySimRMS_mm'],x['nFar']))
    print('    neck',f(x['neck']))
  print('  N neck',f(r['N']['neck']),'\n  N@Mjoin',f(r['N']['neckAtMjoin']))
  print('  M269',f(r['M']['neck269']))
  print('  pathDN %.3f pathNM %.3f replayCross %d mono %s'%(r['pathMin_DN_mm2'],r['pathMin_NM_mm2'],r['replay21_maxCrossings'],r['replay_netAreaMonotone']))
