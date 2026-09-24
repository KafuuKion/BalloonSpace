"""Recursive comparison of a Swift certificate (or sidecar) against the Python one.

Leaves present in both: numbers are compared by absolute and relative difference, booleans, integers used as counts or
indices and strings must be equal (reported as 'mismatch'); keys present in only one side are listed. Used by
port_checks.py; no project code imported.
"""
import math


def walk(a, b, path=''):
    """yield (path, kind, a, b) for every leaf pair; kind in num, exact, only_a, only_b"""
    if isinstance(a, dict) and isinstance(b, dict):
        for k in a:
            if k in b:
                yield from walk(a[k], b[k], f'{path}.{k}' if path else k)
            else:
                yield (f'{path}.{k}', 'only_a', a[k], None)
        for k in b:
            if k not in a:
                yield (f'{path}.{k}', 'only_b', None, b[k])
        return
    if isinstance(a, list) and isinstance(b, list):
        if len(a) != len(b):
            yield (path, 'exact', f'len {len(a)}', f'len {len(b)}')
            return
        for i, (x, y) in enumerate(zip(a, b)):
            yield from walk(x, y, f'{path}[{i}]')
        return
    if isinstance(a, bool) or isinstance(b, bool) or isinstance(a, str) or isinstance(b, str) or a is None or b is None:
        yield (path, 'exact', a, b)
        return
    if isinstance(a, int) and isinstance(b, int):
        yield (path, 'exact', a, b)
        return
    yield (path, 'num', float(a), float(b))


LARGE = 1e-6        # README gate: numbers with max(|x|, |y|) > LARGE are compared by relative difference
SMALL_ABS_TOL = 1e-9  # numbers at or below LARGE (round-off near zero) are compared by absolute difference
LARGE_REL_TOL = 1e-6


def compare(a, b, ignore=(), rel_floor=1e-9):
    """returns dict(mismatches=[...], maxAbs, maxRel, worstPath, only=[...], maxRelLarge, worstLargePath, maxAbsSmall,
    worstSmallPath, intMismatches=[...], otherMismatches=[...]); ignore: path prefixes to skip.
    maxRel is the relative difference with the denominator floored at rel_floor (kept for continuity, not a gate);
    maxRelLarge / maxAbsSmall are the quantities of the README gate (split at LARGE)."""
    mism, only, ints, other = [], [], [], []
    max_abs, max_rel, worst = 0.0, 0.0, None
    rel_large, worst_large, abs_small, worst_small = 0.0, None, 0.0, None
    for path, kind, x, y in walk(a, b):
        if any(path.startswith(p) for p in ignore):
            continue
        if kind == 'num':
            if math.isnan(x) and math.isnan(y) or x == y:
                continue
            if math.isinf(x) or math.isinf(y) or math.isnan(x) or math.isnan(y):
                mism.append((path, x, y))
                other.append((path, x, y))
                continue
            d = abs(x - y)
            if d > max_abs:
                max_abs = d
            # relative difference of numbers that are pure round-off near zero is not informative: floored at rel_floor
            rr = d / max(abs(x), abs(y), rel_floor)
            if rr > max_rel:
                max_rel, worst = rr, path
            m = max(abs(x), abs(y))
            if m > LARGE:
                if d / m > rel_large:
                    rel_large, worst_large = d / m, path
            elif d > abs_small:
                abs_small, worst_small = d, path
        elif kind == 'exact':
            if x != y:
                mism.append((path, x, y))
                if isinstance(x, int) and isinstance(y, int) and not isinstance(x, bool) and not isinstance(y, bool):
                    ints.append((path, x, y))
                else:
                    other.append((path, x, y))
        else:
            only.append(path)
    return dict(mismatches=mism, maxAbs=max_abs, maxRel=max_rel, worstPath=worst, only=only, maxRelLarge=rel_large,
                worstLargePath=worst_large, maxAbsSmall=abs_small, worstSmallPath=worst_small, intMismatches=ints,
                otherMismatches=other)
