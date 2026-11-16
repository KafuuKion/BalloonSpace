# 云端旧草稿的构建恢复缺口（历史观察，最终本地包可直接补齐）

当前交接不要求云端先收到或读过config v2；本机已有真实v2可直接合入并由本机owner核验。以下为00:29旧云端草稿的工程事实，不是新增用户门槛。完整源包 SHA `6ad4ef…` 的 1709 文件均核过，但文件完整性不等于构建依赖完整性。

1. `handoff/Package.swift` 在载入 manifest 时直接读取 `packaging/liquid/build-profile.json`；归档中无此文件，也无 packaging/liquid/。现成 SwiftPM 路径因此在读取配置时即失败，不能标“一条命令可重建”。已交本机协调者从真实当前源补必要配置，不在云端猜 profile。
2. `build-recipe/{core,mesh,app}-argv.json` 是真实运行来源，包含本机绝对路径。Core 的 166 Swift 源、Mesh 的 9 Swift 源均可在源树定位；App 参数中的 Core/Mesh 输出对象可以对应前两步。App 还链接历史 `BalloonWorld2.o` 与 `OrientationEnvironment.o`，其源目录已保留，但没有给出这两个对象的实际 argv。需实际匹配源码/宏/构建命令说明；不能假定任意同名旧 object 可替换。
3. 包内 `packaging/Info.plist` 实值是 **2.1.0/build22/dev.kion.balloonspace**，不是当前成功候选 1.5.12/build38；包中只有另一份旧 NC7 Info，无当前 liquid Info。不能运行通用脚本后把生成版本冒成当前产品；需要实际版本/namespace配套 plist。
4. 通用 `scripts/build_app.sh` 与 `package_resources.sh` 是历史通用入口，后者只处理 meshes/icons，不是现有 custom-SVG Python runtime / liquid 发布的完整专用打包方案。完整实际 `release-resources/` 已在原包，接收者可保留它；最终配套打包说明需引用真实源/配置，不把通用脚本冒成已验当前生产流程。
5. 当前已成功的原生 1.5.12/build38 和二进制 hash 是真实结果，不因以上恢复缺口被否定；**独立干净重建未验**。不为证明“已核过”再无收益重编，先补明确缺失资料。

本机协调者正在必要安全收口中，最终回复前本表保持 pending。不改变任何源代码、当前 .app 或用户状态。

## 00:37 本机补充回执
本机已生成独立 v2 配置补充 `handover/BalloonSpace-build-config-supplement-v2-20261030.zip`，11,301字节，SHA256 `81d2f96ff9d5d38ba3858be495d2b300fb4a029a5f2a3ff9b3fbf31752392848`。含实际1.5.12/build38版本plist及恢复说明；现有stage的release-resources与当前bundle Resources本机递归核相同。原profile与真实argv有差异，补充保留原件及按实参构造的候选；候选干净build/独立bundle未验，不设必须重编的新门。

该新补充agent上传被拒，未执行、无DriveID；云端尚未取得实字节。不可用猜造profile或替代通道传同被拒内容绕过；云端副本仍不声称已含；本机最终包可直接使用现有v2，正常交付不必等待云端取得。

本机commit对应清单 `data/build-evidence/r16-material-union-20261029/commit-source-manifest.json` SHA256 `e13a91816751aa7e17b7dd3efdccfb1835c979d0d2ffc60fb4b9fe034d38411e`；本机实际核31源码与stage逐SHA相等，第32版本plist由v2提供。清单hash来自本机回执，云端未取得清单字节，不冒称已独立核这份清单。

## 02:54 交付路径澄清
前述是**云端已有draft**缺字节，不是要求v2必须先传云端。本机v2真实存在，可由唯一本机收口owner纳入最终本地handover并实际核验；本方云端不冒读过v2，不替被拒数据转传。最终本地完整包可直接交用户。最终cleanbuild未验如实留给接收方，不增本阶段编译门。
