# apply_fwg.py <worktree> : free-wall-gap pass one body per worker (PhysicsWorld) + diagnostic read under its lock (SoftBalloon)
import sys
W = sys.argv[1]
def edit(path, old, new):
    p = W + "/" + path; s = open(p).read()
    assert s.count(old) == 1, (path, s.count(old), old[:90]); open(p, "w").write(s.replace(old, new))
edit("Sources/BalloonCore/PhysicsWorld.swift", '''            let wallGapStart = DispatchTime.now().uptimeNanoseconds
            for b in balloons { b.body.keepFreeWallGap() }
''', '''            let wallGapStart = DispatchTime.now().uptimeNanoseconds
            // Each body reads and moves only its own outline (its diagnostic counts are taken under
            // the counter lock); the failure check below follows every body, as before.
            if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
                _ = forEachBodyConcurrently { body, _ in body.keepFreeWallGap() }
            } else {
                for b in balloons { b.body.keepFreeWallGap() }
            }
''')
edit("Sources/BalloonCore/SoftBalloon.swift", '''                    if Self.diagnosticFreeWallGapCount >= 0 {
                        Self.diagnosticCounterLock.lock()
                        Self.diagnosticFreeWallGapCount += 1
                        Self.diagnosticFreeWallGapMax = Swift.max(Self.diagnosticFreeWallGapMax, c)
                        Self.diagnosticFreeWallGapVertices[v, default: 0] += 1
                        Self.diagnosticCounterLock.unlock()
                    }
''', '''                    // The count is read under the lock too: bodies run this pass on several workers.
                    Self.diagnosticCounterLock.lock()
                    if Self.diagnosticFreeWallGapCount >= 0 {
                        Self.diagnosticFreeWallGapCount += 1
                        Self.diagnosticFreeWallGapMax = Swift.max(Self.diagnosticFreeWallGapMax, c)
                        Self.diagnosticFreeWallGapVertices[v, default: 0] += 1
                    }
                    Self.diagnosticCounterLock.unlock()
''')
print("applied")
