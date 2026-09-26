# P3-J rabbit-cookie颈部链渲染退化门

2026-09-26，分支`codex/v2-p3j-rabbit-render-2026-09-26`，基点App合批`e9e05dd`。本批只改`BalloonRenderMesh.build`的构建期薄片判定阈值，不改物理网格、颈部链资产、运行时顶点或轮廓细分级别。与1.x的差异：2.x颈部链使rabbit-cookie标准态外接框变高，同一颈管的渲染面积门被错误放大；本批修复该2.x资产的渲染分类。

## 原始问题与资产来源

- 颈部链分支`claude/v2-neck-chain-2026-09-26`的提交`317942aff76c64ebc40296459084acc86aef9b9e`，资产路径`data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets/rabbit-cookie/rabbit-cookie.balloonmesh`，SHA256为`c6e2b6174580b8a7b6029556f50b64480689770995a75bcfa69044398cc79261`。App合批分支当前`Resources/meshes/rabbit-cookie.balloonmesh`仍是旧资产，SHA256为`69a16089190dbd9d1ff247557518f877fbd4a6310b3beb8f2793c4b393bca71f`。因此本批短门明确从颈部链提交提取资产，不能用当前App旧资产的渲染测试代替新资产验收。
- 颈部链认证结果`results/rabbit-cookie-cert.json`中，相对整个资产外接框面积的产品规则记23个非结块薄片；改用round标准态的绝对阈值后为0，资产外接框面积是round的1.2962倍。原渲染器会报84个「三种扇心都无法避免翻转」，颈部链原始日志为`dynamics/logs/render-seven-a.log`等。本批`before.log`以相同新资产、当前App渲染器复现84个，点名门按预期失败。

## 修复

原规则以每个形状标准态外接框面积乘1e-5作为有向叉积的退化门限。颈部链前48行与round逐点相同，而较高的rabbit-cookie球身把整个外接框放大，导致同一颈管的小正面积三角被多记为翻转。现取原相对门与`1.3263122460256524e-6m²`中较小者；该绝对上限正是颈部链认证所用round标准态外接框面积`0.13263122460256524m²`乘1e-5。负面积三角始终低于正阈值，仍会被判为翻转。原始`level=0`索引不变。新添内部`residualFlipCount`只用于短门读取构建期残留数，不参与渲染。

## 短门和待验

- `before.log`：新颈部链rabbit-cookie资产的点名门为84，按预期失败。`after.log`：同一资产、同一测试的渲染器输出降到3，通过。剩余3个为认证允许的结口薄片。`after-render-mesh.log`：颈部链点名门加当前App资产的渲染网格门5/5通过。复现脚本为`bash data/investigations/rehaul-2026-09/behavior-prototype/p3j-rabbit-render-2026-09-26/run-short.sh`，使用上述提交的确切资产，`-j 4`限制并发编译；脚本实跑输出在`repro.log`，同样5/5通过。
- 把修复移植到main`83836c9`后的独立集成分支，再运行同一脚本，`RenderMeshTests`5/5通过，原始编译与测试输出见`merged-short.log`。此结果含当前App侧Q71、Q73、Q65、Q62代码，但仍使用从颈部链分支取出的rabbit-cookie资产。
- 颈部链资产尚未合入App产品目录；这次只验证构建期阈值和现有网格门。资产合入后仍需检查rabbit-cookie实际离屏画面、动态形变下的翻转与结口薄片，以及七形状的合批门。本阶段按需求方要求不跑长时间渲染或全量红控。
