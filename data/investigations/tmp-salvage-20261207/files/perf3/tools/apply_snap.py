import sys
p = sys.argv[1]
s = open(p).read()
def rep(old, new):
    global s
    assert s.count(old) == 1, (s.count(old), old[:80])
    s = s.replace(old, new)
rep('''        var fluidRampCount = 0
        for b in balloons {
            let body = b.body
''', '''        var fluidRampCount = 0
        // Each body's two per-vertex stretch fields are pure reads of its own pose; with the
        // parallel body stages they are computed one body per worker before the serial assembly.
        let fieldsAhead = PhysicsWorld.parallelBodyStages
            && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons
        var lambdaFields = [[Double]](repeating: [], count: fieldsAhead ? balloons.count : 0)
        var opticalFields = [[Double]](repeating: [], count: fieldsAhead ? balloons.count : 0)
        if fieldsAhead {
            let bodies = balloons.map { $0.body }
            lambdaFields.withUnsafeMutableBufferPointer { lambdaBuffer in
            opticalFields.withUnsafeMutableBufferPointer { opticalBuffer in
                let lambdas = lambdaBuffer, opticals = opticalBuffer
                DispatchQueue.concurrentPerform(iterations: bodies.count) { k in
                    lambdas[k] = bodies[k].lambdaPerVertex()
                    opticals[k] = bodies[k].opticalMembraneStretchPerVertex()
                }
            }}
        }
        for (bodyIndex, b) in balloons.enumerated() {
            let body = b.body
''')
rep('''            let lams = body.lambdaPerVertex()
''', '''            let lams = fieldsAhead ? lambdaFields[bodyIndex] : body.lambdaPerVertex()
''')
rep('''            snapshot.opticalMembraneStretchPerVertex = body.opticalMembraneStretchPerVertex().map(Float.init)
''', '''            snapshot.opticalMembraneStretchPerVertex = (fieldsAhead ? opticalFields[bodyIndex]
                : body.opticalMembraneStretchPerVertex()).map(Float.init)
''')
open(p, "w").write(s)
