#!/usr/bin/env python3
"""Create one P3-C2 negative-control World.swift without editing the checkout."""
import pathlib
import sys

source, target, control = map(str, sys.argv[1:4])
world = pathlib.Path(source).read_text()
needle = """let sharedExcluded = a >= 0 && b >= 0 && a != b && groups[a] != nil && groups[a] == groups[b]
                && excluded[first] && excluded[second]"""
replacements = {
    "RC1": """let sharedExcluded = a >= 0 && b >= 0 && a != b && (groups[a] != nil || groups[b] != nil)
                && (excluded[first] || excluded[second])""",
    "RC4": """let sharedExcluded = a >= 0 && b >= 0 && a != b && groups[a] != nil && groups[a] == groups[b]""",
}
if control not in replacements or world.count(needle) != 1:
    raise SystemExit("unknown control or source anchor changed")
mutant = world.replace(needle, replacements[control])
if control == "RC4":
    # Swift's warnings-as-errors build still requires the now-unneeded mask to be consumed.
    mask = "let excluded = layout.ccdNozzleExcluded"
    if mutant.count(mask) != 1:
        raise SystemExit("RC4 mask anchor changed")
    mutant = mutant.replace(mask, mask + "\n        _ = excluded")
pathlib.Path(target).write_text(mutant)
