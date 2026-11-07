# R43：统一实际自交修复与准入，删除后置ULP搜索

唯一产品主线顺序接续R42第33步真实拒绝，生产R33/R31未改。最新本机最多1项持续有效，无App/UI/新session/权限变动，TextEdit不重试。

## 纠正直接终端归因

R42外部body0 edge115/body1 edge45使接触QP方向极小的记录真实存在，但**最终拒绝的直接原因**是body1端点自身148/151与148/152严格交叉。其原局部修复按`hasResolvedSegmentPenetration`过滤后报告5→0可见冲突，后置exact dyadic单ULP搜索仍发现2处而拒绝。不能把前三次QP收敛或外部事件单独当作这一终端报错的根因。

保存完整R42值的独有切片在`raw/endpoint-witness.json`，源身份/几何条件见GEOMETRY-OLD/NEW-PLAN。提取真实源码的两方法，并复用当前R42原生数学/材料域，执行旧/新纯几何对照，不构造World、不推进物理。宿主提供实际q/epoch/next、该真实干燥单环分支，空近墙集，不能当完整SoftBalloon或App测试。

旧方法保持2处严格交叉，新方法使用已有点边响应一次清除两处，最大位移0.000034827695562285026m。独立Fraction从输出的IEEE值重算所有非邻边：新self0，跨球14→14，无新跨球pair。详见[GEOMETRY-INDEPENDENT-AUDIT](GEOMETRY-INDEPENDENT-AUDIT.json)。首次切片断言和随后宿主文档注释拼接编译错误均保留，分别0child、1个编译exit1，0World；修正的是提取包装，未改变物理来掩盖失败。

## 代码范围与简化

仅原`separateReferenceRepresentableContacts`已经限定的干燥单环reference范围，统一使用same exact proper-cross集合，进入现有点边/相邻支撑/局部弧响应。完整材料域/墙约束/逐次冲突减少准则保持，wet/multiloop原路径不改。不增加stored字段、间隙参数、求解预算或力增益。

后置单ULP贪婪搜索整段删除。严格交叉修复、准备和最终准入使用同一判据，合法touch仍合法；有限精度算子异常继续抛错。没有拿后置门的简单删除当准入放宽。

[R43候选源与补丁身份](CANDIDATE.json)保留准确生产前像、三源postpins和完整可逆补丁。前两源是R42接受原点/共享接触的同一候选；新增变化只在Soft端点路径。原点/history共享计划、R31归还guard和R33 profile不改。

唯一新Core编译后，只从R42第32步末次接受CP续算，位于`../admissible-escape-r42/raw/checkpoints/last-before.checkpoint`，SHA256 `fd1c49bed0f81706756cdce009275dea7f2572dfe4954d81ccd7af1e172588e5`。前32步和旧靠近/释放不重播。整体重叠清除及8步保持尚未通过前，普通/第三体/墙额外运行控制不启动；纯几何通过不作World/产品验收。

## C40/C46接收边界

[COMBINATION-BOUNDARY](COMBINATION-BOUNDARY.json)保留初次R43生产补丁对C40的F0失败：C40把旧ULP调用包在`if !c23JointActive`，调用删除hunk上下文不同。只移除这一准确条件调用，保留C40的jointActive不修复分支和`q==certified && entry==certified`门，再生成显式[R43-on-C40.patch](R43-on-C40.patch)。该重基补丁零fuzz正反恢复全部三源原hash通过，不能把初次exit1写成直接可合流。此处组合Core/App构建仍0。

C40仍是低气量稳定恢复基线，C41–C46的真实失败及源/native保留原owner入口，不重跑，不promote C46。其cap/方向变化后冻结finite-entry响应责任仍待未来唯一主线顺序调查。R43没有用低气量旧World/Soft整文件覆盖当前候选。
