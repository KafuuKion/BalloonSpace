"""R14 (literal Neumann flow with tangential slip of the hole vertices, hole_slip='flow') sensitivity of the Python
generator itself: the same input with every normal boundary coordinate perturbed by a deterministic +-1e-15 m
(a few ulp) is generated again; the max endpoint difference is compared with the Swift-Python difference.
Usage: python3 slip_sensitivity.py <name> <normal.balloonmesh> <swift.balloonmesh or -> ..."""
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
        e['pythonSelfPerturbationMaxDiff_m'] = float(np.max(np.linalg.norm(M0 - M1, axis=1)))
    if sw != '-' and M0 is not None:
        b = json.load(open(sw))
        S = np.array([[q['x'], q['y']] for q in b['keyframes']['max']])
        e['swiftVsPythonMaxDiff_m'] = float(np.max(np.linalg.norm(M0 - S, axis=1)))
    out[name] = e
    print(name, e, flush=True)
json.dump(out, open(os.path.join(HERE, '..', 'results', 'r14-slip-sensitivity.json'), 'w'), indent=1)
