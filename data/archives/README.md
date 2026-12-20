## 2026-12-19 本机恢复入口

[Drive冷存索引](../indexes/cold-archive-20261219.md)提供7组资料的文件ID、分卷顺序和SHA-256。历史源码池在第04组。当前项目只使用正常目录中的工作文件。

### 已完成的SwiftPM任务

20条已退役的本机任务记录保留了各自的来源和日期。第03组保存交互审计、验证和交付资料，第02组保存缓存退役回执。按本机任务登记表的`archive_members`选择分组和包内成员。两个独立Git仓库的原始Git和GitAI数据仍在本地保护目录。

## 2026-11-15 归并入口

本轮暂停清理已按A-G批准退役大部分旧载体，以下表格保存历史核验结果。当前有用代码、配置、输入和结论通过[源码检索入口](../investigations/project-cleanup-audit-20261115/preservation/README.md)读取，具体处置见[最终报告](../investigations/project-cleanup-audit-20261115/FINAL-REPORT.md)。

# Cold archives and recovery index

**2026-10-30 cleanup:** Some carriers listed below have been permanently removed from this Mac under approved cleanup. Package READMEs and receipts retain historical wording; check the [local carrier retirement ledger](../investigations/storage-consolidation-20261014/git-maintenance/approved-archive-carrier-retirements-20261030.json) and current locators before using a recovery recipe. Exact recovery of a removed carrier is not asserted.

This is the current entry point for archived project data. Use the linked recovery recipe and exact member/hash evidence. Historical source identity, test scope and integration status remain those recorded in each package; the presence of an archive is not release acceptance.

Useful recovery data remains outside the disposable root `__deprecated/`. A successful same-volume move releases no blocks. Restore into a new owned directory, verify its inventory and hashes, and apply the package metadata recipe before using it.

| Current package | Recovery entry | Reviewed scope |
|---|---|---|
| `balloonspace-b94-recovery-20261127` | [Drive第05组](../indexes/cold-archive-20261219.md) | build94签名包、源码增量与恢复记录。 |
| [交互审计本地保留项](interaction-audit-20261129/) | [Drive第02及03组](../indexes/cold-archive-20261219.md) | 本地保留两个独立Git仓库和未归档原件。 |
| `g2-fluid-demonstrator-20261002` | [README.md](g2-fluid-demonstrator-20261002/README.md) | 310 regular files / 31,880,410 logical bytes; all 290 delivery-manifest entries and the complete source-tree inventory verified, with an independent full restore passed. Restore the preserved `source/task-2` tree using the linked metadata recipe and `verify_source_tree.py`. Limitation: the historical Codex worktree registration is prunable; unknown dirty/untracked data from that old worktree is not claimed recoverable. |
| `managed-successor-source-evidence-20261008-20261015` | [README.md](managed-successor-source-evidence-20261008-20261015/README.md) | 4,142 work source/evidence files plus 17 unchanged original `.tar.xz` packages verified; original directory moved to the dated Codex `__deprecated` batch, not deleted. |
| `codex-oct03-shared-git-recovery-20261015` | [README.md](codex-oct03-shared-git-recovery-20261015/README.md) | Two shallow shared Git stores independently restored: 37 refs/20,348 objects (including 3 unreachable) and 1 ref/16,711 objects; 12 exact dirty/untracked source files preserved. Worktree lifecycle unchanged. |
| `nested-deprecated-20261015` | [Migration and recovery report](../investigations/storage-consolidation-20261014/report/nested-deprecated-20261015/README.md) | 57 reversible same-volume moves; all 3,035 deprecated index removals committed locally across eight repos; 32/32 ignore probes pass; evidence ZIP uploaded to Dot and SHA-256 readback verified; no push, object purge or permanent deletion. |
| `codex-oct03-git-provenance-20261015` | [README.md](codex-oct03-git-provenance-20261015/README.md) | Four ordinary bare repos: 20,064 native objects and exact controls/metadata restored independently; original pack layout is regenerated. Existing scene archive reused unchanged. |
| `codex-oct03-performance-evidence-20261015` | [README.md](codex-oct03-performance-evidence-20261015/README.md) | Unchanged historical delivery plus metadata supplement: 1,442 selected raw experiment files fully restored; failed historical pixel gate preserved. |
| scene-native-existing-object-rescue-20261015 | [README.md](scene-native-existing-object-rescue-20261015/README.md) | Exact current bare-repository snapshot and isolated restore verified; pre-existing missing parent and 543 unreachable objects are preserved, not repaired. |
| `active-material-native-cache-trees-20261014` | [README.md](active-material-native-cache-trees-20261014/README.md) | Complete member hashes and actual restoration test verified. 13,557 members. |
| `archive-all-items-unique-20261014-01` | [README.md](archive-all-items-unique-20261014-01/README.md) | Complete member hashes and actual restoration test verified. 137 members. |
| `archive-reviewed-cache-and-diagnostic-support-20261014-04` | [README.md](archive-reviewed-cache-and-diagnostic-support-20261014-04/README.md) | Complete member hashes and actual restoration test verified. 2,193 members. |
| `archive-reviewed-connected496-metadata-20261014-08` | [README.md](archive-reviewed-connected496-metadata-20261014-08/README.md) | Complete member hashes and actual restoration test verified. 8 members. |
| `archive-reviewed-connected496-profile-20261014-01` | [README.md](archive-reviewed-connected496-profile-20261014-01/README.md) | Complete member hashes and actual restoration test verified. 358 members. |
| `archive-reviewed-connected496-profile-20261014-02` | [README.md](archive-reviewed-connected496-profile-20261014-02/README.md) | Complete member hashes and actual restoration test verified. 268 members. |
| `archive-reviewed-connected496-profile-20261014-03` | [README.md](archive-reviewed-connected496-profile-20261014-03/README.md) | Complete member hashes and actual restoration test verified. 86 members. |
| `archive-reviewed-connected496-profile-20261014-04` | [README.md](archive-reviewed-connected496-profile-20261014-04/README.md) | Complete member hashes and actual restoration test verified. 90 members. |
| `archive-reviewed-connected496-profile-20261014-05` | [README.md](archive-reviewed-connected496-profile-20261014-05/README.md) | Complete member hashes and actual restoration test verified. 8,635 members. |
| `archive-reviewed-connected496-profile-20261014-06` | [README.md](archive-reviewed-connected496-profile-20261014-06/README.md) | Complete member hashes and actual restoration test verified. 982 members. |
| `archive-reviewed-connected496-profile-20261014-07` | [README.md](archive-reviewed-connected496-profile-20261014-07/README.md) | Complete member hashes and actual restoration test verified. 330 members. |
| `archive-reviewed-delivery-donut-ordinary-integration-20261014-05` | [README.md](archive-reviewed-delivery-donut-ordinary-integration-20261014-05/README.md) | Complete member hashes and actual restoration test verified. 746 members. |
| `archive-reviewed-diagnostic-test-residuals-20261014-07` | [README.md](archive-reviewed-diagnostic-test-residuals-20261014-07/README.md) | Complete member hashes and actual restoration test verified. 98 members. |
| `archive-reviewed-native-payloads-20261014-01` | [README.md](archive-reviewed-native-payloads-20261014-01/README.md) | Complete member hashes and actual restoration test verified. 1,782 members. |
| `archive-reviewed-native-payloads-20261014-02` | [README.md](archive-reviewed-native-payloads-20261014-02/README.md) | Complete member hashes and actual restoration test verified. 350 members. |
| `archive-reviewed-native-payloads-20261014-03` | [README.md](archive-reviewed-native-payloads-20261014-03/README.md) | Complete member hashes and actual restoration test verified. 328 members. |
| `archive-reviewed-notes-jitter-native-20261014-08` | [README.md](archive-reviewed-notes-jitter-native-20261014-08/README.md) | Complete member hashes and actual restoration test verified. 166 members. |
| `archive-reviewed-notes-stage-native-20261014-09` | [README.md](archive-reviewed-notes-stage-native-20261014-09/README.md) | Complete member hashes and actual restoration test verified. 166 members. |
| `archive-reviewed-ordinary-material-cold-20261014-01` | [README.md](archive-reviewed-ordinary-material-cold-20261014-01/README.md) | Complete member hashes and actual restoration test verified. 303 members. |
| `archive-reviewed-ordinary-material-cold-20261014-02` | [README.md](archive-reviewed-ordinary-material-cold-20261014-02/README.md) | Complete member hashes and actual restoration test verified. 4,233 members. |
| `archive-reviewed-ordinary-material-cold-20261014-03` | [README.md](archive-reviewed-ordinary-material-cold-20261014-03/README.md) | Complete member hashes and actual restoration test verified. 316 members. |
| `archive-reviewed-selected-hole-build-native-20261014-06` | [README.md](archive-reviewed-selected-hole-build-native-20261014-06/README.md) | Complete member hashes and actual restoration test verified. 152 members. |
| `archive-reviewed-svg-import-foundation-20261014-01` | [README.md](archive-reviewed-svg-import-foundation-20261014-01/README.md) | Complete member hashes and actual restoration test verified. 131 members. |
| `behavior-prototype` | [README.md](behavior-prototype/README.md) | Historical evidence; follow the original recovery limitations. |
| `build-diagnostics-20261014` | [README.md](build-diagnostics-20261014/README.md) | Complete member hashes and actual restoration test verified. 53 members. |
| `cold-storage-2026-10-05-01` | [README.md](cold-storage-2026-10-05-01/README.md) | Historical evidence; follow the original recovery limitations. |
| `cold-storage-2026-10-05-02` | [RESTORE-HERE.md](cold-storage-2026-10-05-02/RESTORE-HERE.md) | Historical evidence; follow the original recovery limitations. |
| `cold-storage-2026-10-05-03` | [RESTORE-HERE.md（原资料已清理）](../investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json) | Historical evidence; follow the original recovery limitations. |
| `compiler-census-a2-residual-mixed-20261014` | [README.md](compiler-census-a2-residual-mixed-20261014/README.md) | Complete member hashes and actual restoration test verified. 350 members. |
| `compiler-census-supplement-b-20261014` | [README.md](compiler-census-supplement-b-20261014/README.md) | Complete member hashes and actual restoration test verified. 574 members. |
| `connected-native489-cache-build-20261014` | [README.md](connected-native489-cache-build-20261014/README.md) | Complete member hashes and actual restoration test verified. 5,060 members. |
| `connected496-cold-cache-xz9-20261014` | [README.md](connected496-cold-cache-xz9-20261014/README.md) | Restoration limits remain in the original verification receipt. 10,152 members. |
| `connected496-expanded-source-evidence-20261014` | [README.md](connected496-expanded-source-evidence-20261014/README.md) | Restoration limits remain in the original verification receipt. 558 members. |
| `consolidation-final-forensic-controls-20261014` | [README.md](consolidation-final-forensic-controls-20261014/README.md) | Complete member hashes and actual restoration test verified. 149 members. |
| `consolidation-forensic-records-20261014` | [README.md](consolidation-forensic-records-20261014/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `consolidation-migration-records-20261014` | [README.md](consolidation-migration-records-20261014/README.md) | Complete member hashes and actual restoration test verified. 86 members. |
| `consolidation-stage10-action-records-20261014` | [README.md](consolidation-stage10-action-records-20261014/README.md) | Complete member hashes and actual restoration test verified. 4 members. |
| `curve-native-acceptance-gas-caches-20261014` | [README.md](curve-native-acceptance-gas-caches-20261014/README.md) | Complete member hashes and actual restoration test verified. 4,117 members. |
| `curve-native-acceptance-swift-cache-20261014` | [README.md](curve-native-acceptance-swift-cache-20261014/README.md) | Complete member hashes and actual restoration test verified. 3,783 members. |
| `curve-native-settings-residue-20261014` | [README.md](curve-native-settings-residue-20261014/README.md) | Complete member hashes and actual restoration test verified. 8 members. |
| `deflated-idle-vertex-evidence-20261014` | [README.md](deflated-idle-vertex-evidence-20261014/README.md) | Complete member hashes and actual restoration test verified. 3 members. |
| `export-cache-a2-hole-coupled-input-capture-r1-native-b01-723475f` | [README.md](export-cache-a2-hole-coupled-input-capture-r1-native-b01-723475f/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-a2-hole-material-offscreen-r1-native-20-b01-4cc4f26` | [README.md](export-cache-a2-hole-material-offscreen-r1-native-20-b01-4cc4f26/README.md) | Complete member hashes and actual restoration test verified. 132 members. |
| `export-cache-a2-hole-v4-core-controls-20261012-r2-b01-9409e8f` | [README.md](export-cache-a2-hole-v4-core-controls-20261012-r2-b01-9409e8f/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-a2-hole-v5-bounded-rational-native-2026-b01-5c6f228` | [README.md](export-cache-a2-hole-v5-bounded-rational-native-2026-b01-5c6f228/README.md) | Complete member hashes and actual restoration test verified. 54 members. |
| `export-cache-a2-hole-v5-core-native-source-r1-202610-b01-e9d6a78` | [README.md](export-cache-a2-hole-v5-core-native-source-r1-202610-b01-e9d6a78/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-a2-hole-v5-pure-native-source-r1-202610-b01-8543891` | [README.md](export-cache-a2-hole-v5-pure-native-source-r1-202610-b01-8543891/README.md) | Complete member hashes and actual restoration test verified. 58 members. |
| `export-cache-a2-managed-two-step-checkpoint-entry-e2-b01-fcd9402` | [README.md](export-cache-a2-managed-two-step-checkpoint-entry-e2-b01-fcd9402/README.md) | Complete member hashes and actual restoration test verified. 6,978 members. |
| `export-cache-a2-managed-two-step-fixed-safety-r1-202-b01-bed92a3` | [README.md](export-cache-a2-managed-two-step-fixed-safety-r1-202-b01-bed92a3/README.md) | Complete member hashes and actual restoration test verified. 6,978 members. |
| `export-cache-a2-material-core39-native-2026-10-08-b01-6d39ada` | [README.md](export-cache-a2-material-core39-native-2026-10-08-b01-6d39ada/README.md) | Complete member hashes and actual restoration test verified. 7,128 members. |
| `export-cache-a2-ordinary-local-neck-core13-native-20-b01-e275cdd` | [README.md](export-cache-a2-ordinary-local-neck-core13-native-20-b01-e275cdd/README.md) | Complete member hashes and actual restoration test verified. 10,557 members. |
| `export-cache-a2-ordinary-r7-quit-retention-native-20-b01-15c1232` | [README.md](export-cache-a2-ordinary-r7-quit-retention-native-20-b01-15c1232/README.md) | Complete member hashes and actual restoration test verified. 3,468 members. |
| `export-cache-a2-ordinary-r7-two-heart-gravity-native-b01-a80585d` | [README.md](export-cache-a2-ordinary-r7-two-heart-gravity-native-b01-a80585d/README.md) | Complete member hashes and actual restoration test verified. 142 members. |
| `export-cache-a2-ordinary360-offscreen-20261010-2108-b01-6d4a80c` | [README.md](export-cache-a2-ordinary360-offscreen-20261010-2108-b01-6d4a80c/README.md) | Complete member hashes and actual restoration test verified. 4,754 members. |
| `export-cache-a2-prescribed-cavity-load-native-2026-1-b01-af9ca9e` | [README.md](export-cache-a2-prescribed-cavity-load-native-2026-1-b01-af9ca9e/README.md) | Complete member hashes and actual restoration test verified. 10,583 members. |
| `export-cache-a2-quota-window-20261013-b01-c7fd4db` | [README.md](export-cache-a2-quota-window-20261013-b01-c7fd4db/README.md) | Complete member hashes and actual restoration test verified. 3,277 members. |
| `export-cache-a2-quota-window-20261013-b02-17d284f` | [README.md](export-cache-a2-quota-window-20261013-b02-17d284f/README.md) | Complete member hashes and actual restoration test verified. 9,397 members. |
| `export-cache-a2-quota-window-20261013-b03-288f5bd` | [README.md](export-cache-a2-quota-window-20261013-b03-288f5bd/README.md) | Complete member hashes and actual restoration test verified. 778 members. |
| `export-cache-a2-selected-hole-app-transport-r3-nativ-b01-75587cd` | [README.md](export-cache-a2-selected-hole-app-transport-r3-nativ-b01-75587cd/README.md) | Complete member hashes and actual restoration test verified. 398 members. |
| `export-cache-a2-selected-hole-whole-gas-cycle-native-b01-33b4999` | [README.md](export-cache-a2-selected-hole-whole-gas-cycle-native-b01-33b4999/README.md) | Complete member hashes and actual restoration test verified. 306 members. |
| `export-cache-a2-treble-frozen-full-step-r1-native-20-b01-eff46bb` | [README.md](export-cache-a2-treble-frozen-full-step-r1-native-20-b01-eff46bb/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-a2-world-bridge-readiness-r1-native-202-b01-c669689` | [README.md](export-cache-a2-world-bridge-readiness-r1-native-202-b01-c669689/README.md) | Complete member hashes and actual restoration test verified. 115 members. |
| `export-cache-a2-world-bridge-readiness-r2-native-202-b01-4eeecff` | [README.md](export-cache-a2-world-bridge-readiness-r2-native-202-b01-4eeecff/README.md) | Complete member hashes and actual restoration test verified. 115 members. |
| `export-cache-b-active-row-native-2026-10-08-b01-b0e7cb2` | [README.md](export-cache-b-active-row-native-2026-10-08-b01-b0e7cb2/README.md) | Complete member hashes and actual restoration test verified. 6,792 members. |
| `export-cache-b-actual-app-final-consumer-r2-native-202610-b01-e73cee5` | [README.md](export-cache-b-actual-app-final-consumer-r2-native-202610-b01-e73cee5/README.md) | Complete member hashes and actual restoration test verified. 175 members. |
| `export-cache-b-actual-shape-native-preparation-2026-10-09-b01-1ac38b8` | [README.md](export-cache-b-actual-shape-native-preparation-2026-10-09-b01-1ac38b8/README.md) | Complete member hashes and actual restoration test verified. 32,182 members. |
| `export-cache-b-app-safe-persistence-source368-20261011-01-b01-53afbb4` | [README.md](export-cache-b-app-safe-persistence-source368-20261011-01-b01-53afbb4/README.md) | Complete member hashes and actual restoration test verified. 489 members. |
| `export-cache-b-candidate-checkpoint-native41-r1-b01-c2a490a` | [README.md](export-cache-b-candidate-checkpoint-native41-r1-b01-c2a490a/README.md) | Complete member hashes and actual restoration test verified. 3,490 members. |
| `export-cache-b-cavity-reader-native-r1-2026-10-08-b01-f816de1` | [README.md](export-cache-b-cavity-reader-native-r1-2026-10-08-b01-f816de1/README.md) | Complete member hashes and actual restoration test verified. 6,815 members. |
| `export-cache-b-commit-smoke-aa359e0e-20261008-b01-1dcb0ba` | [README.md](export-cache-b-commit-smoke-aa359e0e-20261008-b01-1dcb0ba/README.md) | Complete member hashes and actual restoration test verified. 6,978 members. |
| `export-cache-b-core-cpu-baseline-native-2026-10-08-b01-e2c13a5` | [README.md](export-cache-b-core-cpu-baseline-native-2026-10-08-b01-e2c13a5/README.md) | Complete member hashes and actual restoration test verified. 303 members. |
| `export-cache-b-core-cpu-stage-native-2026-10-08-b01-dcc6540` | [README.md](export-cache-b-core-cpu-stage-native-2026-10-08-b01-dcc6540/README.md) | Complete member hashes and actual restoration test verified. 153 members. |
| `export-cache-b-donut-runtime-full-step-r1-native-20261012-b01-9585bf8` | [README.md](export-cache-b-donut-runtime-full-step-r1-native-20261012-b01-9585bf8/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-donut-runtime-full-step-r2-native-20261012-b01-63f49a5` | [README.md](export-cache-b-donut-runtime-full-step-r2-native-20261012-b01-63f49a5/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-donut-runtime-full-step-r3-native-20261012-b01-c0baab1` | [README.md](export-cache-b-donut-runtime-full-step-r3-native-20261012-b01-c0baab1/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-donut-runtime-full-step-r4-native-20261012-b01-2438050` | [README.md](export-cache-b-donut-runtime-full-step-r4-native-20261012-b01-2438050/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-donut-runtime-v6-owner-r1-native-20261012-b01-70cf936` | [README.md](export-cache-b-donut-runtime-v6-owner-r1-native-20261012-b01-70cf936/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-donut-stage-diagnostic-r1-native-20261012-b01-3798272` | [README.md](export-cache-b-donut-stage-diagnostic-r1-native-20261012-b01-3798272/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-endpoint-r22-r2-native-20261012-b01-c0e13ec` | [README.md](export-cache-b-endpoint-r22-r2-native-20261012-b01-c0e13ec/README.md) | Complete member hashes and actual restoration test verified. 945 members. |
| `export-cache-b-final-visual-native-r2-20261012-b01-e8af7f0` | [README.md](export-cache-b-final-visual-native-r2-20261012-b01-e8af7f0/README.md) | Complete member hashes and actual restoration test verified. 204 members. |
| `export-cache-b-frozen-shape-map-native-preparation-2026-1-b01-331bd81` | [README.md](export-cache-b-frozen-shape-map-native-preparation-2026-1-b01-331bd81/README.md) | Complete member hashes and actual restoration test verified. 6,795 members. |
| `export-cache-b-hole-material-offscreen-r2-native-20261012-b01-d90eb49` | [README.md](export-cache-b-hole-material-offscreen-r2-native-20261012-b01-d90eb49/README.md) | Complete member hashes and actual restoration test verified. 132 members. |
| `export-cache-b-hole-terminal-candidate-gate-r1-native-202-b01-eaba881` | [README.md](export-cache-b-hole-terminal-candidate-gate-r1-native-202-b01-eaba881/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-hole-v4-core-native-20261012-r1-run2-b01-34c0ce9` | [README.md](export-cache-b-hole-v4-core-native-20261012-r1-run2-b01-34c0ce9/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-hole-v4-native-leaf-20261012-r2-b01-f7973cc` | [README.md](export-cache-b-hole-v4-native-leaf-20261012-r2-b01-f7973cc/README.md) | Complete member hashes and actual restoration test verified. 58 members. |
| `export-cache-b-managed-two-step-original-field86-2026-10--b01-a93f0b5` | [README.md](export-cache-b-managed-two-step-original-field86-2026-10--b01-a93f0b5/README.md) | Complete member hashes and actual restoration test verified. 6,978 members. |
| `export-cache-b-managed-two-step-validation-2026-10-08-b01-692d763` | [README.md](export-cache-b-managed-two-step-validation-2026-10-08-b01-692d763/README.md) | Complete member hashes and actual restoration test verified. 13,613 members. |
| `export-cache-b-material-live75-native-2026-10-09-b01-19cdcc1` | [README.md](export-cache-b-material-live75-native-2026-10-09-b01-19cdcc1/README.md) | Complete member hashes and actual restoration test verified. 7,200 members. |
| `export-cache-b-material-m11-native-2026-10-09-b01-5ee020b` | [README.md](export-cache-b-material-m11-native-2026-10-09-b01-5ee020b/README.md) | Complete member hashes and actual restoration test verified. 14,696 members. |
| `export-cache-b-material-preview61-native-2026-10-08-b01-2aa5587` | [README.md](export-cache-b-material-preview61-native-2026-10-08-b01-2aa5587/README.md) | Complete member hashes and actual restoration test verified. 7,127 members. |
| `export-cache-b-native496-offscreen-20261010-1919-fresh-b01-3c2e485` | [README.md](export-cache-b-native496-offscreen-20261010-1919-fresh-b01-3c2e485/README.md) | Complete member hashes and actual restoration test verified. 5,194 members. |
| `export-cache-b-notes-max-relaxation-experiment-r1-native--b01-80dae35` | [README.md](export-cache-b-notes-max-relaxation-experiment-r1-native--b01-80dae35/README.md) | Complete member hashes and actual restoration test verified. 1,670 members. |
| `export-cache-b-ordinary-integration-independent-review-20-b01-28614c7` | [README.md](export-cache-b-ordinary-integration-independent-review-20-b01-28614c7/README.md) | Complete member hashes and actual restoration test verified. 3,672 members. |
| `export-cache-b-ordinary-r7-three-shape-native-2026-10-09-b01-898ca67` | [README.md](export-cache-b-ordinary-r7-three-shape-native-2026-10-09-b01-898ca67/README.md) | Complete member hashes and actual restoration test verified. 117 members. |
| `export-cache-b-ordinary-round-heart-offscreen-native-2026-b01-cbfb048` | [README.md](export-cache-b-ordinary-round-heart-offscreen-native-2026-b01-cbfb048/README.md) | Complete member hashes and actual restoration test verified. 12,773 members. |
| `export-cache-b-ordinary360-package-20261010-r3-b01-34fd62f` | [README.md](export-cache-b-ordinary360-package-20261010-r3-b01-34fd62f/README.md) | Complete member hashes and actual restoration test verified. 426 members. |
| `export-cache-b-producer-provenance-sdk-query-successor-b1-b01-9004ad9` | [README.md](export-cache-b-producer-provenance-sdk-query-successor-b1-b01-9004ad9/README.md) | Complete member hashes and actual restoration test verified. 6,978 members. |
| `export-cache-b-producer-provenance-sdk-query-successor-b1-b01-c27d06f` | [README.md](export-cache-b-producer-provenance-sdk-query-successor-b1-b01-c27d06f/README.md) | Complete member hashes and actual restoration test verified. 28 members. |
| `export-cache-b-selected-dry-app-increment-a-native-202610-b01-e10b17b` | [README.md](export-cache-b-selected-dry-app-increment-a-native-202610-b01-e10b17b/README.md) | Complete member hashes and actual restoration test verified. 261 members. |
| `export-cache-b-selected-round-offscreen-bridge-native-r1--b01-41784cc` | [README.md](export-cache-b-selected-round-offscreen-bridge-native-r1--b01-41784cc/README.md) | Complete member hashes and actual restoration test verified. 316 members. |
| `export-cache-b-storage-lifecycle-2026-10-08-b01-b7106c5` | [README.md](export-cache-b-storage-lifecycle-2026-10-08-b01-b7106c5/README.md) | Complete member hashes and actual restoration test verified. 16 members. |
| `export-cache-b-treble-shadow-r1-native-20261012-b01-8093346` | [README.md](export-cache-b-treble-shadow-r1-native-20261012-b01-8093346/README.md) | Complete member hashes and actual restoration test verified. 63 members. |
| `export-cache-b-treble-tail-capture-r1-native-20261012-b01-45cf065` | [README.md](export-cache-b-treble-tail-capture-r1-native-20261012-b01-45cf065/README.md) | Complete member hashes and actual restoration test verified. 57 members. |
| `export-cache-b-witness-growth-leaf-r1-native-20261012-b01-a886d22` | [README.md](export-cache-b-witness-growth-leaf-r1-native-20261012-b01-a886d22/README.md) | Complete member hashes and actual restoration test verified. 58 members. |
| `git-ai-fixed19-preservation-2026-10-05` | [README.md](git-ai-fixed19-preservation-2026-10-05/README.md) | Historical GitAI preservation. External-pointer or incomplete readback limits are stated in the original receipt; do not infer a complete backup. |
| `gitai-current-preservation-20261014` | [README.md](gitai-current-preservation-20261014/README.md) | Historical evidence; follow the original recovery limitations. |
| `historical-versioned-apps-20261014` | [README.md](historical-versioned-apps-20261014/README.md) | Restoration limits remain in the original verification receipt. 360 members. |
| `native-profile-bytecode-20261014` | [README.md](native-profile-bytecode-20261014/README.md) | Complete member hashes and actual restoration test verified. 2 members. |
| `nested-actualshape-preimages-20261014-r8` | [README.md](nested-actualshape-preimages-20261014-r8/README.md) | Complete member hashes and actual restoration test verified. 13 members. |
| `nested-build-evidence-agent-c2-b3-r9` | [README.md](nested-build-evidence-agent-c2-b3-r9/README.md) | Complete member hashes and actual restoration test verified. 4,743 members. |
| `nested-build-evidence-agent-n-r9` | [README.md](nested-build-evidence-agent-n-r9/README.md) | Complete member hashes and actual restoration test verified. 14,297 members. |
| `nested-frozen-capsules-20261014-r8` | [README.md](nested-frozen-capsules-20261014-r8/README.md) | Complete member hashes and actual restoration test verified. 524 members. |
| `nested-last-residuals-20261014-r8` | [README.md](nested-last-residuals-20261014-r8/README.md) | Complete member hashes and actual restoration test verified. 5 members. |
| `nested-reviewed-connected496-memo-20261014` | [README.md](nested-reviewed-connected496-memo-20261014/README.md) | Complete member hashes and actual restoration test verified. 10,266 members. |
| `nested-reviewed-connected496-profile-20261014-r2` | [README.md](nested-reviewed-connected496-profile-20261014-r2/README.md) | Complete member hashes and actual restoration test verified. 5,145 members. |
| `nested-reviewed-contact-compile-20261014` | [README.md](nested-reviewed-contact-compile-20261014/README.md) | Complete member hashes and actual restoration test verified. 146 members. |
| `nested-reviewed-hole-cycle-20261014-part1` | [README.md](nested-reviewed-hole-cycle-20261014-part1/README.md) | Complete member hashes and actual restoration test verified. 167 members. |
| `nested-reviewed-hole-cycle-20261014-part2` | [README.md](nested-reviewed-hole-cycle-20261014-part2/README.md) | Complete member hashes and actual restoration test verified. 29 members. |
| `nested-reviewed-ordinary-composed-20261014` | [README.md](nested-reviewed-ordinary-composed-20261014/README.md) | Complete member hashes and actual restoration test verified. 451 members. |
| `nested-reviewed-retained-output-fixtures-20261014` | [README.md](nested-reviewed-retained-output-fixtures-20261014/README.md) | Complete member hashes and actual restoration test verified. 680 members. |
| `nested-reviewed-selected-dry-app-20261014` | [README.md](nested-reviewed-selected-dry-app-20261014/README.md) | Complete member hashes and actual restoration test verified. 901 members. |
| `nested-reviewed-small-20261014-01` | [README.md](nested-reviewed-small-20261014-01/README.md) | Complete member hashes and actual restoration test verified. 390 members. |
| `notes-creep-baseline-module-caches-20261014` | [README.md](notes-creep-baseline-module-caches-20261014/README.md) | Complete member hashes and actual restoration test verified. 132 members. |
| `notes-creep-large-traces-20261014` | [README.md](notes-creep-large-traces-20261014/README.md) | Restoration limits remain in the original verification receipt. 12 members. |
| `ordinary-composed-native-build-cache-20261014` | [README.md](ordinary-composed-native-build-cache-20261014/README.md) | Complete member hashes and actual restoration test verified. 14,202 members. |
| `ordinary-material-activation-caches-20261014` | [README.md](ordinary-material-activation-caches-20261014/README.md) | Complete member hashes and actual restoration test verified. 14,510 members. |
| `preservation-review-20261014` | [README.md](preservation-review-20261014/README.md) | Closed review of 33 batches; retained protection receipts and provenance only. Payload dispositions are in the completed batch index. |
| `quota-window-investigation-module-cache-20261014` | [README.md](quota-window-investigation-module-cache-20261014/README.md) | Complete member hashes and actual restoration test verified. 105 members. |
| `release-contract-full-adapted-source-snapshot-provenance-20261014` | [README.md](release-contract-full-adapted-source-snapshot-provenance-20261014/README.md) | Complete member hashes and actual restoration test verified. 3,508 members. |
| `release-contract-supporting-source-snapshots-20261014` | [README.md](release-contract-supporting-source-snapshots-20261014/README.md) | Complete member hashes and actual restoration test verified. 1,205 members. |
| `residual-historical-controls-20261014` | [README.md](residual-historical-controls-20261014/README.md) | Complete member hashes and actual restoration test verified. 2 members. |
| `rope-candidate-source-20261014` | [README.md](rope-candidate-source-20261014/README.md) | Restoration limits remain in the original verification receipt. 28,543 members. |
| `rope-native-successor-build-output-caches-20261014` | [README.md](rope-native-successor-build-output-caches-20261014/README.md) | Complete member hashes and actual restoration test verified. 1,566 members. |
| `rope-recovery-checks-r5-r6-20261014` | [README.md](rope-recovery-checks-r5-r6-20261014/README.md) | Restoration limits remain in the original verification receipt. 1,747 members. |
| `rope-wiring-sources-r1-r6-20261014` | [README.md](rope-wiring-sources-r1-r6-20261014/README.md) | Restoration limits remain in the original verification receipt. 5,232 members. |
| `scalar-buffer-candidate-cache-trees-20261014` | [README.md](scalar-buffer-candidate-cache-trees-20261014/README.md) | Complete member hashes and actual restoration test verified. 3,372 members. |
| `selected-dry-app-cpu-native-build-caches-20261014` | [README.md](selected-dry-app-cpu-native-build-caches-20261014/README.md) | Complete member hashes and actual restoration test verified. 1,398 members. |
| `selected-dry-app-full-native-evidence-caches-20261014` | [README.md](selected-dry-app-full-native-evidence-caches-20261014/README.md) | Complete member hashes and actual restoration test verified. 1,740 members. |
| `selected-dry-app-full-native-successor-r2-evidence-20261014` | [README.md](selected-dry-app-full-native-successor-r2-evidence-20261014/README.md) | Complete member hashes and actual restoration test verified. 869 members. |
| `selected-dry-lifecycle-identity-build-20261014` | [README.md](selected-dry-lifecycle-identity-build-20261014/README.md) | Complete member hashes and actual restoration test verified. 2,591 members. |
| `selected-hole-native-cache-20261014` | [README.md](selected-hole-native-cache-20261014/README.md) | Complete member hashes and actual restoration test verified. 203 members. |
| `sparse-refactor-caches-20261014` | [README.md](sparse-refactor-caches-20261014/README.md) | Complete member hashes and actual restoration test verified. 6,759 members. |
| `startup-investigation-module-cache-20261014` | [README.md](startup-investigation-module-cache-20261014/README.md) | Complete member hashes and actual restoration test verified. 79 members. |
| `startup-prompts-2026-09` | [README.md](startup-prompts-2026-09/README.md) | Historical evidence; follow the original recovery limitations. |
| `storage-consolidation-cold-payloads-20261014` | [README.md](storage-consolidation-cold-payloads-20261014/README.md) | Complete member hashes and actual restoration test verified. 99 members. |
| `storage-consolidation-svg-settings-entry-v2-20261014` | [README.md](storage-consolidation-svg-settings-entry-v2-20261014/README.md) | Complete member hashes and actual restoration test verified. 10 members. |
| `storage-consolidation-svg-settings-flow-v2-20261014` | [README.md](storage-consolidation-svg-settings-flow-v2-20261014/README.md) | Complete member hashes and actual restoration test verified. 10 members. |
| `svg-acceptance-native-builds-20261014` | [README.md](svg-acceptance-native-builds-20261014/README.md) | Complete member hashes and actual restoration test verified. 6,651 members. |
| `svg-authoring-frozen-heavy-20261014` | [README.md](svg-authoring-frozen-heavy-20261014/README.md) | Restoration limits remain in the original verification receipt. 7,373 members. |
| `svg-chain-build-roots-20261014` | [README.md](svg-chain-build-roots-20261014/README.md) | Restoration limits remain in the original verification receipt. 14 members. |
| `temporary-recovery-2026-10-05` | [README.md](temporary-recovery-2026-10-05/README.md) | Historical evidence; follow the original recovery limitations. |
| `unified-single-ball` | [README.md](unified-single-ball/README.md) | Historical evidence; follow the original recovery limitations. |
| `workflow-scripts-202609` | [README.md](workflow-scripts-202609/README.md) | Complete member hashes and actual restoration test verified. 10 members. |
| `worktree-conservation-20261014` | [README.md](worktree-conservation-20261014/README.md) | Native history, indexes, dirty/untracked bodies and exact ownership/metadata; independent full working-directory reconstructions and verified Drive backup. No source-history integration is implied. |

Historical central chronology remains readable: [project status](project-status-through-20261013.md) and [project map](project-map-through-20261013.md). Current requirements and progress are in [PROJECT_STATUS](../../PROJECT_STATUS.md) and [confirmed requirements](../../docs/requirements/confirmed-current.md).

The [complete archive/recovery index](../investigations/project-cleanup-audit-20261115/preservation/README.md) links source paths, member roots and checksums. The [migration ledger](../investigations/project-cleanup-audit-20261115/preservation/README.md) resolves historical paths; original frozen reports retain their historical wording.

Git object-conservation metadata is indexed in [Git maintenance](../investigations/storage-consolidation-20261014/git-maintenance/README.md); its metadata archive does not replace object payloads. GitAI controls are indexed in [GitAI maintenance](../investigations/storage-consolidation-20261014/gitai-maintenance/README.md).
# 2026-10-28 bounded SDK/Clang cache release

[mac-module-cache-release-20261028](mac-module-cache-release-20261028/README.md)
contains only preserved old compiler import caches. Per-cache receipts distinguish
verified, independently restored and released raw caches from any in-progress
carrier; current source, objects, product modules, Apps and active work remain live.


## 原App私有旧派生产物冷保存（2026-10-28）

四个明确过期raw输出，完整xz与成员/独立恢复核验，保当前113/116/9a9d及共享目录。[恢复入口](native-app-private-derived-20261028/README.md)、[清单](native-app-private-derived-20261028/MANIFEST.json)、[核验回执](native-app-private-derived-20261028/PRESERVATION-RECEIPT.json)。

## 三个冷源码与产品恢复位置（2026-10-30）

已验证并迁移的三个旧展开树及其精确恢复引用见 [恢复入口](cold-source-20261030/README.md)；未迁移的 hidden flag 树仍保留。
