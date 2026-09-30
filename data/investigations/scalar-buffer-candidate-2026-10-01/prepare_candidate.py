#!/usr/bin/env python3
"""Only data candidates, static checks and patch preflight. No Swift invocation."""
from pathlib import Path
import ast,difflib,hashlib,json,shutil,subprocess
ROOT=Path(__file__).resolve().parents[3];OUT=Path(__file__).resolve().parent
BASE=OUT/'baseline';CAND=OUT/'candidate';TEST=OUT/'tests'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def dump(p,v):p.write_text(json.dumps(v,indent=2,ensure_ascii=False)+'\n')
def diff(a,b,name):return ''.join(difflib.unified_diff(a.splitlines(True),b.splitlines(True),fromfile='a/'+name,tofile='b/'+name))
if BASE.exists():raise SystemExit('Refuse to overwrite baseline')
BASE.mkdir();CAND.mkdir();TEST.mkdir()
head=subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip();assert head=='87305378c22ed039380a589662613958d7df5b3a'
for name in ['Kernel.swift','World.swift']:
 source=ROOT/'Sources/BalloonWorld2'/name;shutil.copyfile(source,BASE/name)
 assert source.read_bytes()==subprocess.check_output(['git','show',head+':Sources/BalloonWorld2/'+name],cwd=ROOT)
k=(BASE/'Kernel.swift').read_text();w=(BASE/'World.swift').read_text()
a=k.index('        var values = Array(repeating: 0.0, count: pattern.rowIndices.count)',k.index('    private static func solveSparsePositiveDefinite('));b=k.index('\n        // Local contact curvature',a)
old=k[a:b];loop=old.split('\n',1)[1]
# Same loop nest, source access and arithmetic expression, with per-access bounds checks for unsafe-buffer writes.
bufferloop=loop
bufferloop=bufferloop.replace('            values[pattern.diagonalSlots[dof]] += system.baseDiagonal[dof]','            let slot = pattern.diagonalSlots[dof]\n            precondition(buffer.indices.contains(slot), "Index out of range")\n            buffer[slot] += system.baseDiagonal[dof]')
bufferloop=bufferloop.replace('            values[pattern.dragCouplingSlots[index]] += system.dragOffDiagonal[index]','            let slot = pattern.dragCouplingSlots[index]\n            precondition(buffer.indices.contains(slot), "Index out of range")\n            buffer[slot] += system.dragOffDiagonal[index]')
bufferloop=bufferloop.replace('                    values[slots[pairIndex]] += row.inverseCompliance * a.value * b.value','                    let slot = slots[pairIndex]\n                    precondition(buffer.indices.contains(slot), "Index out of range")\n                    buffer[slot] += row.inverseCompliance * a.value * b.value')
assert 'values[' not in bufferloop
helper='''    /// Internal arithmetic A/B: only K0 diagonal, drag and ordinary material rows are accumulated here.
    /// The cold reference retains Array subscript semantics; checked buffer writes keep the same ordered arithmetic.
    static func initialSparseBaseValues(system: GlobalEnergySystem, pattern: GlobalSparsePattern,
                                        buffered: Bool = false) -> [Double] {
        let count = system.baseGradient.count
        var values = Array(repeating: 0.0, count: pattern.rowIndices.count)
        if buffered {
            values.withUnsafeMutableBufferPointer { buffer in
'''+''.join('        '+line+'\n' for line in bufferloop.splitlines())+'''            }
        } else {
'''+''.join('    '+line+'\n' for line in loop.splitlines())+'''        }
        return values
    }

'''
k=k[:a]+'''        var values = initialSparseBaseValues(system: system, pattern: pattern, buffered: bufferedBaseValues)
        baseValuesObserver?(bufferedBaseValues, foldLocalCurvature)
'''.rstrip()+k[b:]
anchor='    /// `residualCheck: false` skips the residual of the assembled system'
assert k.count(anchor)==1;k=k.replace(anchor,helper+anchor,1)
k=k.replace('        residualCheck: Bool = true\n    ) -> SparseSolveResult? {','        residualCheck: Bool = true,\n        bufferedBaseValues: Bool = false,\n        baseValuesObserver: ((Bool, Bool) -> Void)? = nil\n    ) -> SparseSolveResult? {',1)
k=k.replace('residualCheck: residualCheck, foldLocalCurvature: true)','residualCheck: residualCheck, foldLocalCurvature: true,\n            bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver)',1)
k=k.replace('        foldLocalCurvature: Bool\n    ) -> SparseSolveResult? {','        foldLocalCurvature: Bool,\n        bufferedBaseValues: Bool,\n        baseValuesObserver: ((Bool, Bool) -> Void)?\n    ) -> SparseSolveResult? {',1)
assert k.count('residualCheck: residualCheck, foldLocalCurvature: false)')==2
k=k.replace('residualCheck: residualCheck, foldLocalCurvature: false)','residualCheck: residualCheck, foldLocalCurvature: false,\n                    bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver)')
anchor='    var cohortAssemblyParallelism = false'
assert w.count(anchor)==1;w=w.replace(anchor,'''    // Internal same-executable arithmetic candidate; retained Array reference remains the default.
    var sparseBaseValuesBuffered = false
    // Test-only observation of actual base assembly mode and fold/retry mode; nil in performance arms.
    var sparseBaseValuesObserver: (@Sendable (Bool, Bool) -> Void)? = nil
'''+anchor,1)
w=w.replace('equalities: [Equality], residualCheck: Bool) -> SparseSolveResult? {','equalities: [Equality], residualCheck: Bool,\n                                 bufferedBaseValues: Bool = false, baseValuesObserver: ((Bool, Bool) -> Void)? = nil) -> SparseSolveResult? {',1)
start=w.index('    static func solveConstrained(');end=w.index('    static func constraintMultipliers(',start);part=w[start:end]
assert part.count('residualCheck: residualCheck)')==2;part=part.replace('residualCheck: residualCheck)','residualCheck: residualCheck,\n                bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver)');w=w[:start]+part+w[end:]
w=w.replace('equalities: bindRows, residualCheck: diagnostics.linearResidual) else {','equalities: bindRows, residualCheck: diagnostics.linearResidual,\n                                                                    bufferedBaseValues: configuration.sparseBaseValuesBuffered,\n                                                                    baseValuesObserver: configuration.sparseBaseValuesObserver) else {',1)
w=w.replace('Kernel.solveSparsePositiveDefinite(system: model, pattern: &pattern, residualCheck: false) else {','Kernel.solveSparsePositiveDefinite(system: model, pattern: &pattern, residualCheck: false,\n                bufferedBaseValues: configuration.sparseBaseValuesBuffered,\n                baseValuesObserver: configuration.sparseBaseValuesObserver) else {',1)
line='    /// Internal experiment; no product UI. Dedicated helpers supplement fewer than four pending coordinators.\n'
w=w.replace(line,'',1).replace('    var cohortAssemblyParallelism = false',line+'    var cohortAssemblyParallelism = false',1)
(CAND/'Kernel.swift').write_text(k);(CAND/'World.swift').write_text(w)
patch=''
for name in ['Kernel.swift','World.swift']:patch+=diff((BASE/name).read_text(),(CAND/name).read_text(),'Sources/BalloonWorld2/'+name)
(OUT/'candidate.diff').write_text(patch)
# Copy full isolated modules and candidate test inputs; no runtime state, App or binaries.
pkg=OUT/'package';pkg.mkdir()
for module in ['BalloonCore','BalloonWorld2']:shutil.copytree(ROOT/'Sources'/module,pkg/'Sources'/module)
for name in ['Kernel.swift','World.swift']:shutil.copyfile(CAND/name,pkg/'Sources/BalloonWorld2'/name)
shutil.copytree(ROOT/'Resources/meshes',pkg/'Resources/meshes')
(pkg/'Tests/BalloonWorld2Tests').mkdir(parents=True)
(pkg/'Package.swift').write_text('''// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "SparseBufferCandidate", platforms: [.macOS(.v14)], targets: [.target(name: "BalloonCore"), .target(name: "BalloonWorld2", dependencies: ["BalloonCore"], swiftSettings: [.define("BALLOON_PRODUCT_LOCAL_FILL")], linkerSettings: [.linkedFramework("Accelerate")]), .testTarget(name: "BalloonWorld2Tests", dependencies: ["BalloonWorld2", "BalloonCore"])])
''')
# Existing independent mathematical oracles, now both assembly modes in the same executable.
for name in ['LocalCurvatureSparseSolveTests.swift','AcceleratedSchurSolveTests.swift']:
 source=ROOT/'Tests/BalloonWorld2Tests'/name;s=source.read_text();s=s.replace('final class '+name[:-6], 'final class Buffered'+name[:-6],1)
 if name.startswith('Local'):
  old='        let result = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: residualCheck)'
 else:old='        return Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: residualCheck)'
 new='''        var referencePattern = try XCTUnwrap(Kernel.makeGlobalSparsePattern(
            rowDOFs: '''+('rowDOFs' if name.startswith('Local') else 'system.rows.map { $0.jacobian.map(\\.dof) }')+''', dofCount: system.baseGradient.count,
            includeDragCoupling: !system.dragOffDiagonal.isEmpty, backend: backend))
        let reference = Kernel.solveSparsePositiveDefinite(system: system, pattern: &referencePattern,
            residualCheck: residualCheck, bufferedBaseValues: false)
        var activation: [Bool] = []
        let result = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern,
            residualCheck: residualCheck, bufferedBaseValues: true,
            baseValuesObserver: { mode, _ in activation.append(mode) })
        if !activation.isEmpty { XCTAssertTrue(activation.allSatisfy { $0 }) }
        XCTAssertEqual(reference == nil, result == nil)
        if let reference, let result {
            XCTAssertFalse(activation.isEmpty, "Successful nonempty solve must execute buffered base assembly")
            XCTAssertEqual(reference.solution.map(\\.bitPattern), result.solution.map(\\.bitPattern))
            XCTAssertEqual(reference.residualNorm.bitPattern, result.residualNorm.bitPattern)
            XCTAssertEqual(reference.relativeResidual.bitPattern, result.relativeResidual.bitPattern)
        }
'''
 if not name.startswith('Local'):new+='        return result'
 assert s.count(old)==1;s=s.replace(old,new,1)
 target=TEST/('Buffered'+name);target.write_text(s);shutil.copyfile(target,pkg/'Tests/BalloonWorld2Tests'/target.name)
# Preserve original benchmark raw source, prepare separate same-executable buffer A/B with cohort ON both arms.
source=ROOT/'Tests/BalloonWorld2Tests/CohortNilObserverBenchmarkTests.swift';shutil.copyfile(source,BASE/source.name);s=source.read_text().replace('final class CohortNilObserverBenchmarkTests','final class SparseBufferNilObserverBenchmarkTests',1)
s=s.replace('BALLOON_COHORT_NIL_BENCH','BALLOON_SPARSE_BUFFER_NIL_BENCH').replace('BALLOON_COHORT_TRAJECTORY','BALLOON_SPARSE_BUFFER_TRAJECTORY').replace('config.cohortAssemblyParallelism = enabled','config.cohortAssemblyParallelism = true\n            config.sparseBaseValuesBuffered = enabled\n            config.sparseBaseValuesObserver = nil').replace('config.cohortAssemblyParallelism = enabled','config.cohortAssemblyParallelism = true')
# independent four-body case spells its input `_ enabled`, identical name still works.
s=s.replace('cohort-independent4-nil','sparse-buffer-independent4-nil').replace('cohort-fourmesh-nil','sparse-buffer-fourmesh-nil')
(TEST/'SparseBufferNilObserverBenchmarkTests.swift').write_text(s);shutil.copyfile(TEST/'SparseBufferNilObserverBenchmarkTests.swift',pkg/'Tests/BalloonWorld2Tests/SparseBufferNilObserverBenchmarkTests.swift')
scratch=OUT/'patch-preflight';scratch.mkdir()
for name in ['Kernel.swift','World.swift']:
 t=scratch/'Sources/BalloonWorld2'/name;t.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(BASE/name,t)
r=subprocess.run(['patch','--batch','--forward','--dry-run','-p1','-i',str((OUT/'candidate.diff').resolve())],cwd=scratch,text=True,capture_output=True,timeout=10)
(OUT/'patch-preflight.txt').write_text(r.stdout+r.stderr);assert r.returncode==0
manifest=dict(baseline_head=head,baseline_source_sha256={n:sha(BASE/n) for n in ['Kernel.swift','World.swift']},candidate_source_sha256={n:sha(CAND/n) for n in ['Kernel.swift','World.swift']},patch_sha256=sha(OUT/'candidate.diff'),default_buffered=False,cohort_bench_both_arms_on=True,initial_values_loop_only=True,fold_Schur_factor_gradient_unchanged=True,retry_mode_propagated=True,world_main_and_friction_predictor_propagated=True,production_source_unchanged=all(sha(ROOT/'Sources/BalloonWorld2'/n)==sha(BASE/n) for n in ['Kernel.swift','World.swift']),patch_dry_run_exit_code=r.returncode,compiled=False,tests_run=False,performance_measured=False,production_applied=False)
dump(OUT/'manifest.json',manifest);print(json.dumps(manifest,ensure_ascii=False))
