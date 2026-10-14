# 自定义SVG导入第一阶段：资料模型与版本存储

日期：2026-10-01。范围依据为[颈部及导入需求](../requirements-open-questions.md#L348)、[既有基础](../handoff/svg-custom-shape-import-foundation-2026-10-01.md)、[后续事项](../handoff/expanded-backlog-decisions-2026-10-01.md)。本阶段只交付可供后续导入流程使用的独立资料模型和存储，不加入2.1发布卡点。当前没有SVG预览界面、共享解析器、生成器产品接线、真实认证执行器、动态形状目录或世界存档接线，不能称为完整SVG导入可用。

验证结果：Root统一4路Release构建及9路独立测试完成，13项全部通过，0失败/错误/跳过，306份输入在运行中不变。原始命令、XML、日志及复算见[data验证记录](../../data/investigations/svg-import-foundation-2026-10-01/README.md)。该结果覆盖模型、存储和报告绑定，不覆盖SVG实际生成、真实认证或产品导入体验。

## 新增文件及API

| 文件 | 责任 |
| --- | --- |
| `Sources/BalloonSpace/CustomShapeModel.swift` | 自定义ID、预览范围和选择、颈长、生成处理结果、认证报告与策略、检查结果、真实SHA包装 |
| `Sources/BalloonSpace/CustomShapeStore.swift` | 不可变修订落盘、原子当前版本指针、恢复检查、合格资产字节读取 |
| `Tests/BalloonSpaceTests/CustomShapeStoreTests.swift` | 13个存储及合同测试方法。Root统一Release构建及执行全部通过 |

`CustomShapeID`使用单值字符串`custom:<小写UUID>`编码，与七个内置形状名称隔离。一个新导入生成一个ID，相同SVG允许创建不同颈部选择的两个资料；不以文件名、显示名或来源hash作为身份。编辑名称、来源或导入选项时仍使用同一ID，存储版本另用UUID。世界存档日后必须保存该完整ID，缺失时保留ID并报告，不能退到内置形状。

`CustomShapeImportOptions`默认颈长1.0，允许0.6至1.5，非法值拒绝而非静默夹紧。选择分为自动标准气嘴、手选气嘴基点及方向、保留SVG颈部的区域多边形。手选必须同时给出预览范围。区域在本阶段只检查点数、有限值、范围及非零有向面积；边界归属、自交和颈部有效性留给真实解析及认证。

`CustomShapeGeneration`与用户请求分开，保存生成器版本、实际使用标准气嘴或SVG原颈部、回退原因。用户请求保留原颈部但生成器用了标准气嘴时，原因不能为空，用户原区域及颈长继续保留。存储本身不尝试识别颈部，也不主动执行回退。

`CustomShapeStore(root:)`必须显式指定目录，没有默认AppSupport路径，没有启动或设置写入副作用。`save`接受新导入或旧版本的修改：新导入用`expectedRevision:nil`，修改必须传上次读取的revision，不符则拒绝。`inspectAll`返回草稿、损坏及缺失条目而非只返回成功项；目录枚举错误直接抛出。`inspect(id:policy:now:)`返回原ID、可读资料及逐项问题。`loadEligible`只在全部检查通过时返回资料和验证后的原SVG/生成资产字节，不能作为注册动作。

## 选择坐标及转换合同

保存的点是预览范围内的归一坐标，x向右、y向下，均在0至1之间。`CustomShapePreviewFrame`保存SVG用户坐标中的minX、minY、width、height，并标明范围来自SVG的viewBox还是完成元素及组变换后的绘图范围。手选基点和多边形来自同一范围，方向是该归一坐标系内的向量，不是第二个点。自动选择不需要预览范围。

后续界面必须先逆转屏幕布局、缩放、留白及平移，再得到归一坐标，不能直接把屏幕像素除以窗口尺寸。还原SVG用户坐标：`xSVG=minX+u*width`、`ySVG=minY+v*height`。当前balloonc轮廓采用y向上，米制缩放在main中完成，因此与其接线时应按同一`metersPerPixel`得到`xMeters=xSVG*metersPerPixel`、`yMeters=-ySVG*metersPerPixel`，若生成器另有居中偏移，点与全部轮廓必须一起平移。方向先恢复为`(directionX*width,-directionY*height)`，再归一到单位方向；区域逐点执行相同转换。保存原坐标而非转换后的像素或网格顶点编号，使重启及预览尺寸变化不会改选区。若解析器或坐标规则改版，要重新生成和认证。

手选是用户明确输入，后续生成器不能把手选点或方向改回自动推测结果。若基点不能落到允许的主体边界，必须明确拒绝或提供用户可确认的修正。标准气嘴回退只更改实际颈部处理结果，不能静默改掉用户选择或颈长。

## 持久化与完整性

目录为`<root>/<id的UUID>/revisions/<revision>/source.svg`、`generated.balloonmesh`及`manifest.json`；该ID目录下`current.json`保存当前revision及manifest的真实SHA-256。显示名与原文件名仅作信息，不进入路径。源SVG复制保存在库内，原位置移动或删除不影响库内副本。生成资产必须在自身字段中保存相同自定义ID、`sourceSVG=source.svg`及原SVG的真实SHA-256，`bytes=<长度>`会被拒绝。本阶段不改全部旧内置资产。

写入前验证参数、资产来源及报告绑定；新修订完整写出并逐字节回读后，才用原子写更新current。失败不会先改旧current。旧修订保留，遇到中途失败的新修订可能留在磁盘，但没有current引用就不被恢复为当前资料。没有自动删除或垃圾回收。每个进程内多个实例共享写锁和读取锁，并有版本冲突检查；尚不支持多个独立进程同时写同一库。原子文件替换保护正常读写及普通重启，不宣称已做断电持久性验证。

检查会报告缺少/无法读取原SVG、来源改变、缺少/无法读取生成资产、资产改变、格式错误、来源字段不匹配、资料hash错误等。没有内置形状替代路径。SHA复用`PatternImageLibrary.sha256Hex`的现有实现，无新增依赖或重复SHA算法。测试包括标准已知向量。这个复用目前位于App目标；日后共享存储到独立库时，可以提取该既有实现及测试，再由图案库和导入库共用，不应再写一份算法。

## 认证边界

认证报告状态必须明确为pending、failed或passed，且绑定原SVGhash、生成资产hash和配方hash。配方hash包含用户选择、预览范围、颈长、生成器版本、实际颈部处理及回退原因。读取还核对策略版本、必需检查名称、每项结果和时间，缺失、重复或失败检查、未来认证时间、到期报告及旧策略均不合格。未提供到期时间表示只由策略/生成器版本和内容绑定失效，不代表可以复用旧策略。

没有宽松默认策略，后续产品接线须从真实认证器定义必需门，包括几何、三态、颈部和局部充盈资产映射。当前传入报告只具有本地一致性检查，不是数字签名，也没有执行C1至C12或局部充盈物理门。测试中的passed报告与网格均为明确标注的合成存储夹具，不是可用自定义形状认证证据，不注册到App。

## 共享解析器方案及下一步

当前`SVGOutlineParser`在balloonc可执行目标，App不能复用。下一阶段应把这一个实现移到`BalloonMeshKit`，公开`parse`、`extract`及提取结果，同时保留变换、展平及环提取的现有算序；balloonc和App共用同一入口，不复制解析器。App已依赖BalloonMeshKit，SwiftPM无需新增第三方依赖。迁移前先保存既有SVG结果夹具，以内置七形状和已知失败轮廓核对结果。

现有解析器不公开viewBox范围，且extract只翻转y轴，米制缩放实际在balloonc/main。共享接口需补明确的预览范围和用户坐标到生成坐标变换结果，避免沿用现有注释中已完成米制转换的错误印象。后续还要支持从库内Data解析，新增手选点/区域传入生成器，标准气嘴替换及真实认证，之后才接动态形状目录、菜单、设置和世界存档。物理资产和局部充盈改动须等外部性能及Notes工作协调。

当前新增Swift文件由既有SwiftPM目标自动发现，第一阶段没有必须修改的既有源码patch，已统一编译并运行`CustomShapeStoreTests`。不提前接App启动注册、改固定BalloonShape语义或修改WorldPersistence。当前验证记录在[data目录](../../data/investigations/svg-import-foundation-2026-10-01/README.md)。
