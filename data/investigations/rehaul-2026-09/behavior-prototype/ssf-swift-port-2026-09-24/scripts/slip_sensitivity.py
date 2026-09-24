"""R14 (literal Neumann flow with tangential slip of the hole vertices, hole_slip='flow') sensitivity of the Python
generator itself: the same input with every normal boundary coordinate perturbed by a deterministic +-1e-15 m
(a few ulp) is generated again; the max endpoint difference is compared with the Swift-Python difference.
Metric: the largest per-coordinate |x - y| of the max key frame (*_maxAbs_m, the metric of equivalence-red.json);
the largest per-vertex Euclidean distance is listed as *_maxNorm_m.
Usage: python3 slip_sensitivity.py <name> <normal.balloonmesh> <swift.balloonmesh or -> ...
(the README run: treble, syn-ellhole5 and syn-chole of R14 with the Swift regenerations sw/red-regen/g052, g054, g055)"""
import json
import sys
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.abspath(os.path.join(HERE, '..', '..', 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts')))
import ssf_generator as gen  # noqa: E402

orig_init = gen.NormalInput.__init__


def run(path, eps):
    def init(self, p):
        orig_init(self, p)
        if eps:
            rng = np.random.default_rng(0)
            self.P = self.P + eps * rng.choice([-1.0, 1.0], size=self.P.shape)
            self.Xn = np.vstack([self.P, self.Wm @ self.P])
    gen.NormalInput.__init__ = init
    try:
        a, sc, ctx = gen.generate(path, dict(hole_slip='flow'))
        return ctx['M'], None
    except gen.GenerationFailure as e:
        return None, e.code
    finally:
        gen.NormalInput.__init__ = orig_init


out = {}
args = sys.argv[1:]
for i in range(0, len(args), 3):
    name, path, sw = args[i:i + 3]
    M0, f0 = run(path, 0.0)
    M1, f1 = run(path, 1e-15)
    e = dict(unperturbedFailure=f0, perturbedFailure=f1)
    if M0 is not None and M1 is not None:
        e['pythonSelfPerturbation_maxAbs_m'] = float(np.max(np.abs(M0 - M1)))
        e['pythonSelfPerturbation_maxNorm_m'] = float(np.max(np.linalg.norm(M0 - M1, axis=1)))
    if sw != '-' and not os.path.exists(sw):
        e['swift'] = 'no asset (Swift generation failed)'
    elif sw != '-' and M0 is not None:
        b = json.load(open(sw))
        S = np.array([[q['x'], q['y']] for q in b['keyframes']['max']])
        e['swiftVsPython_maxAbs_m'] = float(np.max(np.abs(M0 - S)))
        e['swiftVsPython_maxNorm_m'] = float(np.max(np.linalg.norm(M0 - S, axis=1)))
    out[name] = e
    print(name, e, flush=True)
json.dump(out, open(os.path.join(HERE, '..', 'results', 'r14-slip-sensitivity.json'), 'w'), indent=1)
