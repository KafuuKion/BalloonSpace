import Foundation

func fLoad(_ shape: String) throws -> BalloonMeshAsset {
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
    return try BalloonMeshAsset.load(try Data(contentsOf: url))
}

func fNum(_ v: Double) -> String { String(format: "%.8g", v) }

func fNeck(_ p: [Vector2], _ nz: NozzleIndices) -> (len: Double, root: Double, lip: Double, knot: Double) {
    let v = nz.vertices
    let lipA = nz.lips[0], lipB = nz.lips[1]
    let rootA = v[0], rootB = v[v.count - 1]
    let lipMid = (p[lipA] + p[lipB]) * 0.5
    let rootMid = (p[rootA] + p[rootB]) * 0.5
    return (lipMid.distance(to: rootMid), p[rootA].distance(to: p[rootB]),
            p[lipA].distance(to: p[lipB]), p[nz.knot[0]].distance(to: p[nz.knot[1]]))
}

for shape in ["round", "treble"] {
    let asset = try fLoad(shape)
    // 1) 实例化前（未经GasNetwork反推）
    let (regionsPre, _) = MeshInstantiation.makeRegions(chambers: asset.chambers, throats: asset.throats,
                                                       nozzle: asset.nozzle, positions: asset.keyframes.standard)
    let nozPre = regionsPre.first { $0.name == asset.nozzle.regionName }
    // 2) 实例化后（GasNetwork.init已经按邻腔压力反推）
    let (balloon, gas) = MeshInstantiation.makeBalloon(asset: asset)
    gas.syncRegions()
    balloon.refreshRegionGeometry()
    var options = SolverOptions()
    options.tensionScale = 1
    balloon.updateMasses(env: GasEnvironment.standardAir, options: options)
    guard let nzd = balloon.nozzle else { continue }
    let noz = balloon.regions[nzd.regionIndex]
    let chamber = balloon.regions[nzd.chamberIndex]
    print("=== \(shape) ===")
    print("nozzle region=\(nzd.regionIndex) name=\(noz.name) vertices=\(asset.nozzle.vertices) lips=\(asset.nozzle.lips) knot=\(asset.nozzle.knot)")
    print("thicknessScale=\(fNum(noz.thicknessScale)) (pre=\(fNum(nozPre?.thicknessScale ?? -1)))")
    print("tipThickening=\(asset.nozzle.tipThickening.map { "\($0)" } ?? "nil") edgeThicknessFactors=\(noz.edgeThicknessFactors)")
    print("lambdaStd: asset=\(fNum(nozPre?.lambdaStd ?? -1)) derived=\(fNum(noz.lambdaStd)) cap=\(fNum(noz.lambdaCap)) capRatio=\(noz.lambdaCapRatio.map { fNum($0) } ?? "nil")")
    print("chamber lambdaStd=\(fNum(chamber.lambdaStd)) thickness=\(fNum(chamber.thicknessScale)) pStd=\(fNum(chamber.membranePressure(atLambda: chamber.lambdaStd, law: balloon.law)))")
    print("tensionScale default=\(fNum(options.tensionScale))")
    // 逐边
    let rest = balloon.restPositions
    print("edges of nozzle (id, restLen_mm, stdLen_mm, impliedLambda, factor):")
    for e in noz.edgeIDs.sorted() {
        let j = balloon.nextVertex[e]
        let std = rest[e].distance(to: rest[j])
        let f = noz.edgeThicknessFactors[e] ?? 1
        print("  e=\(e)->\(j) rest=\(fNum(balloon.restEdgeLengths[e] * 1000)) std=\(fNum(std * 1000)) lam=\(fNum(std / balloon.restEdgeLengths[e])) factor=\(fNum(f))")
    }
    let geometry = UnifiedRevolutionGeometry(balloon: balloon, options: options)
    print("stations of nozzle (v, regionOfVertex, rStd_mm, r0_mm, lamStd_used, scale):")
    for s in geometry.stations where asset.nozzle.vertices.contains(s.center) {
        print("  v=\(s.center) region=\(s.regionIndex) rStd=\(fNum(s.standardRadius * 1000)) r0=\(fNum(s.restRadius * 1000)) lam=\(fNum(s.standardRadius / s.restRadius)) scale=\(fNum(s.scale)) pairing=\(s.pairing.rawValue)")
    }
    for v in asset.nozzle.vertices {
        print("  regionOfVertex[\(v)]=\(balloon.regionOfVertex[v]) edgeOwner[prev]=\(balloon.edgeOwner[balloon.prevVertex[v]]) edgeOwner[v]=\(balloon.edgeOwner[v]) station=\(geometry.stationOfVertex[v])")
    }
    // 关键帧的颈读数
    for (name, frame) in [("deflated", asset.keyframes.deflated), ("standard", asset.keyframes.standard), ("max", asset.keyframes.max)] {
        let r = fNeck(frame, asset.nozzle)
        print("keyframe \(name): len=\(fNum(r.len * 1000))mm root=\(fNum(r.root * 1000))mm lip=\(fNum(r.lip * 1000))mm knot=\(fNum(r.knot * 1000))mm")
    }
    // 关键帧的腔面积与气量
    for (name, frame) in [("deflated", asset.keyframes.deflated), ("standard", asset.keyframes.standard), ("max", asset.keyframes.max)] {
        var a = 0.0
        for r in balloon.regions where !r.isThroat { a += Swift.max(PolygonMath.signedArea(of: frame, indices: r.vertexIDs), 0) }
        print("keyframe \(name): chamberArea=\(fNum(a))")
    }
    print("gas: standardMoles=\(fNum(gas.standardMoles)) maxMoles=\(fNum(gas.maxMoles)) current=\(fNum(gas.totalMoles))")
    print("knotWidthRatio=\(fNum(nzd.knotWidthRatio)) tipWidthRatio=\(fNum(nzd.tipWidthRatio)) referenceRootWidth=\(fNum(nzd.referenceRootWidth * 1000))mm rootA=\(nzd.rootA) rootB=\(nzd.rootB)")
}
