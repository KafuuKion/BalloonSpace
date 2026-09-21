p='Tests/BalloonCoreTests/UnifiedStaticTests.swift'
s=open(p).read()
Q = chr(34)*3

s = s.replace('''    private func strideSummary(_ balloon: SoftBalloon) -> String {
        let shape = UnifiedShapeEnergy(balloon: balloon, env: env, options: options())
        let cubes = shape.strides.reduce(0) { $0 + $1 * $1 * $1 }
        return "跨度表\\(shape.strides) Σs³=\\(cubes)"
    }''',
'''    private func strideSummary(_ balloon: SoftBalloon) -> String {
        let strides = balloon.bendingStrides
        let cubes = strides.reduce(0) { $0 + $1 * $1 * $1 }
        return "跨度表\\(strides) Σs³=\\(cubes)"
    }''')

old = '''        let shape = UnifiedShapeEnergy(balloon: balloon, env: env, options: options())
        let ci = try XCTUnwrap(balloon.regions.firstIndex { $0 === region })
        // U3a：不钉气嘴
        let result = relax(balloon, from: start)
        let solved = PolygonMath.signedArea(of: result.positions, indices: region.vertexIDs)
        let ratio = solved / legacy
        let gasTerm = UnifiedGasEnergy(region: region, regionIndex: ci, env: env,
                                       throat: UnifiedGasEnergy.oneEndedThroat(of: ci, in: balloon)?.region)
        let gasState = gasTerm.state(result.positions)'''
new = '''        let ci = try XCTUnwrap(balloon.regions.firstIndex { $0 === region })
        let standardArea = PolygonMath.signedArea(of: start, indices: region.vertexIDs)
        // U3a起不钉气嘴；U3d的摩尔数改为标定出来的n_std'
        let result = relax(balloon, from: start)
        let shape = result.bundle.shape
        let solved = PolygonMath.signedArea(of: result.positions, indices: region.vertexIDs)
        let ratio = solved / legacy
        let standardRatio = solved / standardArea
        let gasTerm = try XCTUnwrap(result.bundle.gas.first)
        let gasState = gasTerm.state(result.positions)'''
assert old in s; s=s.replace(old,new)

old = '''          A_std(腔)          = %.9e m²  A_std(腔+喉道) = %.9e m²
          legacy A_eq        = %.9e m²  (与A_std比 %.6f)
          新模型A_ref(1维)   = %.9e m²  lambda_ref = %.6f  (lambda_std = %.6f)
          统一解腔面积       = %.9e m²  (与legacy比 %.6f，偏差 %.4f%%)
          统一解腔+喉道面积  = %.9e m²  表压 %.3f Pa'''
new = '''          A_std(腔)          = %.9e m²  标准帧腔面积 = %.9e m²
          legacy A_eq        = %.9e m²  (与A_std比 %.6f)
          新模型A_ref(1维)   = %.9e m²  lambda_ref = %.6f  (lambda_std = %.6f)  参考缩放f = %.6f
          统一解腔面积       = %.9e m²  (与legacy比 %.6f，偏差 %.4f%%；与标准帧比 %.6f，偏差 %.4f%%)
          旋转体V = %.6e m³（标准帧V_std = %.6e m³）表压 %.3f Pa
          n_std'·R·T = %.6e J（legacy %.6e J，比 %.4f）'''
assert old in s; s=s.replace(old,new)

old = Q + ''', strideSummary(balloon), region.standardArea, gasTerm.standardArea,
                     legacy, legacy / region.standardArea,
                     shape.referenceArea[ci], shape.referenceLambda[ci], region.lambdaStd,
                     solved, ratio, (ratio - 1) * 100,
                     gasState.area, gasState.overpressure,'''
new = Q + ''', strideSummary(balloon), region.standardArea, standardArea,
                     legacy, legacy / region.standardArea,
                     shape.referenceArea[ci], shape.referenceLambda[ci], region.lambdaStd,
                     result.bundle.referenceScale,
                     solved, ratio, (ratio - 1) * 100, standardRatio, (standardRatio - 1) * 100,
                     gasState.volume, gasTerm.standardVolume, gasState.overpressure,
                     result.bundle.standardNRT, result.bundle.legacyNRT,
                     result.bundle.standardNRT / Swift.max(result.bundle.legacyNRT, 1e-30),'''
assert old in s; s=s.replace(old,new)

old = '''        XCTAssertEqual(shape.referenceArea[ci] / legacy, 1.0, accuracy: 0.005,
                       "一维参考平衡面积与legacy equilibriumArea不一致：先查V_max与D_ref口径，不动n")
        XCTAssertEqual(ratio, 1.0, accuracy: 0.005, "统一解收敛面积与legacy equilibriumArea差超过0.5%")'''
new = '''        // U3d用n_std'把标准帧标成平衡态，判据因此换成「与标准帧面积的偏差」（编排者口径），
        // 与legacy A_eq的比值同时报出来供四列并列。
        XCTAssertEqual(result.bundle.referenceScale, 1.0, accuracy: 0.005,
                       "n_std'下的一维参考缩放f应当就是1（标准帧即平衡）")
        XCTAssertEqual(standardRatio, 1.0, accuracy: 0.005, "统一解腔面积与标准帧面积差超过0.5%")'''
assert old in s; s=s.replace(old,new)

s = s.replace("            let hoop = UnifiedHoopEnergy(balloon: balloon, options: options())",
              "            let geo = UnifiedRevolutionGeometry(balloon: balloon, options: options())\n            let hoop = UnifiedHoopEnergy(geometry: geo, law: balloon.law)")

s = s.replace('''            let result = relax(balloon, from: start, forces: gravity, hardRows: hard,
                               hardViolation: hardViol, hoopShare: share)''',
'''            let result = relax(balloon, from: start, forces: gravity, hardRows: hard,
                               hardViolation: hardViol, hoopShare: share, empty: true)''')
open(p,'w').write(s)
print("ok")
