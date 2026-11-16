# 最终本地装配建议（工程建议，不是新用户限制）

配置v2已经在本机真实存在，不需要先传云端才可交接。最终由既定唯一本机收口owner在清理实际完成后，利用现成资料组成主repo `handover/` 内的新版本包；`./build/`仍用于正式.app。无需为组包另开新开发或重编。

1. 保原用户提供stage（SHA6ad4ef161c4f36a455a7f364f1f0997fd2bc77bab632ba9f64a5f71cc309f9f3）作为明确旧base，不改原件。最终源码以实际repo、实际最终commit/tree为准；第一轮Git139实际已完成（2e929→dd249）；最后128用户本人执行后采用实际最终身份并保两轮映射，不预填future hash。保用户WIP，不把旧stage自动当最终repo全树。
2. 本地纳入现有 `handover/BalloonSpace-build-config-supplement-v2-20261030.zip`（11,301字节，SHA81d2f96ff9d5d38ba3858be495d2b300fb4a029a5f2a3ff9b3fbf31752392848），实际核其manifest、profile/版本plist/构建和资源说明。云端未读这些字节，不代本机标核验。
3. 合并最新小文档；保完整原v1 DOCX/转换文本/Q和长期输入原件，云端已经全文核v1/Q。分清用户要求与助手建议，明确历史覆盖；不把本方并行/模型额度偏好强加外部agent。
4. 更新真实commit/build对应、清理完成回执、Git必要旧新映射和有效恢复索引。映射不声称可恢复已删数据。特别核四个用户明确保留.app仍在。保完整必要源码/配置/资源与最小复现，不携缓存、凭据或无价值历史。
5. 以真实最终目录生成逐文件大小/hash清单，打成一个可由用户直接转交的本地包，回读成员与hash；给准确本地路径/大小/hash。可复用现有组包脚本，但脚本中的1709/旧状态是旧stage事实，必须按实际最终包更新，不能靠硬编码验收。
6. 干净独立构建、UI未验项如实列为未验，不为完成包新增cleanbuild硬门。当前正常构建/启动/安全退出证据保留，不扩大成全App验收。
7. 本地完整交付不等于云端已含完整副本；不绕过任何已拒上传。Drive成功不是交付前置。实际交付后才切换本方dot默认4并行、全部非2D并避免本机任务；外部agent仍可优先做高难2D。

当前仅小文档更新，不重新生成大源归档、不删除旧稿。云端更新交接说明可与最后用户Git执行并行；最终清理结果、HEAD/map未到前保pending。先读完整用户空间原则，再将必要清理执行/冷存恢复导航和 CLEANUP-METHOD-REUSE.md 纳入；不得把历史绝对展开路径当仍存在。

## 项目内可读约束与包内引用（用户e97）
用户 Sentinel_e97faf3398248191b379c9716677fa76：“也请将2D项目开发约束等信息合并到本机项目文件夹中，并且在交接包中引用”。已落实入口为主repo `handover/DEVELOPMENT-CONSTRAINTS.md`，链接 `handover/external-agent-guidance-20261030/{requirements,docs}/`，不是仅ZIP里的资料。最终包保该入口及相同相对目录，主README引用它。约束原始authority仍为Drive CURRENT `1sfvrSCoy9SPI-8mlJL4n96Tj7dHZr1ZJ`（配套恢复`10zOimZGU0VjiDvwZ8v7TiAqsmL-AQ8Qf`）；本地材料是有时间和覆盖关系的交接副本，不另建唯一入口。

当前本机组包base `handover/BalloonSpace-local-handover-20261030.zip` 为46,331,281B/SHA4b5e968de7f212682358fb3ef2baff8747e64b256cca1bcf94cebd5b035be2e2，与原用户stage46,015,060B/SHA6ad4…不同。保两者准确身份，不能互换。最终源/配置/版本以actualrepo与实际manifest核，不把旧base冒新HEAD完整归档。
