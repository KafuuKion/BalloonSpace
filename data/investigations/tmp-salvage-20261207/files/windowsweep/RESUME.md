# Thread S (window sweep) RESUME — DONE 2026-12-06

Worktree: ~/Documents/Dev/BalloonSpace/data/worktrees/windowsweep (branch claude/2d-windowsweep, from 6b0fea09)
Commits (not pushed): 957f18cd (fix + tests + probe mode wsweep + known-issues doc), 8df148e1 (HANDOFF-PROGRESS).

## Result
- Default windowSweepCarry 1 (re-step refused swept frame once, rigid carry: windowSweepCarryCompression 0).
- Options off: windowSweepCarryOnBackoff (wsweepbo; Donut/Treble pass-through), windowSweepCarry 2 (wsweep=2).
- Gates on p-final (= committed source): ident ALL IDENTICAL (ident.txt), feel unchanged (feel.txt),
  runset/vscore byte-identical (rs-vcmp.txt, vs-vcmp.txt), tests t5.log 45 pass / 5 known issues.

## Kept here (99 MB)
- p-final: frozen probe of 957f18cd source (git diff md5 in p-final.srcmd5).
- m-base (pre-fix), m-c1 (k0.5 retry), m-c2k0 / m-c2k5 (mode 2), m-final (default), m-final-bo (option),
  m-final-amr (throw subset + areamouthrigid=1): all.csv + vsp events. `python3 tools/summ.py <dir> [--rows]`.
- ro-base.csv / ro-final.csv: retreat switches off, throw subset.
- tools/: matrix.sh, summ.py, gates.sh.
Removed: build/ and tbuild/ caches, superseded probes (p-base, p-c1, p-c3, p-dbg) and runs (m-c2k25, m-c3bo,
m-c1k0 = m-final subset, m-final-sub), byte-identical gate outputs (rs-*/vs-* dirs; summaries kept).
