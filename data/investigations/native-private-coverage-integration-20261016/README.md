# Native private coverage App integration

最新实验候选source `d38c2fe27aeec5a7a72b0c12c96fa4a805e799f8081eb159f4f0344b1af0f7fc`，实际profile `donut-app-private-coverage-tests-v1`。云端复审指出的3项问题已在[correction-r1](correction-r1/README.md)修正并以新source验证；旧a09完整载体与raw保留。

当前结论：新源真实Release Core/App build通过；20birth-mode cells/20离屏图、3项执行owner控制通过、geometry rollback为N/A；所有cold restore用enabled。实际AppDelegate为Round/enabled的3个producer lifetimes，真实settings/world profile一致，profile-only旧值负控拒绝。真正absent Core及依赖module独立emit后，App scoped typecheck通过；没有absent完整链接/runtime主张。

完整correctness/timing与daily/release仍开，未跑benchmark、未替换daily App。最新[报告](correction-r1/README.md)、[恢复链](correction-r1/RECOVERY.md)、[源摘要](correction-r1/SOURCE-CHANGE-SUMMARY.json)、[smoke摘要](correction-r1/SMOKE-SUMMARY.json)。中央入口dirty，合并建议另存，不覆盖其它owner文档。

## 2026-10-29 source restoration

The expanded `source` tree was retired after independent SHA-verified restoration of all 518 files from the retained corrected-r1 carrier. Before historical commands need that path, run `python3 data/investigations/storage-consolidation-20261014/git-maintenance/restore-native-private-source-20261029.py` from the project root. It verifies the carrier and each member, restores metadata and refuses overwrite. The older source-checkpoint has six differences and is not the restoration source. Correction patch, results and bounded acceptance remain unchanged.
