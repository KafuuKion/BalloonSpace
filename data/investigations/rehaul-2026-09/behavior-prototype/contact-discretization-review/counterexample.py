#!/usr/bin/env python3
"""One fixed-parameter point-edge split example; no project physics code is run."""
import json
import math
from pathlib import Path

D_HAT_M = 1e-5
D_M = D_HAT_M / 2
KAPPA_N_PER_M = 1.0  # illustrative, held identical for every point-edge term


def beta(z: float) -> float:
    return -((z - 1.0) ** 2) * math.log(z)


def beta_prime(z: float) -> float:
    return -2.0 * (z - 1.0) * math.log(z) - ((z - 1.0) ** 2) / z


z = D_M / D_HAT_M
energy_per_pair_j = KAPPA_N_PER_M * D_HAT_M**2 * beta(z)
force_per_pair_n = -KAPPA_N_PER_M * D_HAT_M * beta_prime(z)
result = {
    "scope": "isolated point-edge barrier sum; not complete-body force or dynamic measurement",
    "geometry": {
        "a": [-1.0, 0.0],
        "b": [1.0, 0.0],
        "v": [0.0, D_M],
        "split_point_m": [0.0, 0.0],
        "original_min_distance_m": D_M,
        "split_subedge_distances_m": [D_M, D_M],
    },
    "parameters": {
        "d_hat_m": D_HAT_M,
        "d_m": D_M,
        "z": z,
        "kappa_n_per_m": KAPPA_N_PER_M,
        "kappa_is_illustrative": True,
    },
    "barrier": {
        "beta": beta(z),
        "beta_prime": beta_prime(z),
        "energy_per_pair_j": energy_per_pair_j,
        "outward_normal_force_per_pair_n": force_per_pair_n,
    },
    "cases": {
        "unsplit": {
            "pair_count": 1,
            "energy_j": energy_per_pair_j,
            "outward_normal_force_n": force_per_pair_n,
        },
        "split_at_collinear_midpoint": {
            "pair_count": 2,
            "energy_j": 2.0 * energy_per_pair_j,
            "outward_normal_force_n": 2.0 * force_per_pair_n,
        },
    },
    "ratios_split_over_unsplit": {
        "energy": 2.0,
        "query_point_outward_normal_force": 2.0,
    },
    "interpretation": "The two subedges share the midpoint as an endpoint; each point-edge term has the same distance and query-point normal, so direct summation counts the same local contribution twice.",
}

out = Path(__file__).with_name("counterexample.json")
out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
print(json.dumps(result, ensure_ascii=False, indent=2))
