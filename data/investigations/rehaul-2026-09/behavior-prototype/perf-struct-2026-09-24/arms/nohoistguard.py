#!/usr/bin/env python3
"""perf-struct red control for the par arm's eviction guard (apply after par): removes the guard, so every pass with more
than one pending island hoists all pattern-cache lookups before any solve, as the first version of par.py did. With
STRUCT_PATTERN_CACHE_CAPACITY below the number of pending islands and the Accelerate backend, a later lookup of the pass
evicts, and releases with SparseCleanup, the symbolic factorization of an island not yet solved. Used only to show that
the eviction gate (README「审查与修复」P4) can fail; never part of a measured arm.
"""
import sys
from common import edit

edit(f"{sys.argv[1]}/World.swift", [
    ("hoist guard", "let hoistLookups = pending.count > 1 && (patternCache.capacity == 0 || pending.count <= patternCache.capacity)",
     "let hoistLookups = pending.count > 1"),
])
