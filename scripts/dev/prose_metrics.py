#!/usr/bin/env python3
"""Context-cost metrics for the repository's prose (read-only).

Usage:
  python3 scripts/dev/prose_metrics.py [--rev REV]
  python3 scripts/dev/prose_metrics.py --coverage OLD_FILE NEW_FILE

Default mode reports, for tracked Markdown at REV (default: the working tree):
- the must-read sets: what AGENTS.md tells every agent to read first, and what an
  agent joining the 2D line reads in addition;
- tracked .md reachable from AGENTS.md/README.md within two link hops;
- relative links in live docs whose target is missing, split into
  "ignored local data", "never committed on any ref" and "was committed, now gone";
- the largest tracked prose files.
Sizes are characters (CJK-heavy text: roughly one token per 1-1.5 characters).

--coverage splits OLD_FILE into sentences and lists those that do not appear
verbatim in NEW_FILE, so a rewrite can be checked sentence by sentence.

Made for the 2026-12-07 prose audit (docs/reviews/prose-audit-20261207.md).
"""
import collections
import os
import re
import subprocess
import sys


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True).stdout


def coverage(old_path, new_path):
    old = open(old_path, encoding="utf-8").read()
    new = re.sub(r"\s+", " ", open(new_path, encoding="utf-8").read())
    body = re.sub(r"^#.*$", "", old, flags=re.M)
    parts = re.split(r"(?<=[.;:])\s+|\n+", body)
    sents = [re.sub(r"\s+", " ", s).strip(" -*0123456789.") for s in parts]
    sents = [s for s in sents if len(s) > 12]
    missing = [s for s in sents if s not in new]
    print(f"sentences in old: {len(sents)}; verbatim in new: {len(sents) - len(missing)}; reworded or merged: {len(missing)}")
    for s in missing:
        print("  -", s)


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "--coverage":
        coverage(sys.argv[2], sys.argv[3])
        return
    rev = None
    if len(sys.argv) == 3 and sys.argv[1] == "--rev":
        rev = sys.argv[2]
    os.chdir(git("rev-parse", "--show-toplevel").strip())

    if rev:
        tracked = set(git("ls-tree", "-r", "--name-only", rev).split("\n")) - {""}
    else:
        tracked = set(git("ls-files").split("\n")) - {""}
    md = sorted(f for f in tracked if f.endswith(".md"))
    cache = {}

    def text(p):
        if p not in cache:
            if rev:
                r = subprocess.run(["git", "show", f"{rev}:{p}"], capture_output=True)
                cache[p] = r.stdout.decode("utf-8", "replace") if r.returncode == 0 else ""
            else:
                try:
                    cache[p] = open(p, encoding="utf-8").read()
                except OSError:
                    cache[p] = ""
        return cache[p]

    link_re = re.compile(r"\]\(([^)\s#]+)(?:#[^)]*)?\)")

    def links(p):
        t = text(p)
        for m in link_re.finditer(t):
            u = m.group(1)
            if re.match(r"^[a-z]+:", u):
                continue
            tgt = os.path.normpath(os.path.join(os.path.dirname(p), u))
            yield u, tgt, t.count("\n", 0, m.start()) + 1

    def exists(tgt):
        if tgt in tracked:
            return True
        prefix = tgt.rstrip("/") + "/"
        if any(f.startswith(prefix) for f in tracked):
            return True
        return os.path.exists(tgt) and not rev

    core = ["AGENTS.md", "PROJECT_STATUS.md", "docs/requirements/confirmed-current.md",
            "docs/requirements/constraints.md", "PROJECT_LAYOUT.md",
            "docs/requirements/user-guidance-20261030/README.md", "docs/development-guide.md"]
    line2d = ["HANDOFF-PROGRESS.md", "docs/handoff/takeover-guide.md"]
    print(f"== revision: {rev or 'working tree'}")
    for name, group in (("core must-read (AGENTS 'Read first' 1-5)", core),
                        ("2D line additions (HANDOFF + takeover guide)", line2d)):
        print(f"\n== {name}")
        tot = 0
        for f in group:
            c = len(text(f)) if f in tracked else 0
            tot += c
            print(f"{c:8d}  {f}")
        print(f"{tot:8d}  TOTAL chars")

    seen = {"AGENTS.md": 0, "README.md": 0}
    queue = collections.deque(seen)
    while queue:
        f = queue.popleft()
        if seen[f] >= 2 or not f.endswith(".md"):
            continue
        for _, tgt, _ in links(f):
            if tgt in tracked and tgt not in seen:
                seen[tgt] = seen[f] + 1
                queue.append(tgt)
    print("\n== tracked .md reachable from AGENTS.md/README.md")
    for d in (0, 1, 2):
        fs = [f for f, h in seen.items() if h == d and f.endswith(".md")]
        print(f"hop {d}: {len(fs)} files, {sum(len(text(f)) for f in fs)} chars")

    live = [f for f in md if "/" not in f or f.startswith("docs/requirements/")
            or f in ("docs/development-guide.md", "data/README.md", "scripts/README.md",
                     "data/test-data/README.md", "data/archives/README.md",
                     "docs/handoff/takeover-guide.md", "docs/handoff/README.md")
            or f.startswith("docs/handoff/threads/") or f.startswith("docs/reviews/")
            or f.startswith("data/indexes/")]
    kinds = collections.Counter()
    gone = []
    history = {}
    for f in live:
        for u, tgt, line in links(f):
            if exists(tgt):
                continue
            if subprocess.run(["git", "check-ignore", "-q", tgt]).returncode == 0:
                kinds["ignored local data"] += 1
                continue
            if tgt not in history:
                history[tgt] = bool(git("log", "--all", "--format=%h", "-1", "--", tgt).strip())
            if history[tgt]:
                kinds["was committed, now gone"] += 1
                gone.append(f"{f}:{line} -> {u}")
            else:
                kinds["never committed on any ref"] += 1
    print(f"\n== missing link targets in {len(live)} live docs")
    for k in ("ignored local data", "never committed on any ref", "was committed, now gone"):
        print(f"{kinds[k]:6d}  {k}")
    for g in gone:
        print(f"        {g}")

    print("\n== largest tracked prose files (chars)")
    for c, f in sorted(((len(text(f)), f) for f in md), reverse=True)[:12]:
        print(f"{c:8d}  {f}")
    print(f"\ntracked .md files: {len(md)}, total chars {sum(len(text(f)) for f in md)}")


if __name__ == "__main__":
    main()
