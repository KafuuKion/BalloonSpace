# Patch预检落点不匹配

以下是完整旧补丁与当前生产源码落点摘要。预检只用临时目标文件执行`patch --dry-run`，没有应用补丁。

## R27，World.swift

登记的变异语义：窗口CCD的候选带不加位移裕量；预定门：W28。当前patch落点：@@ -1941,7 +1941,7 @@。patch输出：patching file World.swift
1 out of 1 hunks failed while patching World.swift

旧补丁全文：
```diff
--- a/World.swift
+++ b/World.swift
@@ -1941,7 +1941,7 @@
             let shift = entry.edges.reduce(0.0) { max($0, displacements[$1.i0].length) }
             let candidates = Self.windowCandidates(
                 positions: positions, sources: [], edges: allowed.map { BoundaryIntegratedContact.Edge(a: layout.bodyEdges[$0].i0, b: layout.bodyEdges[$0].i1) },
-                window: window.shape, rectangle: window.rectangle, margin: { displacements[$0].length + shift }
+                window: window.shape, rectangle: window.rectangle, margin: { _ in 0.0 * shift }
             )
             let edges = candidates.edges.map { layout.bodyEdges[allowed[$0]] } + entry.edges
             return (edges, Array(repeating: 0, count: candidates.edges.count) + Array(repeating: -1 - entry.external, count: entry.edges.count))
```

## R78，World.swift

登记的变异语义：下一次outer复用线搜索第一个试探点而非被接受者的装配；预定门：W1 W47 W50。当前patch落点：@@ -3636,6 +3636,7 @@ | @@ -3649,7 +3650,6 @@。patch输出：patching file World.swift
2 out of 2 hunks failed while patching World.swift

旧补丁全文：
```diff
--- a/World.swift
+++ b/World.swift
@@ -3636,6 +3636,7 @@
                     // need only the same ordered scalar energy; derivative rows cannot affect the acceptance test.
                     let trialAssembly = (firstTrial || !configuration.energyOnlyLineSearchTrials) ? assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction) : nil
                     let trialEnergy = trialAssembly?.system.energy ?? assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction, energyOnly: true).system.energy
+                    if acceptedAssembly == nil { acceptedAssembly = trialAssembly }
                     let wasFirstTrial = firstTrial
                     firstTrial = false
                     let trialBindResidual = bindRows.isEmpty ? 0.0 : bindEqualities(layout: layout, positions: trial, at: time + h)
@@ -3649,7 +3650,6 @@
                     if acceptsTrial {
                         acceptedPositions = trial
                         acceptedEnergy = trialEnergy
-                        acceptedAssembly = trialAssembly ?? assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction)
                         break
                     }
                     acceptedScale *= 0.5
```

## R83，Kernel.swift

登记的变异语义：材料jacobian中一个顶点的x与y条目互换；预定门：W8 W14 W15 W23 W26 W34 W35 W43 W45 W47 W49 W50。当前patch落点：@@ -2572,8 +2572,8 @@。patch输出：patching file Kernel.swift
1 out of 1 hunks failed while patching Kernel.swift

旧补丁全文：
```diff
--- a/Kernel.swift
+++ b/Kernel.swift
@@ -2572,8 +2572,8 @@
             result.reserveCapacity(6)
             let b0 = dofByParticle[i0]
             if b0 >= 0 {
-                result.append(GlobalEnergyJacobianEntry(dof: b0, value: g.i0.x))
                 result.append(GlobalEnergyJacobianEntry(dof: b0 + 1, value: g.i0.y))
+                result.append(GlobalEnergyJacobianEntry(dof: b0, value: g.i0.x))
             }
             let b1 = dofByParticle[i1]
             if b1 >= 0 {
```
