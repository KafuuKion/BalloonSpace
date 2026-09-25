"""SSF-Q67 batch: the seven-asset table of the README from ../assets/<shape>.cert.json (Swift certifier, product rules),
../assets/<shape>.pycert.json (Python certifier) and ../results/lf0c.json. Writes ../results/assets-table.md and
../results/assets-table.json."""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
SEVEN = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut']


def main():
    lf = {r['shape']: r for r in json.load(open(os.path.join(BASE, 'results', 'lf0c.json')))}
    rows = []
    for s in SEVEN:
        c = json.load(open(os.path.join(BASE, 'assets', s + '.cert.json')))
        p = json.load(open(os.path.join(BASE, 'assets', s + '.pycert.json')))
        k = c['checks']
        c12 = k['C12']
        tc = c12['triangleClasses']
        un = c12['upperNeck']
        g = lf[s]
        rows.append(dict(
            shape=s, swiftFailed=c['failed'], swiftC2=c['passedAllWithC2'], pythonFailed=p['failed'], pythonC2=p['passedAllWithC2'],
            nMaxOverStd=g.get('nMaxOverStd'), nMaxOverStdNoNeck=g.get('nMaxOverStdNoNeck'), nMaxOverStd1x=g.get('nMaxOverStd1x'),
            dPmaxKPa=g.get('dPmaxKPa'), lambda1=g.get('lambda1'),
            upperNeckMm=un['length_mm_N_M_MSSF'], eL=un['eL'], eW50=un['eW']['q50'], eW75=un['eW']['q75'], eWroot=un['eW']['root'],
            eLneckMain=c12['neckMain']['eL'], eW50neckMain=c12['neckMain']['eW']['4'],
            classDev={n: tc[n]['devFromLREF'] for n in tc}, tieMax=c12['knotTriangleMaxStretch'], tieBound=c12['knotTriangleMaxBound'],
            turnIncrease=c12['turnIncreaseMaxDeg'], turnAbs=c12['turnAbsMaxDeg'], chainJump=c12['chainJump'], chainJumpRatio=c12['chainJumpRatio'],
            widthSteps=un['widthStepRatios'], flare=un['rootGrowthOverQ50Growth'], netOverMSSF=c12['netAreaOverMSSF'],
            c8NetDev=k['C8']['netRatioRelDev'], c11Dev=k['C11']['maxDevRelA1'], c1MinChord=k['C1']['NM']['minChordAreaRatio'],
            holeRings=c12['holeRings'], body269DevFromOne=c12['body269DevFromOne'], bodyResidual=c12['bodySimilarityResidualRelA1'],
            body269Gated=c12['body269Gated'], overLambdaMax=c12['overLambdaMax']))
    json.dump(rows, open(os.path.join(BASE, 'results', 'assets-table.json'), 'w'), indent=1)
    L = []
    L.append('|形状|认证Swift/Python|n_max/n_std（无颈部项/1.x）|ΔP_max kPa|269上颈长N→max mm（等比）|e_L|e_W 50%站|e_W 75%站|颈根e_W|neck_main e_L|')
    L.append('|---|---|---|---|---|---|---|---|---|---|')
    for r in rows:
        cert = ('过' if not r['swiftFailed'] and r['swiftC2'] else '败' + ','.join(r['swiftFailed'])) + '/' + ('过' if not r['pythonFailed'] and r['pythonC2'] else '败' + ','.join(r['pythonFailed']))
        nm = '无' if r['nMaxOverStd'] is None else '%.2f（%.2f/%s）' % (r['nMaxOverStd'], r['nMaxOverStdNoNeck'], '%.2f' % r['nMaxOverStd1x'] if r['nMaxOverStd1x'] else '无')
        dp = '无' if r['dPmaxKPa'] is None else '%.1f' % r['dPmaxKPa']
        u = r['upperNeckMm']
        L.append('|%s|%s|%s|%s|%.1f→%.1f（%.1f）|%+.3f|%+.3f|%+.3f|%+.3f|%+.3f|' % (r['shape'], cert, nm, dp, u[0], u[1], u[2], r['eL'], r['eW50'], r['eW75'], r['eWroot'], r['eLneckMain']))
    L.append('')
    L.append('|形状|主体|耳朵与杆|颈圈过渡带|颈身|扎紧段斜坡|结块三角最大（上限）|转角增加/绝对值°|chainJump（对等比）|上颈相邻站宽比|颈根增长/50%站增长|净面积/M_SSF|C8面积差|C11差/a1|C1弦最小面积比|')
    L.append('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|')
    for r in rows:
        d = r['classDev']
        f = lambda n: '%+.4f' % d[n] if n in d else '无'
        L.append('|%s|%s|%s|%s|%s|%s|%.3f（%.4f）|%.1f/%.1f|%.2f（%.2f倍）|%s|%.2f|%.4f|%.1e|%.1e|%.3f|' % (
            r['shape'], f('body'), f('earStem'), f('band'), f('neck'), f('ramp'), r['tieMax'], r['tieBound'], r['turnIncrease'], r['turnAbs'],
            r['chainJump'], r['chainJumpRatio'], '、'.join('%.2f' % x for x in r['widthSteps']), r['flare'], r['netOverMSSF'], r['c8NetDev'],
            r['c11Dev'], r['c1MinChord']))
    # review S4 and S5: body term of C12 and the stretch against lambda_max (report only)
    L.append('')
    L.append('|形状|主体269尺度-1|主体相似残差/a1|主体项作门|外环与孔环边最大/λ_max|超λ_max的边（起点、拉伸、Δ非零）|三角最大/λ_max|超λ_max的三角（按类）|各类三角最大|')
    L.append('|---|---|---|---|---|---|---|---|---|')
    for r in rows:
        o = r['overLambdaMax']
        edges = '、'.join('e%d %.3f%s' % (e['edge'], e['stretch'], '（Δ）' if e['neckDeltaNonzero'] else '') for e in o['edgesOver']) or '无'
        tri = '、'.join('%s %d' % (k, v) for k, v in o['trianglesOverByClass'].items() if v) or '无'
        by = '、'.join('%s %.3f' % (k, v) for k, v in o['triangleStretchMaxByClass'].items())
        L.append('|%s|%.1e|%.1e|%s|%.4f|%s|%.4f|%s|%s|' % (r['shape'], r['body269DevFromOne'], r['bodyResidual'], '是' if r['body269Gated'] else '否（有孔，只报告）',
                                                     o['edgeStretchMaxOverLambdaMax'], edges, o['triangleStretchMaxOverLambdaMax'], tri, by))
    open(os.path.join(BASE, 'results', 'assets-table.md'), 'w').write('\n'.join(L) + '\n')
    print('\n'.join(L))


if __name__ == '__main__':
    main()
