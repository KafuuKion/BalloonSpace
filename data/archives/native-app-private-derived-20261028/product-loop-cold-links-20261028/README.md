# App owner cold outputs, 2026-10-28

Scope closed after four known stopped, reproducible derivatives. No new candidate audit, App build, product run or blocked Core-interface access. Current async Runtime/verification WIP remains uncommitted and uncompiled; its two SHA-256 values and a byte copy are in `data/exports/liquid-integration-multisession-20261028/native-self-contained-candidate-20261028/product-loop-01/app-owned-space-release-01/RELEASE.json` and `WIP/`. The API handoff is still pending authorization.

Each `.tar.xz` was created once with xz -9, tested, and restored independently to a fresh filesystem directory. Every regular file SHA/size and mode/uid/gid/mtimeNS was verified; sources had no xattrs, links or hardlink dependencies. The first App's restored signature passed `codesign --verify --deep --strict`. Temporary verified restore copies were then released. No App was launched. Metadata/full source pins, exact build argv and reused object identities remain in each manifest and the original frozen BUILD receipts. Source commits: first `fab5096eca80a29053f19663bb98e281119d9652`, measured `4ee776c0c9493eacd630917169dee7eea48c82a8`, r3 `a682340f70dcf3b8c0598970bdffbff4dc77a5ef`.

| Known payload | Carrier | SHA-256 |
| --- | --- | --- |
| first | first-unsigned.tar.xz | `1a388b9fb42e89b79d6f27df657f4b7117f9a12c13452fec88f5551fa08e84fc` |
| measured | measured-unsigned.tar.xz | `e3f2c63b367dcf4a95c6180dcb82efc0132986d0bbcc982a45065b1cda359c65` |
| r3 | r3-unsigned.tar.xz | `895ffd396190287f2e7e221a84f97dd87c548b973dd21de71b9665dc3e036be5` |
| first-candidate-app | first-candidate-app.tar.xz | `f66626370a393372b8bc7d2d577ffd1737bda02f9a266e221a4200ad888e42dc` |

From the project root, restore into a fresh assigned path under `data/`, coordinating any later use with the current owner. The commands below only restore and verify; they do not launch old Apps. Substitute a new unused destination and do not overwrite a current cache or app. The restore helper requires the already installed `/opt/homebrew/bin/xz`; nothing was installed.

```bash
python3 scripts/dev/restore_app_cold_link_output.py data/archives/native-app-private-derived-20261028/product-loop-cold-links-20261028/first-MANIFEST.json data/restorations/assigned-fresh-first-link
python3 scripts/dev/restore_app_cold_link_output.py data/archives/native-app-private-derived-20261028/product-loop-cold-links-20261028/measured-MANIFEST.json data/restorations/assigned-fresh-measured-link
python3 scripts/dev/restore_app_cold_link_output.py data/archives/native-app-private-derived-20261028/product-loop-cold-links-20261028/r3-MANIFEST.json data/restorations/assigned-fresh-r3-link
python3 scripts/dev/preserve_owned_first_app_candidate.py --restore data/archives/native-app-private-derived-20261028/product-loop-cold-links-20261028/first-app-MANIFEST.json --destination data/restorations/assigned-fresh-first-app
```

Original/current locator mappings:

- Original `data/build-cache/swiftpm/tasks/liquid-product-loop-20261028/bin/BalloonSpaceSVGFuture`, then `__deprecated/liquid-product-loop-20261028-cold-derived-01/first-unsigned-app`: now `first-MANIFEST.json` + `first-unsigned.tar.xz`.
- Original `data/build-cache/swiftpm/tasks/liquid-product-loop-20261028/bin/attempt-02/BalloonSpaceSVGFuture`, then that batch's `measured-unsigned-app`: now `measured-MANIFEST.json` + `measured-unsigned.tar.xz`.
- `data/build-cache/swiftpm/tasks/liquid-product-loop-20261028/bin/attempt-03/BalloonSpaceSVGFuture`: now `r3-MANIFEST.json` + `r3-unsigned.tar.xz`.
- `build/liquid-followup-candidate-20261028/BalloonSpace.app`: now `first-app-MANIFEST.json` + `first-candidate-app.tar.xz`.

Raw logical bytes released: 120,386,591; raw allocated bytes released: 120,496,128. Carrier logical bytes retained: 27,420,072; carrier allocated bytes: 29,384,704. Same-volume no-clobber staging moves reclaimed 0 B. Raw retirement happened only after complete independent recovery verification. Actual free observations: 10,808,152,064 → 10,894,639,104 B at completion, a concurrent volume delta of 86,487,040 B; this is not a deduplicated physical-reclamation attribution. Final observation is recorded separately in RELEASE.json. The 128 MiB build margin was reached, so selection stopped; recheck space before a future build. Earlier concurrent free dipped to 10,711,498,752 B, and normal development was paused; conservation/restores checked budgets before starting.

Raw retained: signed r2/r3 Apps, current `build/liquid-hydrostatic-progress-candidate-20261028/BalloonSpace.app`, 855 Core and current MeshKit/World2 objects, all native-state/fixtures/source/H, 1.3/1.2.2/SVG and the earlier argument-test/initial-private-state evidence. Parent reservation remains ACTIVE. These exact four raw paths are settled, with no additional path declared clearable. Frozen historical receipt bytes were not rewritten; index-before/ conserves the live index versions changed by this closeout. This is local recovery evidence and makes no offsite backup or release-acceptance claim.
