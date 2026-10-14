# SVG轮廓解析共享及预览资料

Root统一验证完成：最终`integration-release-v3`以4路Release构建、9路独立测试运行，38项全部通过，包含本阶段15项Reader方法、9份旧输入逐点Double位模式一致、预览5项、存储13项及既有静态几何5项，0失败/错误/跳过，运行输入未变。共享文件补充条件FoundationXML导入，Mac构建与测试通过，未运行Linux测试；外部仍需按其Linux环境核验。完整原始命令、XML和日志见[data集成验证](../../data/investigations/svg-import-preview-2026-10-01/integration-release-v3/execution.json)。下文子任务语法检查状态是交回时快照。

日期：2026-10-01。本阶段共享原balloonc解析器，使CLI和App能调用同一个实现，提供真实已解析轮廓及预览范围，并对不支持或不能完整读取的路径明确拒绝。没有调用形状生成器、认证器或物理求解器，没有动态注册自定义形状，没有App界面接线，也没有修改七个内置资产。统一Release构建及15项解析测试尚待Root执行。

## 文件与入口

唯一运行时实现为`Sources/BalloonMeshKit/SVGOutline.swift`。原`Sources/balloonc/SVGOutline.swift`移至`__deprecated/svg-parser-sharing-2026-10-01/balloonc/SVGOutline.swift`，原始字节同时作为基线证据保存在data内，不参与App或CLI构建。balloonc/main只修改原解析和提取两行，转为`SVGOutlineReader.read(fileURL:)`及`document.outline`，后续米制缩放、气嘴合成、网格及资产输出代码不变。

公开入口是`SVGOutlineReader.read(data:)`、`read(fileURL:)`，返回`SVGOutlineDocument`。文件入口先有界读字节，再走Data入口，不存在第二套解析逻辑。公开结果是不可变值，轮廓类型及预览类型都满足Sendable。

| 结果字段 | 含义 |
| --- | --- |
| `document.outline.outer`、`holes` | 与旧extract相同顺序及数值的SVG用户坐标轮廓，y向上，没有米制缩放 |
| `outline.nozzleBase`、`nozzleDirection` | 旧解析器气嘴建议，y向上，不代表用户确认的选择 |
| `outline.decalFound`、`bodyAreaPx`、`decalWidthPx`、`decalHeightPx` | 旧主体净面积及结口装饰识别资料 |
| `document.preview.outer`、`holes` | 同一主体及孔翻回x向右、y向下的SVG用户坐标，适合轮廓预览，不是另一次解析 |
| `preview.frame` | `BoardRect`。有效根SVG viewBox优先，否则取旧解析规则识别的填充path变换后范围 |
| `preview.basis` | `.svgViewBox`或`.resolvedDrawingBounds`，可映射到既有导入资料的预览范围来源 |

预览范围未把width/height属性当作坐标换算，也没有修改几何去适配viewBox。归一选择使用`u=(x-frame.minX)/frame.width`和`v=(y-frame.minY)/frame.height`；用户点和方向保存后仍按[资料模型转换合同](../svg-import-foundation-2026-10-01/README.md)处理。方向必须考虑frame宽高，不把归一坐标直接当成SVG等距方向。Reader只给出建议，不能覆盖用户气嘴或颈区域输入。

## 保持的原有语义

主体按填充path的包围盒面积选取，主体path内按环面积选外环，以孔环质心是否在外环内识别孔。变换、展平、环顺序、气嘴建议和面积计算保留原算序。贝塞尔段数先在Double中限制到原有范围，再转Int：对原先安全的非负长度，它与先取整数再夹段数相同，避免极大有限长度转换为Int时崩溃。

现解析规则仍会读取defs/clipPath中的path，不在迁移时过滤它们。回退绘图范围也依据这个既有填充path集合，不能当作完整SVG渲染器计算的可见像素范围。渐变、stroke、ellipse及其它图形不作为轮廓读取，fill继承和完整剪切语义也没有在本阶段实现。七份iceSVG没有viewBox，均采用回退范围。导入预览是已经解析出的主体和孔，不声称复现SVG全部视觉效果。

## 明确拒绝与资源界限

支持M/L/H/V/C/Q/Z的绝对和相对路径，以及translate、scale、rotate变换。不支持的路径命令或变换、缺参数、意外字符、非有限数值、溢出的变换/范围/面积、非正主体净面积和无效viewBox均抛错。XML解析或任何path读取失败会终止整份读取，不能返回此前路径构成的不完整轮廓。相邻命令例如`ZM`不要求空格。

单份输入最多8MiB，最多20万个展平点，XML元素深度最多256。9份冻结输入共37594字节，最大12462字节，最大主体841点；上限留出明显余量，同时避免普通轮廓预览承受无界数据。20万个Double二维点的一个连续数组约3.2MB，实际还会有环数组、y轴翻转结果和XML资料；这只是容量计算，未做性能采样或benchmark，不据此宣称交互成本已验收。后续有真实超限需求时可以重新评估上限，不静默截断输入。

## 基线及测试

迁移前已用原parser实际读取七份iceSVG以及历史twohole/uarm输入，冻结每点Double位模式、环顺序、气嘴、面积及装饰尺寸。9份原SVG及对应快照作为`Tests/BalloonMeshKitTests/Fixtures/SVGOutline`资源，Package仅在MeshKitTests新增Fixtures声明。不是使用生成资产倒推旧解析结果。

`SVGOutlineReaderTests`有15个方法，覆盖9份原结果逐位一致、Data与URL一致、非零viewBox、无viewBox绘图范围、嵌套变换、中心旋转、相对/H/V路径、相邻命令及孔、XML/无主体错误、不支持命令和缺参数、不支持/畸形变换、非有限/溢出、极大有限贝塞尔长度、viewBox错误、字节/点数/深度超限。twohole/uarm在此只验证解析结果，不能外推其生成或物理认证通过。

实际命令、首次编译失败、纠正编译、冻结结果和文件移动见[data证据](../../data/investigations/svg-parser-sharing-2026-10-01/README.md)。当前语法parse通过，不代表上述15项已执行或通过。
