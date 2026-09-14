# 物理数据来源索引

- 采集日期：2026-09-14
- 用途：支撑`docs/physics-algorithm-design.md`中的常数、材料律形态和默认值推导；区分「可查证事实」「模型推论」「无来源的推测」三类。
- 本次会话没有网页搜索工具，只能直接抓取已知URL。抓不到的条目如实标注，不冒充已核对。

## 一、可查证事实（附URL）

| 编号 | 数据 | 取值 | 来源 | 备注 |
|---|---|---|---|---|
| S1 | 摩尔气体常数R | 8.314462618 J/(mol·K)，精确值 | [NIST CODATA 2022完整列表](https://physics.nist.gov/cuu/Constants/Table/allascii.txt) | 2019年SI重定义后为定义值 |
| S2 | 标准重力加速度g | 9.80665 m/s²，精确值 | 同S1 | |
| S3 | 标准大气压 | 101325 Pa，精确值 | 同S1 | 环境气压默认值 |
| S4 | 理想气体摩尔体积（0°C，101.325 kPa） | 22.41396954 L/mol | 同S1 | 用于核对mL到mol换算 |
| S5 | 空气摩尔质量与密度 | 28.97 g/mol；1.205 kg/m³（20°C，1 atm） | [Engineering ToolBox：Density of Gases](https://www.engineeringtoolbox.com/gas-density-d_158.html) | 该表NTP口径为20°C、1 atm |
| S6 | 氦气 | 4.0026 g/mol（表中写4.02）；0.1664 kg/m³（NTP） | 同S5 | |
| S7 | 氢气 | 2.016 g/mol；0.0899 kg/m³（STP，0°C） | 同S5 | 20°C值由理想气体律换算约0.0838 kg/m³ |
| S8 | 二氧化碳 | 44.01 g/mol；1.842 kg/m³（NTP） | 同S5 | |
| S9 | 液态水密度（20°C） | 998.21 kg/m³ | [Engineering ToolBox：Water Density](https://www.engineeringtoolbox.com/water-density-specific-weight-d_595.html) | 「液体水」作为内容物或环境介质时使用 |
| S10 | 球体阻力系数 | 0.5（ToolBox表）；工程常用0.47 | [Engineering ToolBox：Drag Coefficient](https://www.engineeringtoolbox.com/drag-coefficient-d_627.html) | 气球雷诺数约1e4到1e5，处于该区间；本项目取0.47 |
| S11 | 氢/氦在空气中的单位体积升力 | 氢1.202 kg/m³，氦1.114 kg/m³（0°C海平面） | [Wikipedia：Lifting gas](https://en.wikipedia.org/wiki/Lifting_gas) | 用于核对脚本算出的12英寸气球净升力量级 |
| S12 | 橡胶气球压力曲线理论 | 压力随半径先升后降，James-Guth理论峰值在r_p = 7^(1/6)·r0 ≈ 1.383 r0；大拉伸时因结晶等效应再次上升；两球实验中一大一小是稳定平衡 | [Wikipedia：Two-balloon experiment](https://en.wikipedia.org/wiki/Two-balloon_experiment)，引用Merritt & Weinhaus 1978，Am. J. Phys. 46(10) 976，[doi:10.1119/1.11486](https://doi.org/10.1119/1.11486) | 这是需求文档「高、低、更高」曲线的物理出处；注意它是压力曲线而不是材料应力曲线 |
| S13 | 橡胶气球非单调压力对半径特性与稳定性 | 专著整体论述 | [Müller & Strehlow，Rubber and Rubber Balloons，Springer LNP 637（2004）](https://link.springer.com/book/10.1007/b93853) | 只抓到目录与简介，未读正文 |
| S14 | Mooney-Rivlin模型形式 | 不可压缩两参数模型，通常在应变小于100%时拟合良好 | [Wikipedia：Mooney-Rivlin solid](https://en.wikipedia.org/wiki/Mooney%E2%80%93Rivlin_solid) | 具体常数页面未给出 |
| S15 | 橡胶小应变杨氏模量 | 0.01到0.1 GPa | [Engineering ToolBox：Young's Modulus](https://www.engineeringtoolbox.com/young-modulus-d_417.html) | 覆盖硬橡胶，气球乳胶应在该区间下限以下，只作上界参考 |
| S16 | 显示器物理尺寸API | `CGDisplayScreenSize`返回毫米尺寸；无EDID时按72 dpi估算 | [Apple Developer：CGDisplayScreenSize(_:)](https://developer.apple.com/documentation/coregraphics/cgdisplayscreensize(_:)) | 「1:8显示比例」默认值的实现依据 |
| S17 | XPBD | Macklin, Müller, Chentanez，XPBD: Position-Based Simulation of Compliant Constrained Dynamics，MIG 2016 | [PDF](https://matthias-research.github.io/pages/publications/XPBD.pdf) | 柔度约束公式 |
| S18 | 小步长 | Macklin等，Small Steps in Physics Simulation，SCA 2019 | [PDF](https://matthias-research.github.io/pages/publications/smallsteps.pdf) | 「多子步、每子步1轮」方案依据 |
| S19 | 形状匹配 | Müller等，Meshless Deformations Based on Shape Matching，SIGGRAPH 2005 | [PDF](https://matthias-research.github.io/pages/publications/MeshlessDeformations_SIG05.pdf) | 分簇形状匹配依据 |
| S20 | 物理一致的形状匹配 | Müller等，Physically Based Shape Matching，SCA 2022 | [PDF](https://matthias-research.github.io/pages/publications/Physically_Based_Shape_Matching___SCA_2022.pdf) | 形状匹配刚度与物理量的对应 |
| S21 | PBD基础与摩擦 | Müller等，Position Based Dynamics，2006；Detailed Rigid Body Simulation with XPBD，SCA 2020 | [PBD PDF](https://matthias-research.github.io/pages/publications/posBasedDyn.pdf)，[XPBD刚体PDF](https://matthias-research.github.io/pages/publications/PBDBodies.pdf) | 压力约束、库仑摩擦的位置级实现 |
| S22 | 现有原型实测 | MacBook Air M5 16GB，30Hz窗口矩形采集CPU占用约15% | 需求文档3.2节；`data/tests/spike-a-v0.2-user-test-2026-09-13.md` | 用户实机结论 |
| S23 | 12英寸气球未充气平铺尺寸 | 可充气部分含气嘴全长13.5 cm；主体长约7.5 cm、宽约7.0 cm；气嘴长约6 cm、宽约2.4 cm（照片估读） | 需求方2026-09-14在对话中提供两张带尺照片并读数；照片未存为项目文件 | 项目约定：「12英寸」为主体充到标准时的剪影宽度，对应平铺宽7 cm；极限状态主体宽16英寸。不同品牌安全充气尺寸有差异，这是本项目的约定而非通用事实 |

## 二、模型推论（由上表可计算，见`scripts/physics/derive_defaults.py`）

- 12英寸球体体积14.83 L；含压差修正后标准状态气体量折合环境条件15.42 L。
- 剪影方向拉伸比λ_std = 30.48/7.0 = 4.354，λ_max = 40.64/7.0 = 5.806；材料周向拉伸比π×30.48/14 = 6.84（仅记录）；未拉伸厚度t0 = 2.8 g / (930 kg/m³ × 111 cm²) = 0.271 mm。
- 单次充气量默认771 mL，自然漏气4.3 mL/s，自动充气514 mL/s（以上均以`data/physics/derived-defaults.md`为准，本节只是摘录）。
- 12英寸氦气球净升力约12.5 g，空气球净重约3.5 g；末速度2.4 m/s（氦，向上）与1.3 m/s（空气，向下）。
- 2D面积到3D等效体积的映射系数c = 4/(3√π) ≈ 0.7523。

## 三、推测（无可信来源，允许近似模拟，后续可替换）

| 参数 | 取值 | 为什么这样取 | 替换途径 |
|---|---|---|---|
| Mooney-Rivlin C1 | 0.18 MPa | 天然橡胶文献常见量级0.15到0.2 MPa，本次未抓到原始数据页 | 查Treloar或Verron & Marckmann 2003（后者URL在抓取黑名单内） |
| C2/C1 | 0.10 | 天然橡胶常见量级 | 同上 |
| 硬化指数m | 4 | 使硬化只在极限附近陡升，保住曲线的谷值 | 用户按观感调整 |
| 乳胶密度 | 930 kg/m³ | 天然橡胶0.91到0.95 | 查材料手册 |
| 气嘴有效口径 | 8 mm | 常见乳胶气球颈部内径量级 | 实测 |
| 孔口流量系数 | 0.6 | 锐边孔口常用值 | 工程手册 |
| 球体附加质量系数 | 0.5 | 势流理论球体结果 | 教材 |
| 标准状态内外压差 | 模型算出约4.1 kPa（实测标定后；标定前1.36 kPa） | 未抓到实测数据页；绝对量级与C1成正比 | 查Merritt & Weinhaus 1978正文，或用压力计量一只气球 |

## 四、本次没能获取的来源

- Verron & Marckmann 2003《Numerical analysis of rubber balloons》PDF：URL在抓取黑名单。
- Merritt & Weinhaus 1978全文：仅通过Semantic Scholar API确认题名、作者、DOI。
- 商用12英寸乳胶气球规格页（重量、氦气容量、未充气尺寸）：Qualatex产品页无参数；Balloon HQ FAQ页为客户端渲染，抓取为空。
- 气球实测内压数据：未获取。
