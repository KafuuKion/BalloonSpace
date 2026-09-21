import json,sys
for b in json.load(open(sys.argv[1])):
    print('shape',b['shape'],'s',b['s'])
    for st in b['states']:
        print('  %-8s steps=%2d res=%.3g dp=%9.1f f=%.4f A=%.5f lamMaxU=%.3f | len=%.3f root=%.3f lip=%.3f knot=%.3f'%(
          st['state'],st['relaxSteps'],st['solverResidualN'],st['deltaPPa'],st['referenceScale'],st['chamberAreaM2'],st['maxLambdaUnified'],
          st['neckLengthMM'],st['rootWidthMM'],st['lipWidthMM'],st['knotWidthMM']))
        print('     hoop: '+'  '.join('v%d r0=%.2f r=%.2f lam=%.3f%s'%(s['vertex'],s['restRadiusMM'],s['radiusMM'],s['hoopLambda'],'*' if s['isNeckVertex'] else '') for s in st['neckStations']))
        print('     edge: '+'  '.join('%d->%d l0=%.2f l=%.2f lam=%.3f sc=%.2g%s'%(e['edge'],e['to'],e['restMM'],e['lengthMM'],e['lambda'],e['scale'],'*' if e['isNeckEdge'] else '') for e in st['neckEdges']))
