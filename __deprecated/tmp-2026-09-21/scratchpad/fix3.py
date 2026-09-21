p='Tests/BalloonCoreTests/UnifiedEnergyTests.swift'
s=open(p).read()
old = '''            var worst = 0.0
            for (k, lam) in hoop.hoopLambdas(rest).enumerated() {'''
new = '''            let bundle = makeUnifiedTerms(balloon, env: env, options: options())
            lines.append(String(format:
                "  旋转体V_std = %.6e m³；n_std'·R·T = %.6e J（legacy %.6e J，**比 %.4f**）；参考缩放f = %.6f",
                bundle.standardVolume, bundle.standardNRT, bundle.legacyNRT,
                bundle.standardNRT / Swift.max(bundle.legacyNRT, 1e-30), bundle.referenceScale))
            var worst = 0.0
            for (k, lam) in hoop.hoopLambdas(rest).enumerated() {'''
assert old in s; s=s.replace(old,new,1)
open(p,'w').write(s)
print("ok")
