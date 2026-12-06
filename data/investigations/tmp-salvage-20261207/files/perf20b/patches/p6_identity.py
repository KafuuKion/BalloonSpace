import sys
root = sys.argv[1]
p = root + '/Sources/BalloonCore/SoftBalloon.swift'
s = open(p).read()
a = """    var selectedGasReferenceIdentity: String? {
        guard let installed = dryReferenceInstallation, let terminal = selectedTerminalReference else { return nil }"""
b = """    /// `selectedGasReferenceIdentity != nil`, without building the identity string.
    var hasSelectedGasReferenceIdentity: Bool { dryReferenceInstallation != nil && selectedTerminalReference != nil }
    var selectedGasReferenceIdentity: String? {
        guard let installed = dryReferenceInstallation, let terminal = selectedTerminalReference else { return nil }"""
assert s.count(a) == 1
s = s.replace(a, b)
open(p, 'w').write(s)
p = root + '/Sources/BalloonCore/PhysicsWorld.swift'
s = open(p).read()
a = """            guard b.body.selectedGasReferenceIdentity != nil else {"""
b = """            guard b.body.hasSelectedGasReferenceIdentity else {"""
assert s.count(a) == 1
s = s.replace(a, b)
a = """                guard body.selectedGasReferenceIdentity != nil, cached.allSatisfy({ $0?.isFinite == true }) else { continue }"""
b = """                guard body.hasSelectedGasReferenceIdentity, cached.allSatisfy({ $0?.isFinite == true }) else { continue }"""
assert s.count(a) == 1
s = s.replace(a, b)
open(p, 'w').write(s)
print("ok")
