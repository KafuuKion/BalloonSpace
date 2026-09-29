#!/usr/bin/env python3
"""Build and test reanchoring all 35 failed red patches for World.swift."""

from difflib import unified_diff
from pathlib import Path
import subprocess
import shutil

PROTOTYPE = Path("~/Documents/Dev/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype")
REGISTRY = PROTOTYPE / "phase3-integration-bfd-2026-09-24/math"
WORLD_PATH = PROTOTYPE / "World.swift"

def replace_once(source: str, before: str, after: str, name: str) -> str:
    count = source.count(before)
    if count != 1:
        raise RuntimeError(f"{name}: expected 1 occurrence of {before!r}, found {count}")
    return source.replace(before, after, 1)

def scoped(source: str, start: str, end: str, before: str, after: str, name: str) -> str:
    a = source.index(start)
    b = source.index(end, a + len(start))
    section = source[a:b]
    return source[:a] + replace_once(section, before, after, name) + source[b:]

def mutate(name: str, source: str) -> str:
    if name == "R4":
        # seed照常计算，但Newton从x0出发（z=x0）
        return replace_once(source,
            "            if let found = seed.z {\n                z = found\n",
            "            if seed.z != nil {\n                z = x0\n",
            name)

    if name == "R6":
        # 段失败时先把外部几何时间与偏移写成W1再拆分（部分提交）
        return replace_once(source,
            "            splits.append(record.reason)\n",
            "            obstacleTime = record.time + record.h\n            obstacleOffsets = record.obstacleOffsetsEnd\n            splits.append(record.reason)\n",
            name)

    if name == "R7":
        # advance不切段（关键帧时刻表取空）
        return replace_once(source,
            "        let cuts = interiorKeyframeTimes(from: time, to: time + h)\n",
            "        let cuts: [Double] = []\n",
            name)

    if name == "R10":
        # 接受时的完整时空路径CCD失效
        return replace_once(source,
            "        if let event = earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements, external: w0) {\n",
            "        if false, let event = earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements, external: w0) {\n",
            name)

    if name == "R11":
        # 接受时的三角形检查阈值改为0
        return replace_once(source,
            "        for b in selected where bodies[b].kernel.feasiblePredictionScale(positions: x0[b], displacements: zip(x[b], x0[b]).map { $0 - $1 }) < 1.0 {\n",
            "        for b in selected where bodies[b].kernel.feasiblePredictionScale(positions: x0[b], displacements: zip(x[b], x0[b]).map { $0 - $1 }) < 0.0 {\n",
            name)

    if name == "R13":
        # 接受检查跳过整个终点检查
        return replace_once(source,
            "        if let violation = endStateViolation(x, external: w1, bodyIndices: bodyIndices) { return ((violation, nil), 0, nil) }\n",
            "        if false, let violation = endStateViolation(x, external: w1, bodyIndices: bodyIndices) { return ((violation, nil), 0, nil) }\n",
            name)

    if name == "R15":
        # 拆分的第二半段用整段h
        return replace_once(source,
            "            return advancePiece(h: 0.5 * h, gravity: gravity, splitDepth: splitDepth + 1,\n                                until: until, onSeedInfeasible: onSeedInfeasible,\n                                segments: &segments, splits: &splits, failed: &failed,\n                                seedDeferralRetries: &seedDeferralRetries, extraSegmentsRemaining: &extraSegmentsRemaining)\n",
            "            return advancePiece(h: h, gravity: gravity, splitDepth: splitDepth + 1,\n                                until: until, onSeedInfeasible: onSeedInfeasible,\n                                segments: &segments, splits: &splits, failed: &failed,\n                                seedDeferralRetries: &seedDeferralRetries, extraSegmentsRemaining: &extraSegmentsRemaining)\n",
            name)

    if name == "R18":
        # Newton之后先把速度(x-x0)/h写回World
        return scoped(source, "    mutating func advanceSegment(", "        let polyline =",
            "        let x = x0.indices.map { b in\n            x0[b].indices.map { trial.bodies[b].kernel.state.inverseMasses[$0] > 0.0 ? solution.positions[b][$0] : x0[b][$0] }\n        }\n",
            "        let x = x0.indices.map { b in\n            x0[b].indices.map { trial.bodies[b].kernel.state.inverseMasses[$0] > 0.0 ? solution.positions[b][$0] : x0[b][$0] }\n        }\n        for b in bodies.indices { for p in bodies[b].kernel.state.velocities.indices where bodies[b].kernel.state.inverseMasses[p] > 0.0 { bodies[b].kernel.state.velocities[p] = (x[b][p] - x0[b][p]) / h } }\n",
            name)

    if name == "R34":
        # insertWindow把新对直接记为已加入（任务要求的「不延迟直接加入」）
        return replace_once(source,
            "        for b in bodies.indices { pairAdmitted[b].append(false) }\n",
            "        for b in bodies.indices { pairAdmitted[b].append(true) }\n",
            name)

    if name == "R39":
        # 终点合法性检查不跳过延迟对
        return scoped(source, "    func endStateViolation(", "    func particleOwner(",
            "            for b in selected where pairAdmitted[b][k] {\n",
            "            for b in selected where pairAdmitted[b][k] || true {\n",
            name)

    if name == "R41":
        # 不试折线，只看直弦（首批规则）
        return replace_once(source,
            "        if polyline.isEmpty { return (chord, 0, chord) }\n",
            "        if true { return (chord, 0, chord) }\n",
            name)

    if name == "R42":
        # 折线逐段检查被跳过
        return replace_once(source,
            "            if pathViolation(x0: start, x: point, from: frames, to: w1, bodyIndices: bodyIndices) != nil { return (chord, 0, chord) }\n",
            "            if false, pathViolation(x0: start, x: point, from: frames, to: w1, bodyIndices: bodyIndices) != nil { return (chord, 0, chord) }\n",
            name)

    if name == "R43":
        # 折线漏掉seed段：从z在W1开始检查，(x0,W0)→(z,W1)不查
        return replace_once(source,
            "        var start = x0\n        var frames = w0\n        for point in polyline + [x] {\n",
            "        var start = polyline[0]\n        var frames = w1\n        for point in polyline.dropFirst() + [x] {\n",
            name)

    if name == "R44":
        # 折线漏掉最后一段（最后一个迭代点到x）
        return replace_once(source,
            "        for point in polyline + [x] {\n",
            "        for point in polyline {\n",
            name)

    if name == "R46":
        # 传给接受检查的折线不含z（x0直接连到第一个Newton迭代点）
        return replace_once(source,
            "        let polyline = partialCandidate ? [] : [z] + solution.path\n",
            "        let polyline = partialCandidate ? [] : solution.path\n",
            name)

    if name == "R56":
        # 输入在段起点取值（fill积分到t0、目标取u(t0)）
        source = replace_once(source,
            "?? inputs.fill(body: b, start: bodies[b].kernel.fill, from: inputTime, to: t1)\n",
            "?? inputs.fill(body: b, start: bodies[b].kernel.fill, from: inputTime, to: time)\n",
            name)
        return replace_once(source,
            "if let grab = trial.bodies[b].kernel.grab, let target = inputs.grabTarget(body: b, at: t1) {\n",
            "if let grab = trial.bodies[b].kernel.grab, let target = inputs.grabTarget(body: b, at: time) {\n",
            name)

    if name == "R57":
        # 失败段仍推进inputTime（拆分前inputTime+=h）
        return replace_once(source,
            "            splits.append(record.reason)\n",
            "            inputTime += h\n            splits.append(record.reason)\n",
            name)

    if name == "R58":
        # 每个子段取到帧末为止的全部剩余输入（目标类即帧末值）
        source = replace_once(source,
            "?? inputs.fill(body: b, start: bodies[b].kernel.fill, from: inputTime, to: t1)\n",
            "?? inputs.fill(body: b, start: bodies[b].kernel.fill, from: inputTime, to: .infinity)\n",
            name)
        return replace_once(source,
            "if let grab = trial.bodies[b].kernel.grab, let target = inputs.grabTarget(body: b, at: t1) {\n",
            "if let grab = trial.bodies[b].kernel.grab, let target = inputs.grabTarget(body: b, at: .infinity) {\n",
            name)

    if name == "R88":
        # 关闭段诊断时跳过接受里的终态检查（审查的M5b）
        return replace_once(source,
            "        if let violation = endStateViolation(x, external: w1, bodyIndices: bodyIndices) { return ((violation, nil), 0, nil) }\n",
            "        if configuration.diagnostics.segmentState, let violation = endStateViolation(x, external: w1, bodyIndices: bodyIndices) { return ((violation, nil), 0, nil) }\n",
            name)

    if name == "R94":
        # 手目标强制零阶保持
        return replace_once(source,
            "        self.hands = HandInputs(holdMode: configuration.inputHoldMode, bodyCount: kernels.count, rotation: configuration.handRotation)\n",
            "        self.hands = HandInputs(holdMode: true, bodyCount: kernels.count, rotation: configuration.handRotation)\n",
            name)

    if name == "RF3":
        # 窗口与折线的目标位移当0（外部节点的帧起点取W1）
        return replace_once(source,
            "        let friction = trial.frictionFrames(x0: x0, external: frames0)\n",
            """        let friction = trial.frictionFrames(x0: x0, external: frames0).map { f in
            WorldFrictionFrame(
                kind: f.kind, owners: f.owners, indices: f.indices, coefficients: f.coefficients,
                startPositions: f.owners.indices.map { f.owners[$0] < 0 ? frames1[-1 - f.owners[$0]].nodes[f.indices[$0]] : f.startPositions[$0] },
                normal: f.normal, tangent: f.tangent, normalForce: f.normalForce, mu: f.mu, key: f.key
            )
        }
""",
            name)

    if name == "RA12":
        # frictionDissipation在x0而非x1上记
        return replace_once(source,
            "        let frictionDissipation = diagnostics.ledger ? trial.frictionDissipation(friction, x1: x, external: frames1, h: h) : .nan\n",
            "        let frictionDissipation = diagnostics.ledger ? trial.frictionDissipation(friction, x1: x0, external: frames1, h: h) : .nan\n",
            name)

    if name == "RA15":
        # 帧的n、t取在种子z重建的帧（λ保留x0）
        return replace_once(source,
            "        let friction = trial.frictionFrames(x0: x0, external: frames0)\n",
            """        let frictionAtStart = trial.frictionFrames(x0: x0, external: frames0)
        let frictionAtSeed = trial.frictionFrames(x0: z, external: frames0)
        let friction = frictionAtStart.map { f -> WorldFrictionFrame in
            guard let g = frictionAtSeed.first(where: { $0.key == f.key }) else { return f }
            return WorldFrictionFrame(kind: f.kind, owners: f.owners, indices: f.indices, coefficients: f.coefficients, startPositions: f.startPositions,
                                      normal: g.normal, tangent: g.tangent, normalForce: f.normalForce, mu: f.mu, key: f.key)
        }
""",
            name)

    if name == "RC9":
        # 排除的球对也合并岛
        return replace_once(source,
            "            for b in bodies.indices where b > a && bodyPairFilter(a, b, pairFilter)\n                && Self.boxesOverlap(boxes[a], boxes[b], margin: margin) {\n",
            "            for b in bodies.indices where b > a\n                && Self.boxesOverlap(boxes[a], boxes[b], margin: margin) {\n",
            name)

    if name == "RC18":
        # 延迟的球对不合并岛
        source = replace_once(source,
            "            for b in bodies.indices where b > a && bodyPairFilter(a, b, pairFilter)\n                && Self.boxesOverlap(boxes[a], boxes[b], margin: margin) {\n",
            "            for b in bodies.indices where b > a && pairFilter.bodyAdmitted[a][b]\n                && Self.boxesOverlap(boxes[a], boxes[b], margin: margin) {\n",
            name)
        return replace_once(source,
            "for b in groups[j] where bodyPairFilter(a, b, pairFilter) && Self.boxesOverlap(pathBox(a), pathBox(b), margin: h0) {\n",
            "for b in groups[j] where pairFilter.bodyAdmitted[a][b] && Self.boxesOverlap(pathBox(a), pathBox(b), margin: h0) {\n",
            name)

    if name == "RD5":
        # 增质量损失记0
        return replace_once(source,
            "if r > 1.0 { byBody[b].loss += kinetic * (1.0 - 1.0 / r) }\n",
            "if r > 1.0 { byBody[b].loss += 0.0 }\n",
            name)

    if name == "RD7":
        # 流出动能记0
        return replace_once(source,
            "else { byBody[b].outflow -= kinetic * (1.0 - r) }\n",
            "else { byBody[b].outflow -= 0.0 }\n",
            name)

    if name == "RD32":
        # 质量更新作用在已提交的World上（试探副本之前）
        return replace_once(source,
            "        let gasMass = trial.applyGasMassUpdate()\n",
            "        let gasMass = applyGasMassUpdate()\n",
            name)

    if name == "RD38":
        # 质量按标准空气密度而非设置中的环境密度
        return replace_once(source,
            "            let target = cell.masses(moles: cell.moles, ambientDensity: gas.settings.ambientDensity,\n",
            "            let target = cell.masses(moles: cell.moles, ambientDensity: WorldGasConstants.standardAirDensity,\n",
            name)

    if name == "RX6":
        # 变质量更新从段起点移到求解之后（段终点）
        source = replace_once(source,
            "        let gasMass = trial.applyGasMassUpdate()\n",
            "",
            name)
        return replace_once(source,
            "        let outerSpent = solution.islandSolves.reduce(0) { $0 + $1.outerIterations }\n",
            "        let outerSpent = solution.islandSolves.reduce(0) { $0 + $1.outerIterations }\n        let gasMass = trial.applyGasMassUpdate()\n",
            name)

    if name == "RX7":
        # 摩擦帧在段起点层级转换之前构造
        source = replace_once(source,
            "        // Friction frames frozen at x0 (design A.2) enter only the Newton objective; the seed above and the acceptance below\n        // are geometric and do not see them.\n        let friction = trial.frictionFrames(x0: x0, external: frames0)\n",
            "",
            name)
        return replace_once(source,
            "        let transitions = trial.advancePairStates(x0: x0, frames: frames0)\n",
            "        let friction = trial.frictionFrames(x0: x0, external: frames0)\n        let transitions = trial.advancePairStates(x0: x0, frames: frames0)\n",
            name)

    if name == "RN4":
        # outerBudgetExhausted不交拆分而直接停轨
        return replace_once(source,
            "            if !ordinarySplit && !productSplit {\n",
            "            if (!ordinarySplit && !productSplit) || record.reason == .outerBudgetExhausted {\n",
            name)

    if name == "RH3":
        # 拆分的失败段把全部球送到后层（求解器决定退避，设计RH3）
        return replace_once(source,
            "            splits.append(record.reason)\n",
            "            if configuration.retreat != nil { for b in bodies.indices { setLayer(.back, body: b) } }\n            splits.append(record.reason)\n",
            name)

    if name == "RH10":
        # 分离驱动的功不进账本输入
        return replace_once(source,
            "        let driven = separationDrives > 0 ? input + separationDriveWork : input\n",
            "        let driven = input\n",
            name)

    if name == "RH25":
        # 保持的耗散行记成势差E_hold(x1)-E_hold(x0)而非grad E_hold(x1)·(x1-x0)（目标近零时少记一半）
        return replace_once(source,
            "        let holdDissipation = diagnostics.ledger ? Self.retreatHoldDissipation(holdTerms, positions: x) : .nan\n",
            "        let holdDissipation = diagnostics.ledger ? holdTerms.reduce(0.0) { $0 + $1.energy(x[$1.body]) - $1.energy(x0[$1.body]) } : .nan\n",
            name)

    raise RuntimeError(f"Unknown mutation: {name}")

def main():
    items = "R4 R6 R7 R10 R11 R13 R15 R18 R34 R39 R41 R42 R43 R44 R46 R56 R57 R58 R88 R94 RF3 RA12 RA15 RC9 RC18 RD5 RD7 RD32 RD38 RX6 RX7 RN4 RH3 RH10 RH25".split()
    original = WORLD_PATH.read_text()
    
    for item in items:
        changed = mutate(item, original)
        if changed == original:
            print(f"FAILED: {item} produced no changes!")
            return 1
        diff = "".join(unified_diff(
            original.splitlines(keepends=True),
            changed.splitlines(keepends=True),
            fromfile="a/World.swift",
            tofile="b/World.swift",
            n=2
        ))
        test_dir = Path("/tmp/test_patch") / item
        if test_dir.exists():
            shutil.rmtree(test_dir)
        test_dir.mkdir(parents=True)
        shutil.copy2(WORLD_PATH, test_dir / "World.swift")
        p = subprocess.run(["patch", "-s", "-p1"], input=diff.encode("utf-8"), cwd=test_dir, capture_output=True)
        if p.returncode != 0:
            print(f"PATCH FAILED for {item}: {p.stderr.decode()}")
            return 1
        patched = (test_dir / "World.swift").read_text()
        if patched != changed:
            print(f"MISMATCH for {item} after patch!")
            return 1
        print(f"OK: {item}")
    print("\nALL 35 PATCHES GENERATED AND VERIFIED SUCCESSFULLY!")

if __name__ == "__main__":
    main()
