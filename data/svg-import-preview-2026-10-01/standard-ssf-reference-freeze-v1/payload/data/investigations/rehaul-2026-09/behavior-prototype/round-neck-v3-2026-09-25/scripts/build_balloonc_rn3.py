"""RN2-2026-09-25: build a copy of balloonc whose outer-loop resampler accepts a spacing profile around the nozzle
(vertex densification of the neck), without touching the worktree's Sources.

  python3 build_balloonc_rn2.py [--work DIR]      -> prints the path of the built executable

The worktree's Sources/BalloonCore, Sources/BalloonMeshKit and Sources/balloonc are copied into DIR/pkg/Sources (default
$TMPDIR/rn2-balloonc), three string patches are applied to the copies, a minimal Package.swift is written and
`swift build -c release --product balloonc` runs there. The patches (all opt-in; without the new override key the
compile is byte-identical to the unpatched balloonc, checked in README section 8):
  * balloonc/main.swift: overrides key `neckSpacing` ([[arc_m, spacing_m], ...], arc length measured along the
    outline from the nozzle base = lip midpoint, both directions), passed to Partitioner.Options.neckSpacing;
  * Partitioner.swift: Options.neckSpacing (nil default), handed to Resampler.resample for the outer loop;
  * balloonc/main.swift: overrides key `legacyThroatAreaTolerance` (default 0.1 as before): the tolerance of the area-table
    check on balloonc's own 1.x-style keyframes for throats (the nozzle region of the densified neck drops by more than
    10 % there; the SSF generator replaces the keyframes and rebuilds the tables, certifier C4 checks the new ones);
  * balloonc/main.swift and Triangulator.swift: overrides keys `steinerSpacing` (absolute grid spacing of the interior
    Steiner points, m; default mean boundary edge x 1.6 as before) and `extraSteinerPoints` ([[x, y], ...] in the compile
    frame, m; appended after the grid when inside the material and not within 0.35 h of a grid point): the densified neck is narrower than the grid clearance,
    so without them its interior is boundary-only slivers, which fold at max on the rounded closing;
  * Resampler.swift: resample(..., spacingProfile:) -- when given, the density weight is 1/spacing(dist) with dist the
    ring arc distance to the base and spacing piecewise linear in dist (constant beyond the last pair); the curvature
    boost and the anchorSpan factor are not applied. Vertices still start half a spacing after the base, so the six
    nozzle vertices stay the three on each side of the lip midpoint.
"""
import argparse
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, *(['..'] * 6)))   # worktree root


def patch(path, old, new):
    s = open(path).read()
    if s.count(old) != 1:
        raise SystemExit(f'patch anchor not unique in {path}: {old[:60]!r}')
    open(path, 'w').write(s.replace(old, new))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--work', default=os.path.join(os.environ.get('TMPDIR', '/tmp'), 'rn2-balloonc'))
    a = ap.parse_args()
    pkg = os.path.join(a.work, 'pkg')
    src = os.path.join(pkg, 'Sources')
    if os.path.isdir(src):
        shutil.rmtree(src)
    os.makedirs(src)
    for t in ('BalloonCore', 'BalloonMeshKit', 'balloonc'):
        shutil.copytree(os.path.join(ROOT, 'Sources', t), os.path.join(src, t))
    with open(os.path.join(pkg, 'Package.swift'), 'w') as f:
        f.write('// swift-tools-version: 5.10\nimport PackageDescription\n'
                'let package = Package(name: "rn2balloonc", platforms: [.macOS(.v14)], targets: [\n'
                ' .target(name: "BalloonCore"), .target(name: "BalloonMeshKit", dependencies: ["BalloonCore"]),\n'
                ' .executableTarget(name: "balloonc", dependencies: ["BalloonCore", "BalloonMeshKit"])])\n')
    m = os.path.join(src, 'balloonc', 'main.swift')
    patch(m, '    var deflatedEllipseAxisRatio: Double?\n    var note: String?\n',
          '    var deflatedEllipseAxisRatio: Double?\n    /// RN2 patch: [[arc_m, spacing_m], ...] outer-loop spacing profile around the nozzle base\n'
          '    var neckSpacing: [[Double]]?\n    var note: String?\n')
    patch(m, '            if let v = ov.holeVertexCount { partOpts.holeVertexCount = v }\n',
          '            if let v = ov.holeVertexCount { partOpts.holeVertexCount = v }\n            partOpts.neckSpacing = ov.neckSpacing\n')
    patch(m, '    var neckSpacing: [[Double]]?\n    var note: String?\n',
          '    var neckSpacing: [[Double]]?\n    /// RN2 patch: relative-drop tolerance of the legacy (1.x keyframe) throat area tables (default 0.1)\n'
          '    var legacyThroatAreaTolerance: Double?\n    var note: String?\n')
    patch(m, '            tables = try AreaTableBuilder.build(plan: plan, keyframes: kf)\n',
          '            tables = try AreaTableBuilder.build(plan: plan, keyframes: kf, throatTolerance: ov?.legacyThroatAreaTolerance ?? 0.1)\n')
    patch(m, '    var legacyThroatAreaTolerance: Double?\n',
          '    var legacyThroatAreaTolerance: Double?\n    /// RN2 patch: absolute Steiner grid spacing (m) and extra interior points [[x, y], ...] (m, compile frame)\n'
          '    var steinerSpacing: Double?\n    var extraSteinerPoints: [[Double]]?\n')
    patch(m, '        let interior = try Triangulator.build(positions: plan.positions, loops: plan.loops)\n',
          '        let interior = try Triangulator.build(positions: plan.positions, loops: plan.loops, steinerSpacing: ov?.steinerSpacing,\n'
          '                                              extraSteiner: (ov?.extraSteinerPoints ?? []).map { Vector2(x: $0[0], y: $0[1]) })\n')
    t = os.path.join(src, 'BalloonMeshKit', 'Triangulator.swift')
    patch(t, '    public static func build(positions: [Vector2], loops: [LoopInfo], options: Options = Options()) throws -> InteriorMesh {\n',
          '    public static func build(positions: [Vector2], loops: [LoopInfo], options: Options = Options(), steinerSpacing: Double? = nil,\n'
          '                             extraSteiner: [Vector2] = []) throws -> InteriorMesh {\n')
    patch(t, '        let h = meanEdge * options.steinerSpacingFactor\n', '        let h = steinerSpacing ?? meanEdge * options.steinerSpacingFactor\n')
    patch(t, '        let all = positions + interior\n',
          '        // RN2 patch: explicit extra Steiner points (inside the material; kept even closer to the boundary than the grid)\n'
          '        let gridCount = interior.count\n'
          '        for p in extraSteiner where insideMaterial(p, positions, loops: loops)\n'
          '            && !interior[0..<gridCount].contains(where: { $0.distance(to: p) < 0.35 * h }) { interior.append(p) }\n'
          '        let all = positions + interior\n')
    p = os.path.join(src, 'BalloonMeshKit', 'Partitioner.swift')
    patch(p, '        public var ringHoleVisibility: Double = 0.6\n',
          '        public var ringHoleVisibility: Double = 0.6\n        /// RN2 patch: outer-loop spacing profile [[arc_m, spacing_m], ...] around the nozzle base (nil: unchanged)\n'
          '        public var neckSpacing: [[Double]]? = nil\n')
    patch(p, 'curvatureBoost: options.curvatureBoost, anchorSpan: input.nozzle.width)',
          'curvatureBoost: options.curvatureBoost, anchorSpan: input.nozzle.width,\n'
          '                                       spacingProfile: options.neckSpacing)')
    r = os.path.join(src, 'BalloonMeshKit', 'Resampler.swift')
    patch(r, '                                anchorSpan: Double? = nil) -> [Vector2] {',
          '                                anchorSpan: Double? = nil, spacingProfile: [[Double]]? = nil) -> [Vector2] {')
    patch(r, '        // 加权累计\n',
          '        // RN2 patch: explicit spacing profile around the base replaces the curvature and anchor weights\n'
          '        if let prof = spacingProfile, prof.count >= 1, anchor != nil {\n'
          '            func spacing(_ d: Double) -> Double {\n'
          '                if d <= prof[0][0] { return prof[0][1] }\n'
          '                for k in 1..<prof.count where d <= prof[k][0] {\n'
          '                    let f = (d - prof[k - 1][0]) / max(prof[k][0] - prof[k - 1][0], 1e-18)\n'
          '                    return prof[k - 1][1] + f * (prof[k][1] - prof[k - 1][1])\n'
          '                }\n'
          '                return prof[prof.count - 1][1]\n'
          '            }\n'
          '            for i in 0..<dense {\n'
          '                let arc = total * Double(i) / Double(dense)\n'
          '                weight[i] = 1.0 / spacing(min(arc, total - arc))\n'
          '            }\n'
          '        }\n'
          '        // 加权累计\n')
    # the dense pre-sampling must resolve the fine spacing: at least 8 dense points per finest spacing
    patch(r, '        let dense = max(count * 8, 512)\n',
          '        var dense = max(count * 8, 512)\n'
          '        if let prof = spacingProfile, let smin = prof.map({ $0[1] }).min(), smin > 0 {\n'
          '            dense = max(dense, Int(cumulativeLengths(pts).last! / smin * 16))\n'
          '        }\n')
    cmd = ['swift', 'build', '-c', 'release', '--product', 'balloonc', '--package-path', pkg,
           '--scratch-path', os.path.join(a.work, 'build')]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode:
        sys.stderr.write(res.stdout[-3000:] + res.stderr[-3000:])
        raise SystemExit('swift build failed')
    print(os.path.join(a.work, 'build', 'release', 'balloonc'))


if __name__ == '__main__':
    main()
