# StandardMeshSeed API测试准备

本目录只新增待执行Python测试脚本和审查记录，没有修改生产代码或既有测试。测试使用冻结round-v3资产中的真实standard坐标、区域/气嘴拓扑、MVC/三角数据及已编译rest数组，去除旧keyframes、面积表和最大颈位移。为满足seed API隔离合同，脚本加入一个明确标记的工程材料/source包装；包装不是新SVG的真实`makeBalloon`静态标定结果。正例生成后把API mesh与同一标准输入直接交给旧数值kernel得到的mesh逐字节比较，仅验证包装等价，不声称认证、真实SVG新生成或材料标定。

执行入口：`python3 data/svg-import-preview-2026-10-01/standard-seed-api-tests-preparation-v1/tests/test_seed_api.py`。当前只做了Python AST语法解析，未导入测试模块、未运行SSF生成或单测。

覆盖项包括SHA/source/recipe/resource limits、重复JSON键、派生占位字段、完整rest数组与五条保留气嘴边的绑定、region顺序和标定名称、多个孔桥复用外端点、boundary/loops/MVC/三角/material边界及超Double范围JSON整数。孔桥测试直接针对`seed_api._region_walk`结构校验，不把它描述成几何/物理认证。

初审发现Python端对material law过宽且未拒绝未知顶层seed字段，Root已修生产API：五个校准law参数按固定运算顺序精确校验，13个seed顶层字段使用白名单。当前脚本以四个law值的`nextafter`变体和未知`placeholderDelta`字段覆盖这两处修复；本轮仍未修改生产代码。
