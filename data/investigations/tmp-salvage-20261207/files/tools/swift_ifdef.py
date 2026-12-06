#!/usr/bin/env python3
"""Evaluate Swift #if/#elseif/#else/#endif blocks against a fixed flag set.

Usage:
  swift_ifdef.py report  <profile.json> <root>        # count dead lines per file/flag
  swift_ifdef.py strip   <profile.json> <root> [files] # rewrite files, removing dead branches

Conditions with unknown function-like tests (os(), canImport(), arch(), swift(), compiler(),
targetEnvironment(), hasFeature()) are treated as UNKNOWN; blocks whose selection depends on an
UNKNOWN are left untouched. DEBUG is treated as undefined (release). Only module-defined flags
are true; every other bare identifier is false.
"""
import json, re, sys, os

TOKEN = re.compile(r"\s*(\|\||&&|!|\(|\)|[A-Za-z_][A-Za-z_0-9]*\s*\([^()]*\)|[A-Za-z_][A-Za-z_0-9]*)")
UNKNOWN = object()
# Build-time/environment dependent flags: never resolve these.
UNKNOWN_FLAGS = {'DEBUG', 'BALLOONSPACE_WINDOW_CAPTURE_QA', 'BALLOONSPACE_CANDIDATE_CONTROL_SOCKET'}


def tokenize(expr):
    pos, out = 0, []
    expr = expr.split('//')[0].strip()
    while pos < len(expr):
        m = TOKEN.match(expr, pos)
        if not m:
            raise ValueError(f"cannot tokenize {expr!r} at {pos}")
        out.append(m.group(1).strip())
        pos = m.end()
    return out


def evaluate(expr, flags):
    toks = tokenize(expr)
    i = 0

    def peek():
        return toks[i] if i < len(toks) else None

    def nxt():
        nonlocal i
        t = toks[i]
        i += 1
        return t

    def lnot(v):
        return UNKNOWN if v is UNKNOWN else (not v)

    def land(a, b):
        if a is False or b is False:
            return False
        if a is UNKNOWN or b is UNKNOWN:
            return UNKNOWN
        return True

    def lor(a, b):
        if a is True or b is True:
            return True
        if a is UNKNOWN or b is UNKNOWN:
            return UNKNOWN
        return False

    def primary():
        t = nxt()
        if t == '!':
            return lnot(primary())
        if t == '(':
            v = orexpr()
            assert nxt() == ')'
            return v
        if '(' in t:
            name = t.split('(')[0].strip()
            arg = t[t.index('(') + 1:-1].strip()
            if name == 'os':
                return arg == 'macOS'
            if name == 'arch':
                return arg == 'arm64'
            if name == 'canImport':
                return UNKNOWN
            return UNKNOWN
        if t in ('true',):
            return True
        if t in ('false',):
            return False
        if t in UNKNOWN_FLAGS:
            return UNKNOWN
        return t in flags

    def andexpr():
        v = primary()
        while peek() == '&&':
            nxt()
            v = land(v, primary())
        return v

    def orexpr():
        v = andexpr()
        while peek() == '||':
            nxt()
            v = lor(v, andexpr())
        return v

    v = orexpr()
    if i != len(toks):
        raise ValueError(f"trailing tokens in {expr!r}")
    return v


DIRECTIVE = re.compile(r"^\s*#(if|elseif|else|endif)\b(.*)$")


def parse_blocks(lines):
    """Return list of top-level-or-nested blocks: dict(start, branches=[(kind, cond, line)], end)."""
    stack, blocks = [], []
    for n, line in enumerate(lines):
        m = DIRECTIVE.match(line)
        if not m:
            continue
        kind, rest = m.group(1), m.group(2).strip()
        if kind == 'if':
            stack.append({'branches': [('if', rest, n)], 'end': None, 'depth': len(stack)})
        elif kind in ('elseif', 'else'):
            stack[-1]['branches'].append((kind, rest, n))
        else:
            b = stack.pop()
            b['end'] = n
            blocks.append(b)
    assert not stack, 'unbalanced #if'
    return blocks


def select(block, flags):
    """Return index of the live branch, -1 if none is live, or None if unknown."""
    for idx, (kind, cond, _) in enumerate(block['branches']):
        if kind == 'else':
            return idx
        v = evaluate(cond, flags)
        if v is UNKNOWN:
            return None
        if v:
            return idx
    return -1


def plan(lines, flags):
    """Compute per-line keep mask after resolving all decidable blocks."""
    blocks = parse_blocks(lines)
    keep = [True] * len(lines)
    dead = 0
    for b in blocks:
        sel = select(b, flags)
        if sel is None:
            continue
        br = b['branches']
        bounds = [x[2] for x in br] + [b['end']]
        for idx in range(len(br)):
            lo, hi = bounds[idx], bounds[idx + 1]
            keep[lo] = False  # directive line
            if idx != sel:
                for k in range(lo + 1, hi):
                    if keep[k]:
                        dead += 1
                    keep[k] = False
        keep[b['end']] = False
    return keep, dead


def module_files(profile, root):
    out = []
    for mod, files in profile['sources'].items():
        flags = set(profile['modules'][mod])
        for f in files:
            out.append((mod, os.path.join(root, 'Sources', mod, f), flags))
    return out


def main():
    mode, prof_path, root = sys.argv[1], sys.argv[2], sys.argv[3]
    profile = json.load(open(prof_path))
    only = set(os.path.abspath(p) for p in sys.argv[4:])
    total_dead = total = 0
    rows = []
    for mod, path, flags in module_files(profile, root):
        if only and os.path.abspath(path) not in only:
            continue
        lines = open(path, encoding='utf-8').read().split('\n')
        keep, dead = plan(lines, flags)
        total += len(lines)
        total_dead += dead
        if dead:
            rows.append((dead, path))
        if mode == 'strip' and dead + keep.count(False):
            new = [l for l, k in zip(lines, keep) if k]
            if new != lines:
                open(path, 'w', encoding='utf-8').write('\n'.join(new))
    rows.sort(reverse=True)
    for d, p in rows[:40]:
        print(f"{d:8d}  {os.path.relpath(p, root)}")
    print(f"dead {total_dead} / {total} compiled-file lines")


if __name__ == '__main__':
    main()
