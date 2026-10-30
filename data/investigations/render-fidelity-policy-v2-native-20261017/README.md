# Candidate A 原生离屏限定验证，2026-10-17

Candidate A 在本次限定状态/外观矩阵通过。它只把明确版本化的 CPU affine TV 策略从 2^-20 改为 2^-19，并增加追踪。未合入产品、替换日常 App、呈现 drawable 或更改系统/用户设置。生产整合、全外观、完整动态循环、GUI、性能和用户视觉接受仍 OPEN。

## 结果

| 状态 | baseline v1 | Candidate A v2 | A/B staged / 共同接受态 delivered | corrections |
|---|---|---|---|---|
| birth | ACCEPT | ACCEPT | 逐字节一致 | 3 |
| advance1 | ACCEPT | ACCEPT | 逐字节一致 | 1 |
| advance2 | totalVariationBudget | ACCEPT | 逐字节一致 | 2 |
| advance3 | ACCEPT | ACCEPT | 逐字节一致 | 5 |
| advance4 | ACCEPT | ACCEPT | 逐字节一致 | 1 |
| advance5 | ACCEPT | ACCEPT | 逐字节一致 | 0 |

baseline 的 advance2 保留原 totalVariationBudget 拒绝，目标哨兵未改变；advance3–5 是拒绝后的诊断续进。所有六态的 normalized 物理绑定、packed geometry/fields/attributes、实际 Uniforms、resolved staged 相同；共同接受的五态 delivered 相同。已逐字复现旧 b350 观测的 birth/advance1 像素及 packet，原 primitive210 的字词完全匹配；primitive2032 仍接受。每个真实 owner、incarnation、root、World publication、revision、源绑定与 live gate 单独保存，未跨进程移植 receipt。root、UUID 以及由其派生的 readback/transport digest 不冒充跨运行相等。

Phase2 共36项：A 36/36接受；baseline 24接受、12拒绝（全部是 advance2 原 TV 拒绝）。birth/advance2/advance5，各测 crystal、pearl、matte、metal、optical off、alpha0/0.5/1、agate、cloud、selected outline、rgba16Float EDR。每态所有模式复用同一个真实当前 snapshot/owner；仅一次物理轨迹重放，不按材质重复物理。实际绑定 selector、全部 Uniform 字节与目标格式已核验。36组 staged 与24组共同接受的 delivered 全字节一致，A 的36组 delivered 均等于 staged；EDR所有存储 half 均有限。

本机 scalar 控测：PASS vectors=303 accepted=220 refused=83 all four accepted summary bitpatterns exact。这是 CPU 合成/保留向量证据，非 GPU 覆盖。Phase1 A 的 tampered-pose/ stale-birth/ wrong-World 实际分别拒绝为 identity/stale/stale，fresh-valid-birth 恢复通过。后加 Phase2 adapter 的二进制没有冒充重跑这些四项负控。

## 未运行与边界

- ink/decor: existing hook found, no retained bounded edge-intersection fixture bound to this Donut owner
- liquid/region: approved gas-only Donut trajectory supplies no liquid state
- neighbor-light and overlap: single authenticated Donut owner; no retained two-owner frozen fixture
- late invalidation/count-color mismatch/capacity/resource fault injection: no retained exact runtime injection hook in this source; historical tests are not marked rerun
- live numeric optical cap: hidden behind private owner; actual field words and source-bound optical policy retained; no debug-owner bypass

未运行 raw-vs-used 配对 shader/ABI 诊断。零 A/B 像素差只证明 CPU gate 修订没有改变既有 used-q GPU 输出，不是理想原始场误差、任意重叠场景或所有外观的显示定理。1/16 composite code 与1/64 alpha code 仍是工程建议，未当作用户接受门。EDR仅为额外经验覆盖。

## 来源与实际构建身份

输入 Drive `1AGNXZ1qf-bU4GoJGglqogTztY7OQ40Gc`，131100 B，SHA256 `8800658e83a27218d7fcd11d779e2fd4df1bbd829661c96c112c7edaadddac7a`。本机受支持 Drive connector 获取原始下载引用后，以正常 TLS 真正下载并核验。首个沙箱 DNS 失败已恢复，没有把 cloud 路径冒充本机文件。521 个 b350 exact file pins 和两个 proposal base pins 全部核验。输入、原始来源 topic 与活动 checkout 未改写。

| 变体 | composed source SHA256 | 实际 binary SHA256 |
|---|---|---|
| build-enabled-baseline-phase2 | `37a2d9ef827de14071596a782f2808d5c14aec52dbb77ae3dc57e1366a81c7ed` | `cd5183b9b648342739c422d8f95d86ac5b713ae7ce0bae9fe65883613e9bc8a3` |
| build-enabled-baseline-r2 | `1f96166fc14386f3295657276f49dc5434337d88ba2178698d021709cb91c298` | `ddedf7fb6e113d6d4c5469f649979c514dcb8902ca3578e73a80d7abf1d35655` |
| build-enabled-candidate | `f6464f0fe93314c7509e82372cf34d18f78eba62a2935317e980015179886359` | `5e77e5febd4ac44989931f254a3913e683964080cae074168872e4f717e431fe` |
| build-enabled-candidate-phase2 | `a51d0b0cd331a2c6c072286c82af2f6444c7514bde20d0e78700d7d17c2a3cc6` | `86f82aa1c6c0a9916ffd2c70b2a515bfc44b67588b90bde35b025a32b0b684ba` |

完整命令、profile、时间、SDK、OS和输入/binary路径见 [身份表](SOURCE-IDENTITIES.json)、各 build/run 的 INVOCATION/RESULT/EXIT。Swift 6.3.3，Release WMO，jobs2，macOS14 arm64 target，SDK26.5，实际OS26.5.2。编译与GPU run串行分开，未作FPS/吞吐/发布性能声明。首次重定位 PCM 路径失败与 scalar time 沙箱 sysctl 失败均完整保留并成功恢复。

当前 session ID `01a147c6-9b46-70de-a40d-24d0f555903c` / host `durable`。请求为 gpt-6.1-sol/xhigh，但工具未暴露实际 model/effort，本机数据库没有此 durable 会话，故实际运行模型尚未独立核实。已向调度端询问；不把 requested 值写成运行证明。项目 .agents/skills 不存在；只读了本机 BalloonSpace 记忆段，Personal Context 返回本会话不可用。

metadata-only 附录 Drive `1380hh0-gwQTFjUKL3XNxvn9UGwFu4RU6`，5372 B，SHA256 `b978bd82ffc5f3e41bb6197703f4d20f82d02d28dd3558f2d332f490ddc9f754` 已本机校验。7项只改 exact/provenance，实际输入/expectedBits/源码与原包不变。见 [本机复核](VECTOR-METADATA-ADDENDUM.json)。附录独立保留，没有重写旧包。

## 实际图像与数据入口

- [黑/白/棋盘底总览](images/phase1-contact-sheet.png)，[孔洞、外肩、两个 correction 裁剪](images/phase1-crops.png)，[advance2 外观矩阵](images/phase2-appearance-sheet.png)。这些来自实际离屏像素，没有生成式重绘。
- `evidence/run-{baseline,candidate}/capture/state{0,2,5}-draw0-*` 保存实际 BGRA、Uniforms、完整两个 witness 的 field32/UV32/expanded vertex/corner normal/clip/transform/buffer hash/source-owner 绑定。known advance2 首次 draw 的 witness8366 B + Uniform JSON1563 B + raw Uniform896 B =10825 B，每策略小于16KiB。
- 原 alpha 独立保留。raw RGBA PNG 只是原 premultiplied BGRA 的无损换序；常规查看用 straight-alpha PNG 是明确标注的派生图。底图合成为 native premultipliedRGB + backdrop*(1-alpha)。裁剪仅作 nearest-neighbor 放大。EDR图只作clipped preview，原half数据保留。
- [Phase1矩阵](PHASE1-RESULT.json)、[Phase2完整36行矩阵/未运行项](PHASE2-RESULT.json)、[像素误差](PIXEL-ERRORS.json)、[scalar结果](SCALAR-RESULT.json)、[恢复入口](RECOVERY.md)。

建议在经过审阅的上述源/状态/模式范围继续采用 A 做下一步整合；本轮不批准全局外观或发布。不需要增大预算、候选 B 或更改几何/shader 来解释本轮结果。

## 保全与收口

本任务独立声明 own source/evidence/cache 和 own ledger entry；其它父预留不变。local carrier 包含全部实际二进制；compact carrier 包含完整 source、失败与成功证据、真实图像、来源与恢复清单。每个新 carrier 使用 xz -9，验证成员hash/mode与独立完整恢复后才允许自有冗余副本/缓存进入唯一 __deprecated batch。同卷移动物理回收0 B。实际保留/技术可清理路径、logical/allocated/carrier bytes、前后实际free及最终 storage_check 发现，以 SESSION-CLOSEOUT.json、STORAGE-CHECK-FINAL.json 和后续Drive收口回执为准。大数据忽略，不stage、不commit、不push；CURRENT/catalog和较新cloud实验不覆盖。

补充未运行项：source/capability-spoof and absent-profile build controls: retained source/previous evidence only, not rerun in this bounded task。

紧凑包 Drive `1Ep6WVPX0lLAMKlOJSR-GIv3795U94Eha`，7531400 B，SHA256 `ac5b0ed1db62b7e7b9fb749fe3fb7cfa5921d4144c6bffb05fdbb08b51ce3dd3` 已fresh raw readback逐字节通过。local carrier 16714176 B / `bb1989c8b9c98567f49670d61e5f8330be484683762912f9530f0f3c16905e67` 保全实际二进制。2874/2879 payload 的独立完整恢复均通过。初轮收口移动1146591295 logical B /1172516864 allocated entry B，实际free41667870720→41667837952 B，物理回收0 B。新收口carrier及后续小验证副本见FINAL-CLOSEOUT和DRIVE-RECEIPT-CLOSEOUT。

最终显式 `python3 scripts/dev/storage_check.py --max-entries 1000000 --max-seconds 60`：exit1 /ok:false，扫描complete，available41628299264 B。共享SwiftPM logical5417531267 B超4GiB为owner review warning；error仍是其它任务lifecycle索引指向 `orientation-sign-filter-native-20261015/product-performance-ordinary-shapes-native-20261016/measurement-r1-20261016/package-attempts/RESULT-PACKAGE-attempt-01-zero-byte.tar.xz` 的既有零字节包。未触碰该owner材料，未宣称项目级存储通过。

## 2026-10-22 approved redundant-batch deletion

The exact previously retired `__deprecated/` batch for this topic was permanently deleted after explicit user approval. Its small original closeout control receipts are conserved byte-for-byte under `storage-consolidation-20261014/report/storage-growth-20261022/control-receipts/`; canonical source/inputs/results and the existing verified recovery carriers remain retained. See [the exact execution receipt](../storage-consolidation-20261014/report/storage-growth-20261022/approved-delete-execution-receipt.json) and [current outcome](../storage-consolidation-20261014/report/storage-growth-20261022/APPROVED-CLEANUP-RESULT.md). Frozen older receipt path strings record provenance; the deprecated copies themselves are now absent. No active input, exact binary, valid lock or current build was released by this action.

## 2026-10-29 capture restoration

The four expanded capture trees were retired after independent restoration and SHA verification of all 615 files from the retained compact carrier. Before historical capture-path invocations, run `python3 data/investigations/storage-consolidation-20261014/git-maintenance/restore-render-fidelity-captures-20261029.py` from the project root. The script verifies carrier/member hashes, restores metadata and refuses overwrite. Summaries, input, source and bounded A/B conclusions remain; this is not current product acceptance.
