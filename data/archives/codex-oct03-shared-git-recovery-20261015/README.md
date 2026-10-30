# Oct03 shared Git recovery capsule (2026-10-15)

This local, independently tested capsule captures both shared object stores without changing their worktree registrations. It includes all current refs and all Git objects; the candidate store has three unreachable objects in a supplemental pack. Exact dirty/untracked source files are separately included in `worktree-deltas.tar.xz` with their manifest. Repository config/remotes and manager state are deliberately not copied.

## Source evidence

- `manifest.json`: source refs/object/worktree hashes and counts; current refs and object inventory are immutable baselines.
- `git/candidate.bundle`: all 37 refs in the 26-worktree common store (20,348 objects total). `git/candidate-unreachable.pack`: its three fsck-reported unreachable objects not reachable from refs.
- `git/readback.bundle`: the bare store backing `patch-readback`; it has one branch ref, 16,711 objects, and no unreachable objects. The bare repo's symbolic HEAD is unborn `main`; the linked checkout HEAD is recorded separately.
- `git/*-objects.tsv`, `*-refs.tsv`, `*-worktrees.porcelain`, `*-fsck-unreachable.txt`: exact source inventories, including the one-line shallow-boundary files needed before fetch during restore.
- `git/candidate-worktree-status.json`: all 26 checkout states and ignored path names/metadata. At capture 25 worktrees were clean and one had a modified tracked file plus one untracked file. Thirty-six ignored `.DS_Store`/`.pyc` entries totaling 256,165 bytes remain at source paths and are rebuildable/local metadata.
- `worktree-deltas.tar.xz` plus `worktree-deltas-manifest.json`: one modified tracked source file, one unique pixel-probe file and 10 readback source/evidence files. Hashes, modes, timestamps and exact provenance xattr values are recorded; restoration was checked in an isolated directory.

## Restore and verify Git objects

1. Extract the capsule into a new local directory. Both stores are shallow, so create an empty bare repo and install the recorded shallow boundary **before** fetching; a direct `git clone` fails because it traverses an intentionally absent parent.
2. For candidate: `git init --bare candidate.git`; copy `git/candidate-shallow.txt` to `candidate.git/shallow`; run `git --git-dir=candidate.git fetch git/candidate.bundle '+refs/*:refs/*'`; set `HEAD` with `git --git-dir=candidate.git symbolic-ref HEAD refs/heads/native/complete-mesh-and-phase-20261003`.
3. For readback: `git init --bare readback.git`; copy `git/readback-shallow.txt` to `readback.git/shallow`; fetch with `git --git-dir=readback.git fetch git/readback.bundle '+refs/*:refs/*'`; set its unborn `HEAD` to `refs/heads/main`.
4. In `candidate.git`, import the supplement: `git --git-dir=candidate.git index-pack --stdin < git/candidate-unreachable.pack`. Compare each repo's `for-each-ref` output and `cat-file --batch-all-objects --batch-check='%(objectname) %(objecttype) %(objectsize)'` output with its TSV. Run `git --git-dir=<repo> fsck --full --no-reflogs --unreachable`; candidate must report the same three OIDs and readback none.
5. `worktree-deltas.tar.xz` contains exact current file snapshots, not a product build. Apply the modified candidate source only at its recorded HEAD, and place untracked files at the recorded relative paths. Use the xattr sidecar to restore exact xattr byte values if needed.

This proves the Git object/ref content is recoverable; it does not release any original worktree. Worktree manager/owner status remains separate. No `git gc`, prune, ref deletion, worktree removal, or original file deletion was performed.


## Sealed carrier identities

- `git/candidate.bundle`: 427,210,894 bytes; SHA-256 `4bb5bad23027220397e42a316c38455fc99da72d08439b2a1192b3086c5d1ab6`.
- `git/candidate-unreachable.pack`: 979 bytes; SHA-256 `3d28701036328c89cda6b07aa678f0d45155f302c488657130ed9d6b40573b83`.
- `git/readback.bundle`: 420,810,551 bytes; SHA-256 `3df29e08d9130dc82799039771b3d5e2da03159fd8b10a1f0a12b1b48af1c2cc`.
- `worktree-deltas.tar.xz`: 40,628 bytes; SHA-256 `992d0044fa0ca143fb00a19f8d2acdd243e5cf45671648f7f122cf22ce204eff`. It contains 12 exact source files totaling 143,622 bytes and the xattr manifest.
