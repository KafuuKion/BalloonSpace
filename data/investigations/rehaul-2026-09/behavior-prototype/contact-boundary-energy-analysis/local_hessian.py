#!/usr/bin/env python3
"""One fixed PE+PE-PP corner: exact chain-rule derivatives and one FD check."""

import json
import math

import numpy as np


N = 8
X = np.array([0.0, 0.5, -1.0, 1.0, 0.0, 0.0, 1.0, 1.0])
STEP = 1e-4  # Finite-difference verification only, in the example length unit.


class Jet:
    def __init__(self, value, gradient=None, hessian=None):
        self.value = float(value)
        self.gradient = np.zeros(N) if gradient is None else gradient
        self.hessian = np.zeros((N, N)) if hessian is None else hessian

    def __add__(self, other):
        other = as_jet(other)
        return Jet(self.value + other.value, self.gradient + other.gradient, self.hessian + other.hessian)

    __radd__ = __add__

    def __neg__(self):
        return Jet(-self.value, -self.gradient, -self.hessian)

    def __sub__(self, other):
        return self + -as_jet(other)

    def __rsub__(self, other):
        return as_jet(other) - self

    def __mul__(self, other):
        other = as_jet(other)
        return Jet(
            self.value * other.value,
            self.gradient * other.value + other.gradient * self.value,
            self.hessian * other.value + other.hessian * self.value
            + np.outer(self.gradient, other.gradient) + np.outer(other.gradient, self.gradient),
        )

    __rmul__ = __mul__

    def unary(self, value, first, second):
        return Jet(value, first * self.gradient, first * self.hessian + second * np.outer(self.gradient, self.gradient))

    def sqrt(self):
        root = math.sqrt(self.value)
        return self.unary(root, 0.5 / root, -0.25 / (self.value * root))

    def log(self):
        return self.unary(math.log(self.value), 1.0 / self.value, -1.0 / (self.value * self.value))

    def reciprocal(self):
        return self.unary(1.0 / self.value, -1.0 / self.value**2, 2.0 / self.value**3)

    def __truediv__(self, other):
        return self * as_jet(other).reciprocal()


def as_jet(value):
    return value if isinstance(value, Jet) else Jet(value)


def variable(value, index):
    gradient = np.zeros(N)
    gradient[index] = 1.0
    return Jet(value, gradient)


def barrier(d):
    return -(d - 1.0) * (d - 1.0) * d.log()


def pe_distance(q, a, b):
    ex, ey = b[0] - a[0], b[1] - a[1]
    rx, ry = q[0] - a[0], q[1] - a[1]
    return (ex * ry - ey * rx) / (ex * ex + ey * ey).sqrt()


def jet_energy(x):
    j = [variable(value, index) for index, value in enumerate(x)]
    q, a, m, b = (j[i:i + 2] for i in (0, 2, 4, 6))
    dx, dy = q[0] - m[0], q[1] - m[1]
    pp = (dx * dx + dy * dy).sqrt()
    return barrier(pe_distance(q, a, m)) + barrier(pe_distance(q, m, b)) - barrier(pp)


def scalar_energy(x):
    q, a, m, b = (x[i:i + 2] for i in (0, 2, 4, 6))

    def point_edge_distance(p, u, v):
        edge = v - u
        t = np.dot(p - u, edge) / np.dot(edge, edge)
        closest = u + np.clip(t, 0.0, 1.0) * edge
        return np.linalg.norm(p - closest)

    def scalar_barrier(d):
        return -(d - 1.0) ** 2 * math.log(d)

    return scalar_barrier(point_edge_distance(q, a, m)) + scalar_barrier(point_edge_distance(q, m, b)) - scalar_barrier(np.linalg.norm(q - m))


def interior_projection_and_positive_cross(x, first, second):
    q = x[:2]
    a, b = x[first:first + 2], x[second:second + 2]
    edge = b - a
    return 0.0 < np.dot(q - a, edge) / np.dot(edge, edge) < 1.0 and np.linalg.det(np.column_stack((edge, q - a))) > 0.0


def finite_difference(x):
    gradient = np.zeros(N)
    hessian = np.zeros((N, N))
    center = scalar_energy(x)
    for i in range(N):
        axis_i = np.eye(N)[i] * STEP
        gradient[i] = (scalar_energy(x + axis_i) - scalar_energy(x - axis_i)) / (2 * STEP)
        hessian[i, i] = (scalar_energy(x + axis_i) - 2 * center + scalar_energy(x - axis_i)) / STEP**2
        for j in range(i):
            axis_j = np.eye(N)[j] * STEP
            hessian[i, j] = (
                scalar_energy(x + axis_i + axis_j) - scalar_energy(x + axis_i - axis_j)
                - scalar_energy(x - axis_i + axis_j) + scalar_energy(x - axis_i - axis_j)
            ) / (4 * STEP**2)
            hessian[j, i] = hessian[i, j]
    return gradient, hessian


def spectral_case(name, free, gradient, hessian):
    g = gradient[free]
    h = hessian[np.ix_(free, free)]
    eigenvalues, eigenvectors = np.linalg.eigh(h)
    tolerance = 100 * np.finfo(float).eps * len(free) * max(1.0, np.max(np.abs(eigenvalues)))
    positive = eigenvalues > tolerance
    negative = eigenvalues < -tolerance
    null = ~(positive | negative)
    positive_component = eigenvectors[:, positive] @ (eigenvectors[:, positive].T @ g)
    negative_component = eigenvectors[:, negative] @ (eigenvectors[:, negative].T @ g)
    null_component = eigenvectors[:, null] @ (eigenvectors[:, null].T @ g)
    outside = g - positive_component
    return {
        "name": name,
        "freeDofIndices": free,
        "freeGradient": g.tolist(),
        "freeHessian": h.tolist(),
        "eigenvalues": eigenvalues.tolist(),
        "positiveEigenvalueTolerance": tolerance,
        "positiveEigenvalueCount": int(np.count_nonzero(positive)),
        "negativeEigenvalueCount": int(np.count_nonzero(negative)),
        "nearZeroEigenvalueCount": int(np.count_nonzero(null)),
        "gradientNorm": float(np.linalg.norm(g)),
        "gradientOutsidePositiveSpace": outside.tolist(),
        "outsideNorm": float(np.linalg.norm(outside)),
        "outsideFraction": float(np.linalg.norm(outside) / np.linalg.norm(g)),
        "negativeSpaceGradientNorm": float(np.linalg.norm(negative_component)),
        "nearZeroSpaceGradientNorm": float(np.linalg.norm(null_component)),
    }


assert interior_projection_and_positive_cross(X, 2, 4)
assert interior_projection_and_positive_cross(X, 4, 6)
energy = jet_energy(X)
fd_gradient, fd_hessian = finite_difference(X)
gradient_error = float(np.max(np.abs(energy.gradient - fd_gradient)))
hessian_error = float(np.max(np.abs(energy.hessian - fd_hessian)))
assert math.isclose(energy.value, scalar_energy(X), rel_tol=1e-13)
assert gradient_error < 1e-6
assert hessian_error < 1e-5
assert np.max(np.abs(energy.hessian - energy.hessian.T)) < 1e-12

cases = [
    spectral_case("allFourParticlesFree", list(range(N)), energy.gradient, energy.hessian),
    spectral_case("outerTargetEndpointsFixed", [0, 1, 4, 5], energy.gradient, energy.hessian),
]

print(json.dumps({
    "coordinates": "qx,qy,ax,ay,mx,my,bx,by",
    "x": X.tolist(),
    "energyDefinition": "b(distance(q, segment(a,m))) + b(distance(q, segment(m,b))) - b(distance(q,m)); h=1",
    "energy": energy.value,
    "gradient": energy.gradient.tolist(),
    "hessian": energy.hessian.tolist(),
    "finiteDifferenceStep": STEP,
    "finiteDifferenceMaxAbsGradientError": gradient_error,
    "finiteDifferenceMaxAbsHessianError": hessian_error,
    "cases": cases,
}, indent=2))
