import re,sys
p='Sources/BalloonCore/PhysicsWorld.swift'
s=open(p).read()
def wrap_before(anchor, label, end_anchor):
    global s
    i=s.index(anchor); j=s.index(end_anchor, i)
    s=s[:i]+'let p3_%s = P3.on ? P3.now() : 0\n        '%label+s[i:j]+'if P3.on { P3.add("sec.%s", P3.now() - p3_%s) }\n        '%(label,label)+s[j:]
wrap_before('        var substepWalls: [BalloonID: [HalfPlaneWall]] = [:]\n','walls1','        func refreshNumericalContactSupport() {')
wrap_before('        if !frameCandidates.isEmpty {\n            contactSolver.project(frameCandidates','earlyProject','        // 缠绕兜底')
wrap_before('        if let state = surfaceForce, let g = grab, g.balloonID == state.balloonID,\n           let b = instance(state.balloonID), pins[state.balloonID] == nil {\n            // Remove only','attach','        if let hook = SoftBalloon.diagnosticAnyStageHook { for b in balloons { hook("6.5附着"')
wrap_before('                for b in balloons {\n                    provenancePhase="shared_endpoint_prepare";provenanceBodyID=b.id;provenanceBody=b.body\n                    b.body.currentNumericalEndpointWallPlanes','prepWalls','                let errors = forEachBodyConcurrently { body, _ in\n                    try body.prepareEndpointForSharedFinalContact()')
wrap_before('            if ContactSolver.materialRunResponseEnabled {\n                // Keep all prepared','lateMaterial','        if runtimeBackend == .ownedProduction {\n            for b in balloons {for wall in substepWalls')
wrap_before('        if runtimeBackend == .ownedProduction {\n            for b in balloons {for wall in substepWalls','terminalWalls','        if runtimeBackend == .ownedProduction && !ContactSolver.materialRunResponseEnabled && bodies.count > 1 {')
wrap_before('        if runtimeBackend == .ownedProduction && !ContactSolver.materialRunResponseEnabled && bodies.count > 1 {','latePeer','        // Final numerical contact uses the geometry after every actual normal')
wrap_before('        contactSolver.applyContactNormalDamping(balloons: bodies, dt: dt)','damping','        // With the parallel body stages, each body')
wrap_before('        var endIndex = 0\n        do {','endLoop','        if deferredVelocityOptions.contains(where: { $0 != nil }) {')
open(p,'w').write(s)
