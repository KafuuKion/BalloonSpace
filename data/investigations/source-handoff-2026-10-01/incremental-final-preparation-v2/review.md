# Incremental final builder review

Review scope: `build_final_incremental_bundle.py` and its handoff context. This was a source review only. The builder, bundle export, Git state, compiler, and app were not run or changed.

## Changes made

- Bundle creation now uses the frozen `HEAD` ref with `^base`. The script rechecks that `HEAD` still resolves to the frozen full tip immediately before and after bundle creation. Existing bundle verification still requires the single advertised head to equal `<tip> HEAD` and checks the exact base prerequisite.
- The fresh bare recipient cache is under `.build/incremental-final-recipient/<tip>.git`, outside `data`. The script refuses to reuse or overwrite an existing cache path.
- Validation-source rejection now safely formats a missing exclusion reason (`None`) instead of raising a `TypeError` while constructing the intended validation error.

## Review findings

- The main audit structure retains the required protections: the existing per-commit audit runs over `base..tip`; bundle import checks required delta object coverage and restricts extras to objects reachable from the selected base; all blobs enumerated from newly imported packs are scanned; the receiver tip and tree are compared with the frozen source; and archive members are read back and checked for byte count and SHA256. No finding in this review justified weakening those checks.
- The imported-pack path lookup is assembled from the full `rev-list --objects` output for both the delta and base histories. Blob content rules still apply even when a path cannot be associated, while path-specific private-runtime/build rules apply to all known paths.
- The script records successful archive verification only after readback equality. Its final success output is emitted after the archive verification record is written. This source review does not assert those runtime checks passed.
- Operational caveat: a failure after creating the per-tip evidence or delivery directory leaves that path in place, and a rerun refuses to overwrite it. This is safe against accidental data loss but means recovery requires an operator to inspect and preserve the partial evidence before choosing a new run strategy. I left this unchanged because cleanup or replacement would risk deleting evidence and was outside the requested limited patch.
- Operational caveat: the recipient cache is intentionally retained in `.build` and is not automatically deleted. The new refusal check prevents a later run for the same tip from silently reusing it.

## Not executed

No Python execution, syntax compilation, Git operation, blob audit, bundle creation, recipient import, compression, App build, or export was performed. The final real validation results remain for the root task to enter after its separately authorized final run. No `passed` claim is made here.

## Ownership

This review and its edits are limited to `incremental-final-preparation-v2/`. The production mainline, final package state, final validation outcomes, and any decision to run or deliver the package remain owned by the root task.
