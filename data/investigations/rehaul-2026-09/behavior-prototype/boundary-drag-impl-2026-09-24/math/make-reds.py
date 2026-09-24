#!/usr/bin/env python3
"""Boundary drag implementation (task BFD-IMPL): writes the red-control diffs of this batch against the working-tree
Kernel.swift and World.swift of the behavior prototype.

- R23, R59, R73, R94, R110: the P3-B faults whose context changed here (same changed lines, regenerated).
- R111-R147: the design red controls BR1-BR36 that apply to batches 2 and 3 and addendum A (BR11 belongs to D-3); the
  mapping BR -> R and the gate each one must turn red are in FAULTS below and in run-math.sh.
- R148-R159: one fault per item of the independent review (M1-M5, M7, E1-E6) that its added or tightened gate must turn red.

Every fault is a list of exact (file, old, new) replacements; each old string must occur exactly once. The diffs have
a/<file> b/<file> headers and apply with patch -p1 inside a directory holding World.swift, Kernel.swift and
P3ContactMath.swift. Usage: python3 make-reds.py (from anywhere).
"""
import difflib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROTOTYPE = os.path.abspath(os.path.join(HERE, "..", ".."))

FAULTS = [
    # P3-B faults regenerated (context changed by this batch).
    ("R23", "decision 270 drag left out of the ledger drag row", [
        ("World.swift",
         "                drag += Vec2.dot(QuadraticAirDrag.evaluate(displacement: delta, coefficient: kernel.airDragCoefficients[particle], h: h).gradient, delta)\n",
         "                drag += 0.0 * Vec2.dot(QuadraticAirDrag.evaluate(displacement: delta, coefficient: kernel.airDragCoefficients[particle], h: h).gradient, delta)\n")]),
    ("R59", "input work evaluated at x0", [
        ("World.swift",
         "                positions: x1[b], inertialTarget: x1[b], substepStart: x1[b], h: h, dofByParticle: dofByParticle, dofCount: dofCount,\n",
         "                positions: x0[b], inertialTarget: x0[b], substepStart: x0[b], h: h, dofByParticle: dofByParticle, dofCount: dofCount,\n"),
        ("World.swift",
         "                hand += Vec2.dot((g1.target - x1[b][g1.vertex]) / g1.compliance, g1.target - moveStart.target)\n",
         "                hand += Vec2.dot((g1.target - x0[b][g1.vertex]) / g1.compliance, g1.target - moveStart.target)\n")]),
    ("R73", "stored potential of the input work with the segment start x0", [
        ("World.swift",
         "                positions: x1[b], inertialTarget: x1[b], substepStart: x1[b], h: h, dofByParticle: dofByParticle, dofCount: dofCount,\n",
         "                positions: x1[b], inertialTarget: x1[b], substepStart: x0[b], h: h, dofByParticle: dofByParticle, dofCount: dofCount,\n")]),
    ("R94", "hand targets under the zero-order hold", [
        ("World.swift",
         "        self.hands = HandInputs(holdMode: configuration.inputHoldMode, bodyCount: kernels.count, rotation: configuration.handRotation)\n",
         "        self.hands = HandInputs(holdMode: true, bodyCount: kernels.count, rotation: configuration.handRotation)\n")]),
    ("R110", "release replaces the velocities by their mass-weighted mean", [
        ("World.swift",
         "        hands.end(kind, body: body)\n        refreshOrientation(body: body, renewed: nil)\n",
         "        hands.end(kind, body: body)\n"
         "        let state = bodies[body].kernel.state\n"
         "        let mean = HandAnchor.move(kernel: bodies[body].kernel, gravity: 0.0).spring.anchor(positions: state.velocities)\n"
         "        for i in state.velocities.indices where state.inverseMasses[i] > 0.0 { bodies[body].kernel.state.velocities[i] = mean }\n"
         "        refreshOrientation(body: body, renewed: nil)\n")]),
    # Design section 10 (BR1-BR12, BR11 in D-3).
    ("R111", "BR1 leeward weight lambda taken as 0", [
        ("Kernel.swift", "        let w = sn > 0.0 ? 1.0 : lambda\n", "        let w = sn > 0.0 ? 1.0 : 0.0 * lambda\n")]),
    ("R112", "BR2 P_ref left out of beta", [
        ("Kernel.swift", "                / (referencePerimeter * (4.0 / (3.0 * Double.pi))", "                / (1.0 * (4.0 / (3.0 * Double.pi))")]),
    ("R113", "BR2 L_e/2 written as L_e", [
        ("Kernel.swift", "            let weight = formDragBeta * 0.5 * length\n", "            let weight = formDragBeta * length\n")]),
    ("R114", "BR3 h^2 written as h in the cubic term (energy, gradient and Hessian)", [
        ("Kernel.swift", "        let cubic = a / (h * h)\n", "        let cubic = a / h\n")]),
    ("R115", "BR4 normals from the current x instead of x0", [
        ("Kernel.swift",
         "        let p = parameters\n        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            let base = dofByParticle[vertex]\n",
         "        let p = parameters\n        forEachFormDragEndPoint(substepStart: positions) { vertex, normal, weight in\n            let base = dofByParticle[vertex]\n"),
        ("Kernel.swift",
         "        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n",
         "        forEachFormDragEndPoint(substepStart: positions) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n")]),
    ("R116", "BR5 hole rings included", [
        ("Kernel.swift",
         "            body(i, normal, weight)\n            body(j, normal, weight)\n        }\n    }\n",
         "            body(i, normal, weight)\n            body(j, normal, weight)\n        }\n"
         "        for hole in reference.rings where hole.role == .hole {\n"
         "            let h = hole.indices\n"
         "            for k in h.indices {\n"
         "                let i = h[k], j = h[(k + 1) % h.count]\n"
         "                let chord = substepStart[j] - substepStart[i]\n"
         "                let length = chord.length\n"
         "                if length < 1e-12 { continue }\n"
         "                let normal = Vec2(x: chord.y, y: -chord.x) * (1.0 / length)\n"
         "                body(i, normal, formDragBeta * 0.5 * length)\n"
         "                body(j, normal, formDragBeta * 0.5 * length)\n"
         "            }\n"
         "        }\n    }\n")]),
    ("R117", "BR6 drag sign flipped", [
        ("Kernel.swift",
         "            gradient: n * gn + t * gt,\n",
         "            gradient: (n * gn + t * gt) * -1.0,\n")]),
    ("R118", "BR7 BFD left out of the ledger drag row", [
        ("World.swift", "                drag += Vec2.dot(formDrag[particle], delta)\n", "                drag += 0.0 * Vec2.dot(formDrag[particle], delta)\n")]),
    ("R119", "BR8 BFD xy block assigned instead of accumulated", [
        ("Kernel.swift",
         "            baseDiagonal[base + 1] += term.hyy\n            dragOffDiagonal[base / 2] += term.hxy\n",
         "            baseDiagonal[base + 1] += term.hyy\n            dragOffDiagonal[base / 2] = term.hxy\n")]),
    ("R120", "BR9 drag coupling slot only for the decision 270 coefficients (as if 270 were switched off by C = 0)", [
        ("Kernel.swift",
         "    var needsDragCoupling: Bool { formDragBeta > 0.0 || airDragCoefficients.contains { $0 > 0.0 } }\n",
         "    var needsDragCoupling: Bool { airDragCoefficients.contains { $0 > 0.0 } }\n")]),
    ("R121", "BR10 non-potential form: the ring-mean relative displacement with the windward weight at every end point", [
        ("Kernel.swift",
         "        guard formDragBeta > 0.0 else { return (0.0, gradient) }\n        let p = parameters\n",
         "        guard formDragBeta > 0.0 else { return (0.0, gradient) }\n        let p = parameters\n"
         "        let meanShift = formDragOuterRing.reduce(Vec2.zero) { $0 + (positions[$1] - substepStart[$1]) } / Double(formDragOuterRing.count)\n"),
        ("Kernel.swift",
         "            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n",
         "            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: meanShift, normal: normal, weight: weight,\n")]),
    ("R122", "BR12 windward condition inverted", [
        ("Kernel.swift", "        let w = sn > 0.0 ? 1.0 : lambda\n", "        let w = sn < 0.0 ? 1.0 : lambda\n")]),
    ("R123", "BR12 outward normal reversed", [
        ("Kernel.swift", "            let normal = Vec2(x: chord.y, y: -chord.x) * (formDragOuterSign / length)\n", "            let normal = Vec2(x: chord.y, y: -chord.x) * (-formDragOuterSign / length)\n")]),
    # Addendum A.3.3 (BR13-BR36).
    ("R124", "BR13 linear term written a v s^2/(2h^2)", [
        ("Kernel.swift", "        let linear = a / h\n", "        let linear = a / (h * h)\n")]),
    ("R125", "BR14 linear term sign flipped", [
        ("Kernel.swift",
         "        let gn = cubic * w * an * sn + linear * vn * sn\n        let gt = cubic * kappa * at * st + linear * vt * st\n",
         "        let gn = cubic * w * an * sn - linear * vn * sn\n        let gt = cubic * kappa * at * st - linear * vt * st\n"),
        ("Kernel.swift", "+ linear * (vn * sn * sn + vt * st * st) / 2.0\n", "- linear * (vn * sn * sn + vt * st * st) / 2.0\n")]),
    ("R126", "BR15 v_n and v_t swapped", [
        ("Kernel.swift",
         "        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n",
         "        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: p.viscousTangentialSpeed, viscousTangential: p.viscousNormalSpeed, h: h\n")]),
    ("R127", "BR16 linear term with the normals of the current x", [
        ("Kernel.swift",
         "        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient\n        }\n",
         "        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: 0.0, viscousTangential: 0.0, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient\n        }\n"
         "        forEachFormDragEndPoint(substepStart: positions) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: 1.0, kappa: 0.0,\n                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n            )\n            let cubicOnly = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: 1.0, kappa: 0.0, viscousNormal: 0.0, viscousTangential: 0.0, h: h\n            )\n            energy += term.energy - cubicOnly.energy\n            gradient[vertex] += term.gradient - cubicOnly.gradient\n        }\n")]),
    ("R128", "BR17 linear dissipation not booked in the drag row", [
        ("Kernel.swift",
         "        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n",
         "        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in\n            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: 0.0, viscousTangential: 0.0, h: h\n")]),
    ("R129", "BR18 z weighted 1 instead of m_i", [
        ("World.swift",
         "            c += masses[k] * (r.x * x.x + r.y * x.y)\n            s += masses[k] * (r.x * x.y - r.y * x.x)\n",
         "            c += (r.x * x.x + r.y * x.y)\n            s += (r.x * x.y - r.y * x.x)\n")]),
    ("R130", "BR19 r_i0 relative to the plain particle mean", [
        ("World.swift",
         "        for (k, p) in particles.enumerated() { centroid += positions[p] * masses[k] }\n        centroid = centroid / total\n        let reference = particles.map { positions[$0] - centroid }\n",
         "        for p in particles { centroid += positions[p] * (total / Double(particles.count)) }\n        centroid = centroid / total\n        let reference = particles.map { positions[$0] - centroid }\n")]),
    ("R131", "BR20 damping on the absolute angle", [
        ("World.swift",
         "        return atan2(value.y * s.x - value.x * s.y, value.x * s.x + value.y * s.y) - piece.targetStep\n",
         "        return atan2(value.y, value.x) - piece.targetStep + 0.0 * s.x\n")]),
    ("R132", "BR21 switch energy of the hold set to 0", [
        ("World.swift", "                work += after - before\n            }\n            guard let hold = hands.orientation[b]", "                work += 0.0 * (after - before)\n            }\n            guard let hold = hands.orientation[b]")]),
    ("R133", "BR22 a hold built although rotation is allowed", [
        ("World.swift",
         "        let locking = HandKind.allCases.filter { effective($0, body: b) != nil && !rotation.allows($0) }\n",
         "        let locking = HandKind.allCases.filter { effective($0, body: b) != nil }\n")]),
    ("R134", "BR23 tau_max = F without the lever arm", [
        ("World.swift", "            torqueCap: anchor.forceCap * arm, dampingCap: anchor.dampingCap * arm\n", "            torqueCap: anchor.forceCap, dampingCap: anchor.dampingCap * arm\n")]),
    ("R135", "BR24 the hold stays after the release", [
        ("World.swift", "        if locking.isEmpty {\n            hold = nil\n        } else {\n", "        if locking.isEmpty {\n            hold = hold.map { $0 }\n        } else {\n")]),
    ("R136", "BR25 spring H(|delta|) with the principal delta", [
        ("World.swift",
         "        let rho = 2.0 * abs(sin(half))\n        let cosHalf = cos(half)\n",
         "        let rho = abs(delta)\n        let cosHalf = 1.0 + 0.0 * half\n")]),
    ("R137", "BR26 rebase resets delta (reference without the back rotation)", [
        ("World.swift",
         "            let d = positions[p] - centroid\n            return Vec2(x: c * d.x - s * d.y, y: s * d.x + c * d.y)\n",
         "            let d = positions[p] - centroid\n            return Vec2(x: d.x + 0.0 * (c + s), y: d.y)\n")]),
    ("R138", "BR27 Gauss-Newton curvature k cos(delta)", [
        ("World.swift",
         "        let curvature = rho <= k.torqueCap / k.stiffness ? k.stiffness * cosHalf * cosHalf : 0.0\n",
         "        let curvature = rho <= k.torqueCap / k.stiffness ? k.stiffness * cos(delta) : 0.0\n")]),
    ("R139", "BR28 grab tau_max = F l_p", [
        ("World.swift", "        let arm = max(lp, la)\n", "        let arm = lp + 0.0 * la\n")]),
    ("R140", "BR29 k_theta and c_theta from I_p", [
        ("World.swift", "        let ia = polarInertia + mass * la * la\n", "        let ia = polarInertia + 0.0 * mass * la * la\n")]),
    ("R141", "BR30 no low-speed defaults in the World", [
        ("World.swift",
         "        let on = formDragShare > 0.0\n",
         "        let on = formDragShare > 0.0 && formDragShare < 0.0\n")]),
    ("R142", "BR31 D_w rate without the share phi_f", [
        ("Kernel.swift",
         "    var rigidRotationDragRate: Double { formDragBeta > 0.0 ? parameters.formDragShare * parameters.rotationalDampingRate : 0.0 }\n",
         "    var rigidRotationDragRate: Double { formDragBeta > 0.0 ? parameters.rotationalDampingRate : 0.0 }\n")]),
    ("R143", "BR32 D_w frame (c0, I0, g) from the current x", [
        ("Kernel.swift",
         "            mass += m\n            centroid += substepStart[p] * m\n",
         "            mass += m\n            centroid += positions[p] * m\n"),
        ("Kernel.swift",
         "            inertia += (substepStart[p] - centroid).lengthSquared / inverseMasses[p]\n",
         "            inertia += (positions[p] - centroid).lengthSquared / inverseMasses[p]\n"),
        ("Kernel.swift",
         "            let r = substepStart[p] - centroid\n            jacobian[p] = Vec2(x: -r.y, y: r.x) * (1.0 / (inverseMasses[p] * inertia))\n",
         "            let r = positions[p] - centroid\n            jacobian[p] = Vec2(x: -r.y, y: r.x) * (1.0 / (inverseMasses[p] * inertia))\n")]),
    ("R144", "BR33 D_w coefficient with the reference (normal-state) moment of inertia instead of I0", [
        ("Kernel.swift",
         "        return RigidRotationDrag(jacobian: jacobian, q: q, coefficient: rate * inertia / h, inertia: inertia)\n",
         "        var restMass = 0.0, restCentroid = Vec2.zero, restInertia = 0.0\n"
         "        for p in positions.indices where inverseMasses[p] > 0.0 { restMass += 1.0 / inverseMasses[p]; restCentroid += reference[p] / inverseMasses[p] }\n"
         "        restCentroid = restCentroid / restMass\n"
         "        for p in positions.indices where inverseMasses[p] > 0.0 { restInertia += (reference[p] - restCentroid).lengthSquared / inverseMasses[p] }\n"
         "        return RigidRotationDrag(jacobian: jacobian, q: q, coefficient: rate * restInertia / h, inertia: inertia)\n"),
        ("Kernel.swift",
         "    static func evaluate(positions: [Vec2], substepStart: [Vec2], inverseMasses: [Double], rate: Double, h: Double) -> RigidRotationDrag? {\n",
         "    static func evaluate(positions: [Vec2], substepStart: [Vec2], inverseMasses: [Double], rate: Double, h: Double, reference: [Vec2]) -> RigidRotationDrag? {\n"),
        ("Kernel.swift",
         "        guard let rotation = RigidRotationDrag.evaluate(\n            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h\n        ) else { return 0 }\n",
         "        guard let rotation = RigidRotationDrag.evaluate(\n            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h, reference: reference.restPositions\n        ) else { return 0 }\n"),
        ("Kernel.swift",
         "        if let rotation = RigidRotationDrag.evaluate(\n            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h\n        ) {\n",
         "        if let rotation = RigidRotationDrag.evaluate(\n            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h, reference: reference.restPositions\n        ) {\n")]),
    ("R145", "BR34 D_w without a row: gradient only in gradient, not in baseGradient", [
        ("Kernel.swift",
         "            } else {\n                baseGradient[base] += slope * g.x\n                baseGradient[base + 1] += slope * g.y\n            }\n",
         "            } else {\n                baseGradient[base] += 0.0 * slope * g.x\n                baseGradient[base + 1] += 0.0 * slope * g.y\n            }\n")]),
    ("R146", "BR35 hold dissipation booked as -tau_damp u", [
        ("World.swift",
         "            dissipation -= torque.damping * (turn - piece.targetStep)\n",
         "            dissipation -= torque.damping * (hold.pieceIncrement(x1[b], piece: piece) + 0.0 * turn)\n")]),
    ("R147", "BR36 unpin restores the hold of the press", [
        ("World.swift",
         "    private(set) var pieceOrientation: [OrientationPiece?]\n",
         "    private(set) var pieceOrientation: [OrientationPiece?]\n    var pinnedHolds: [Int: OrientationHold] = [:]\n"),
        ("World.swift",
         "        var hold = orientation[b]\n        if locking.isEmpty {\n",
         "        var hold = orientation[b]\n        if locking.isEmpty, pinned[b], let current = hold { pinnedHolds[b] = current }\n"
         "        if hold == nil, !locking.isEmpty, let restored = pinnedHolds[b] { hold = restored; pinnedHolds[b] = nil }\n"
         "        if locking.isEmpty {\n")]),
    # Review fixes (README "审查与修复"): one fault per review item that the added or tightened gate must turn red.
    ("R148", "review M1: a ringless body keeps phi_f (no fallback), so all air drag vanishes", [
        ("Kernel.swift", "        let share = referencePerimeter > 0.0 ? parameters.formDragShare : 0.0\n", "        let share = parameters.formDragShare\n"),
        ("Kernel.swift", "        let beta = share > 0.0 && parameters.airDragCoefficient > 0.0\n", "        let beta = share > 0.0 && parameters.airDragCoefficient > 0.0 && referencePerimeter > 0.0\n")]),
    ("R149", "review M2: invalid boundary drag values accepted by the pass-down", [
        ("Kernel.swift", "        guard updated.boundaryDragIsValid else { throw KernelInputError.invalidParameters }\n", "")]),
    ("R150", "review M3: the World subtracts a D_w row by the row rule, not by the rows appended", [
        ("World.swift",
         "            counts.selfRows += part.lowRankRows.count - areaRows - part.rigidRotationRows\n",
         "            counts.selfRows += part.lowRankRows.count - areaRows - (includeDrag && body.kernel.rigidRotationDragUsesRow(h: h) ? 1 : 0)\n")]),
    ("R151", "review M4: BFD edge normals from the reference ring instead of the segment start (unit, so within beta P |V|^2)", [
        ("Kernel.swift",
         "            let normal = Vec2(x: chord.y, y: -chord.x) * (formDragOuterSign / length)\n",
         "            let restChord = reference.restPositions[j] - reference.restPositions[i]\n            let normal = Vec2(x: restChord.y, y: -restChord.x) * (formDragOuterSign / restChord.length) + 0.0 * chord\n")]),
    ("R152", "review M5: the ledger's BFD linear normal term with 2 v_n", [
        ("Kernel.swift",
         "            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: p.viscousNormalSpeed,",
         "            if state.inverseMasses[vertex] <= 0.0 { return }\n            let term = BoundaryFormDrag.evaluate(\n                relative: positions[vertex] - substepStart[vertex], normal: normal, weight: weight,\n                lambda: p.leewardFraction, kappa: p.tangentialRatio,\n                viscousNormal: 2.0 * p.viscousNormalSpeed,")]),
    ("R153", "review M7: the ledger leaves D_w out when D_w has a row", [
        ("Kernel.swift",
         "        if let rotation = RigidRotationDrag.evaluate(\n            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h\n        ) {\n",
         "        if !rigidRotationDragUsesRow(h: h), let rotation = RigidRotationDrag.evaluate(\n            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h\n        ) {\n")]),
    ("R154", "review E1: hold rows on the body-local particles without the island offset", [
        ("World.swift", "        let local = particles.map { offset + $0 }\n", "        let local = particles.map { $0 + 0 * offset }\n")]),
    ("R155", "review E2: an input joining or leaving an existing hold on a press is not recorded as a switch", [
        ("World.swift",
         "        if hold != orientation[b] {\n            orientation[b] = hold\n            orientationSwitched[b] = true\n        }\n",
         "        if hold != orientation[b] {\n            let joined = orientation[b] != nil && hold != nil && renewed != nil\n            orientation[b] = hold\n            if !joined { orientationSwitched[b] = true }\n        }\n")]),
    ("R156", "review E3: a renewed press keeps the coefficients of the old anchor", [
        ("World.swift",
         "                    if updated.kindCoefficients[kind.rawValue] == nil || kind == renewed {\n",
         "                    if updated.kindCoefficients[kind.rawValue] == nil || (kind == renewed && false) {\n")]),
    ("R157", "review E4: D_w not gated on beta > 0 (acts on a body without air drag)", [
        ("Kernel.swift",
         "    var rigidRotationDragRate: Double { formDragBeta > 0.0 ? parameters.formDragShare * parameters.rotationalDampingRate : 0.0 }\n",
         "    var rigidRotationDragRate: Double { parameters.formDragShare * parameters.rotationalDampingRate }\n"),
        ("Kernel.swift",
         "    ) -> Int {\n        guard formDragBeta > 0.0 else { return 0 }\n",
         "    ) -> Int {\n        guard formDragBeta >= 0.0 else { return 0 }\n"),
        ("Kernel.swift",
         "        var energy = 0.0\n        guard formDragBeta > 0.0 else { return (0.0, gradient) }\n",
         "        var energy = 0.0\n        guard formDragBeta >= 0.0 else { return (0.0, gradient) }\n")]),
    ("R158", "review E5: hand work of a target move without the damping force (the P3-B R96 fault) under the World default", [
        ("World.swift",
         "                work += Vec2.dot(springForce + dampingForce, anchor.target - start.target)\n",
         "                work += Vec2.dot(springForce, anchor.target - start.target)\n")]),
    ("R159", "review E6: the D_w row with half its curvature", [
        ("Kernel.swift",
         "            lowRankRows.append(GlobalLowRankRow(firstDerivative: slope, secondDerivative: rotation.coefficient, jacobian: jacobian))\n",
         "            lowRankRows.append(GlobalLowRankRow(firstDerivative: slope, secondDerivative: 0.5 * rotation.coefficient, jacobian: jacobian))\n")]),
]


def main():
    sources = {name: open(os.path.join(PROTOTYPE, name)).read() for name in ("Kernel.swift", "World.swift")}
    for fault, label, edits in FAULTS:
        changed = dict(sources)
        for name, old, new in edits:
            count = changed[name].count(old)
            if count != 1:
                sys.exit(f"{fault}: the replaced text occurs {count} times in {name}: {old[:80]!r}")
            changed[name] = changed[name].replace(old, new)
        diff = []
        for name in ("Kernel.swift", "World.swift"):
            if changed[name] != sources[name]:
                diff += difflib.unified_diff(sources[name].splitlines(True), changed[name].splitlines(True), f"a/{name}", f"b/{name}", n=3)
        with open(os.path.join(HERE, f"red-{fault}.diff"), "w") as out:
            out.writelines(diff)
        print(f"{fault}: {label}")


if __name__ == "__main__":
    main()
