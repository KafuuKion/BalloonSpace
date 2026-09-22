# 接触距离与法向精度修正

日期：2026-09-22

任务标识：`contact-distance-precision-2026-09-22`

状态：实际notes冻结几何的独立50位Decimal红绿通过，正式data原型Kernel已修正内投影点到边距离与法向表示；既有46项与新增1项回归共47/47通过。没有运行notes动态协议，没有修改`Sources`、接触能量、二阶近似、CCD、参数、终止条件或outer预算。

## 公式变化

对`e=edge1-edge0`、`r=vertex-edge0`，先算未夹取投影参数`t=dot(r,e)/dot(e,e)`。当`0<t<1`时，距离改为`abs(cross(e,r))/length(e)`，法向改为`sign(cross(e,r))*(-e.y,e.x)/length(e)`；顶点、edge0和edge1的梯度仍分别为`n`、`-(1-t)*n`和`-t*n`。当`t<=0`或`t>=1`时，分别直接用`vertex-edge0`或`vertex-edge1`计算点点距离和法向。零长度边与零距离继续返回nil。

这修正的是同一点到线段距离的Double表示。旧实现先在约0.3m的世界坐标中构造closest，再用约`1e-12m`至`1e-11m`的`vertex-closest`归一化；实际冻结状态中，这会把相减产生的切向舍入分量放大，使normal不再垂直edge。

## 独立Decimal红绿

`fixtures.json`保存frame265 outer0、frame265 outer1和frame384 outer0的真实edge11-12、vertex34与未缩步方向。`check.py`把每个原binary64值精确转为50位Decimal，通过有向cross解析式计算方向导数。它不调用Kernel。

旧投影残差法实际运行3/3红：

|样本|旧`normal·unitEdge`|旧`J·delta`(m)|Decimal参考(m)|
|---|---:|---:|---:|
|frame265 outer0|3.079503e-5|8.147669e-13|2.463893e-7|
|frame265 outer1|-1.193038e-6|1.545510e-11|-9.524259e-9|
|frame384 outer0|-3.065117e-7|1.582514e-11|-2.435483e-9|

新cross距离与有向垂直法向实际运行3/3绿：`normal·unitEdge`均为0，方向导数分别为`2.4638925625415295e-7m`、`-9.524258749726844e-9m`和`-2.435482718927615e-9m`，与Decimal参考的绝对误差均小于`1e-15m`。因此原因核对没有否定修正。

复现命令：

```bash
python3 data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-distance-precision/check.py --mode old --output /tmp/old.json
python3 data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-distance-precision/check.py --mode new --output /tmp/new.json
```

第1条预期退出1，第2条预期退出0。原始结果为`old-results.json`、`new-results.json`、`old-run.log`和`new-run.log`。

## 正式回归

在`KernelTests.swift`增加一个真实frame384冻结几何回归，检查内投影、单位法向、法向正交、cross距离、Decimal方向导数，并检查外投影继续走直接点点差。用新增测试编译旧Kernel，结果为46/47，唯一红项是「self-contact near-zero interior gradient」：旧normal的`normal·unitEdge=-3.0651169716233717e-7`。用修正Kernel运行结果为47/47。

编译运行命令：

```bash
swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-contact-distance-new-cache data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-contact-distance-new-tests
/private/tmp/balloon-v2-contact-distance-new-tests
```

`formal-old-run.log`和`formal-new-run.log`保留完整逐项输出。旧Kernel来源为本修正前提交`0582863a686c628f2efb30c5bda1e600f0c413eb`。

## 边界与接续

本提交只恢复同一几何距离、gradient与CCD之间的一致性。它没有验证notes跟随或释放恢复，也没有证明现有Gauss-Newton二阶近似足够。真实12帧、384帧、round与treble协议由独立probe在本提交后运行；若仍出现极小步，应保存首次问题状态，再独立评价已冻结诊断中的距离几何曲率项。
