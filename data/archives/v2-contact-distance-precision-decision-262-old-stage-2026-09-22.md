# 决策262旧阶段记录

以下内容从`docs/development-guide.md`§4.1原样移出，保留其待实测阶段口径。

262. **2.x近零gap距离梯度精度诊断（2026-09-22，待实测候选）。** 唯一一次同协议插桩重放完成384帧。关键f265/f384的未缩步Newton方向约14.55mm、materialScale=1，均为completed而非converged，未触发小步终止；CCD真实命中vertex34×edge11-12，随后line search再缩小。50位Decimal按原binary64精确转换核对发现，投影残差normal·unitEdge分别为3.079503e-5、-1.193038e-6、-3.065117e-7，不垂直于边；Kernel现行`J·delta`在后两处报告张开，而cross解析导数为-9.524259e-9和-2.435483e-9m，实际闭合。CCD二次根与解析根一致。此前不能再称「精确下降方向已证实」，也不能把停滞单独归因于曲率：point-edge normal/gradient精度缺陷与Gauss-Newton省略距离几何曲率并存，尚未因果分离。最小候选只在内投影改为`abs(cross(e,r))/length(e)`和垂直单位normal，端点仍用直接点点差；能量、参数、PSD二阶近似、CCD、终止条件和预算不变。Kernel正在实施，尚无新数学或动态结果，不能写成修复或notes通过。证据见`data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-recovery-diagnosis/`和`docs/handoff/v2-contact-distance-precision-2026-09-22.md`；未改`Sources`或测试，1.2.2build16未改，未出包。
