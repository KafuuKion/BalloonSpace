#!/bin/bash
# User-side template, 2026-11-15. Default: read-only preview.
# After the specific plan is approved, valuable content is extracted and
# current writers are checked, review a target then run, for example:
# BALLOON_CLEANUP_APPROVED=1 bash worktree-controller-fallback.sh --execute q82-gate-prep
# This removes the whole selected checkout, including ignored files. The status
# hash checks path/status identity, not file content. Re-audit changed bytes.
set -euo pipefail
ROOT=~/Documents/Dev/BalloonSpace
BASE=~/.codex/worktrees/__deprecated
export GIT_OPTIONAL_LOCKS=0
if [[ ${1:-} != --execute ]]; then
  /usr/bin/git -C "$ROOT" worktree list --porcelain
  /usr/bin/git -C "$ROOT" worktree prune --dry-run --verbose
  printf '\nPreview only. No worktree or registration was changed.\n'
  exit 0
fi
[[ $# == 2 && ${BALLOON_CLEANUP_APPROVED:-} == 1 ]] || { printf 'Specific approval and completed extraction are required.\n' >&2; exit 2; }
name=$2
case "$name" in
 edr-msaa-coverage) head=ca4145d798fafc9ee773e449719e0152a4741bbf; status=1895674a1a552f41a2f0be8a0912acf4679e639939ac09a6e744cdfc8a6bc802 ;;
 q71-world2-port-2026-09-27) head=e8dc3a68319552cd1e08720bf793718ef2da01a4; status=9c4207baf330e82e915b0e7ada77cc5107dacf6c9d61c0b783b9064a42c13299 ;;
 q82-gate-prep) head=ba4e8e242d259cda73ddcb022fe65dd703ad35d0; status=9c4207baf330e82e915b0e7ada77cc5107dacf6c9d61c0b783b9064a42c13299 ;;
 v2-c2g-ccd-opt-2026-09-27) head=d222128db6d12728d6aee053803bfd5ba530a950; status=f60e5bb42560c5d723f47b0c5406b1c1921430b65f93e9fd9e56b8ec3da76f6f ;;
 v2-p3c2-integration-2026-09-27) head=bec9afc7252eb00f1ecae5a102c59392d17481aa; status=9c4207baf330e82e915b0e7ada77cc5107dacf6c9d61c0b783b9064a42c13299 ;;
 world2-g-app-experiment) head=ab3c33556c19efcda44067ea1bb4fd040529aa4b; status=9c4207baf330e82e915b0e7ada77cc5107dacf6c9d61c0b783b9064a42c13299 ;;
 *) printf 'Unknown target; aborting.\n' >&2; exit 2 ;;
esac
path="$BASE/$name/BalloonSpace"
old="~/.codex/worktrees/$name/BalloonSpace"
[[ -d "$path" && -f "$path/.git" && ! -e "$old" ]] || { printf 'Path state changed; aborting.\n' >&2; exit 1; }
[[ $(/usr/bin/git -C "$path" rev-parse HEAD) == "$head" ]] || { printf 'HEAD changed; aborting.\n' >&2; exit 1; }
actual=$(/usr/bin/git -C "$path" status --porcelain=v1 --untracked-files=all | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')
[[ "$actual" == "$status" ]] || { printf 'Dirty path/status changed; aborting.\n' >&2; exit 1; }
printf 'Repairing and removing %s after confirmed extraction and approval.\n' "$path"
/usr/bin/git -C "$ROOT" worktree repair "$path"
/usr/bin/git -C "$ROOT" worktree remove --force "$path"
printf 'Removed target. Other prunable records remain untouched.\n'
