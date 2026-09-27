#!/usr/bin/env python3
"""registry.py <prototype> <regen-status.log> <out.tsv>: red-registry.tsv of this integration, one row per control: new
name, origin track, original name, fault, named gates the control must fail, fault description source, diff regeneration.
Rows R1-R110, RF, RA, RC, RD, RX copy fault, gates and source from phase3-integration-acd-2026-09-24/math/red-registry.tsv
(R23, R59, R73, R94, R110 also take the named gate of the boundary drag branch's run-math.sh); RB1-RB49 take the fault from
the boundary drag README table and the gate from its run-math.sh; RY1-RY12 are the combination faults of this integration (RY11, RY12 of the follow-up branch, gate W73); RX7 takes
the gate W62 of the ACD full red run. NB-I3 of the Newton cap (newton-budget-impl-2026-09-25): R6, R15, R57 and RX7 are
written from tools/manual (their fuzz-0 context no longer matches after 808333c, and R6, R57 and the first group of RX7 are
pure insertions the re-anchoring cannot place), RA13 names NB3 instead of the removed W58, and RN1-RN5 of the design 5.3
are added; the independent review of the implementation (N1-N3) adds RN6-RN10."""
import os, re, sys
proto, status_file, out = sys.argv[1:4]
acd = os.path.join(proto, "phase3-integration-acd-2026-09-24/math/red-registry.tsv")
bfd_dir = os.path.join(proto, "boundary-drag-impl-2026-09-24")
inherited = {}
for line in open(acd).read().split("\n")[1:]:
    if line.strip():
        cols = line.split("\t")
        inherited[cols[0]] = cols
bfd_gates = dict(re.findall(r'(R\d+)\) echo "([^"]*)"', open(os.path.join(bfd_dir, "math/run-math.sh")).read()))
bfd_faults = {}
for line in open(os.path.join(bfd_dir, "README.md")):
    line = line.replace("\\|", "\u0000")
    m = re.match(r"^\|(R1[1-5]\d(?:、R\d+)*)\|([^|]*)\|([^|]*)\|([^|]*)\|", line)
    if not m: continue
    names = m.group(1).split("、")
    faults = [f.strip() for f in m.group(3).split("；")]
    if len(faults) != len(names): faults = [m.group(3).strip()] * len(names)
    for n, f in zip(names, faults): bfd_faults[n] = (("%s（%s）" % (f, m.group(2).strip())).replace("\u0000", "|"), m.group(4).strip())
y_rows = {
    "RY1": ("D_ω系数乘10（k_ω由0.6/s变为6/s）", "W68"),
    "RY2": ("D_ω不进Newton目标（求解不带D_ω，账本仍记）", "W68"),
    "RY3": ("D_ω用最后一次setBoundaryDrag（World构造）时的质量，不用段起点气体更新后的质量", "W69"),
    "RY4": ("D_ω的力臂取相对原点而非x0质量质心（转动阻尼带出净力）", "W69"),
    "RY5": ("账本的BFD与D_ω drag行只记布局中第一只球", "W70"),
    "RY6": ("朝向保持的阻尼耗散不记进handDissipation", "W71"),
    "RY7": ("移除朝向保持时不记开关能量（-E_OH(x0)不进handWork）", "W71"),
    "RY8": ("setHandRotation不刷新已按下的手输入（只影响之后的按下，命令次序有关）", "W72"),
    "RY9": ("World.setBoundaryDrag只校验、不把参数下传到Kernel", "W72"),
    "RY10": ("只有Newton目标里的D_ω用最后一次setBoundaryDrag（World构造）时的质量，账本仍用段起点气体更新后的质量（RY3去掉账本一处）", "W69"),
    "RY11": ("朝向保持不随段起点的气体变质量重定基（z的权重、I_p与k_θ、c_θ、τ_max停在按下时）", "W73"),
    "RY12": ("随气体变质量的重定基不记开关能量（E_OH(x0;新)-E_OH(x0;旧)不进handWork）", "W73"),
}
# Named gates changed after the ACD full red run (P3-INTEG-ACD-RED): RX7 is detected by W62, whose FAIL is followed by a
# World precondition crash in W63, so W66 never runs in the full run.
gate_override = {
    "RX7": ("W62", "集成ACD全量红控中W62先FAIL，随后W63里World的前置条件使进程崩溃，{old}没有运行"),
    "RA13": ("NB3", "W58在Newton上限的NB-I2（d93c820）删去，由NB3取代，NB3继承了W58的滑移预测检查（改写为有摩擦延长outer不超过无摩擦加8）"),
    # P3-H follow-up (phase3-p3h-hold-2026-09-25): the four controls of the Newton cap full red run (FULL-RUN.md).
    "R83": ("W8 W14 W15 W23 W26 W34 W35 W43 W45 W47 W49 W50", "Newton上限全量红控P3-NEWTON-RED中其余登记门都FAIL，随后G7之后进程崩溃，{old}中的W33没有运行；P3-H跟进去掉W33，点名实际检出的门"),
    "R85": ("W8 W14 W15 W23 W34 W43 W45 W46 W47 W49 W50", "Newton上限全量红控P3-NEWTON-RED中其余登记门都FAIL，随后G7之后进程崩溃，{old}中的W33没有运行；P3-H跟进去掉W33，点名实际检出的门"),
    "RA21": ("HD2", "Newton上限（默认上限64）下W61的落地段不再走到舍入下限收敛（全量WorldTests里只有W68两次、HD2一次走到），去掉它W61不变（P3-NEWTON-RED未检出）；HD2那一段不收敛而拆分，P3-H跟进给HD2加了0拆分判据，改点名HD2"),
}
nb_manual = "手工重生（tools/manual/{name}.py；Newton上限NB-I3：808333c给advance、advancePiece加了失败链参数failed，{why}）"
manual = {
    "R6": nb_manual.format(name="R6", why="集成ACD的版本上下文不符打不上，它是纯插入、不能按删去行重锚；插在case .failed(let record)之后，改动行与集成ACD的版本相同"),
    "R57": nb_manual.format(name="R57", why="集成ACD的版本上下文不符打不上，它是纯插入、不能按删去行重锚；插在case .failed(let record)之后，改动行与集成ACD的版本相同"),
    "R15": nb_manual.format(name="R15", why="集成ACD的版本删去的那一行也多了failed: &failed；改动行只比集成ACD的版本多这个参数"),
    "RX7": nb_manual.format(name="RX7", why="集成ACD的版本上下文不符打不上，第一组是纯插入、不能按删去行重锚；改动行与集成ACD的版本相同"),
    "R54": "手工重生（tools/manual/R54.py；N1提取运行期出生共用的makeBody，原阻尼守卫缩进变化，仍移除此守卫）",
    "R72": "手工重生（tools/manual/R72.py；N1提取运行期出生共用的makeBody，原阻尼守卫缩进变化，仍改为<=1.0）",
    "RC24": "手工重生（tools/manual/RC24.py；N2窗口流式重定的账本输入改变了原插入锚点，仍把准入转换推迟到seed之后）",
"RB6": "手工重生（tools/manual/RB6.py按boundary-drag-impl-2026-09-24/math/make-reds.py的R116替换写出；diff -u对这段插入的对齐与来源diff不同，替换相同）",
}
n_rows = {
    "RN1": ("恢复旧规则：outer循环上界回到名义预算B，到B未收敛照常以completed提交", "NB1 NB3"),
    "RN2": ("上限失效：outer循环上界写成outerIterationCap * 8", "NB4"),
    "RN3": ("延长误作用于前B次：上限大于B时前B次outer跳过主收敛判定", "W1 W14 W15 W50"),
    "RN4": ("outerBudgetExhausted不交拆分而直接停轨", "NB1"),
    "RN5": ("段诊断的extendedOuterIterations只计最后一次岛求解", "NB4"),
    "RN6": ("默认上限outerIterationCap改回32（裁决16之前的设计值）", "W23 W72"),
    "RN7": ("outerBudgetExhausted的冻结现场不填exhaustedIsland", "NB6"),
    "RN8": ("段诊断的extendedOuterIterations不计被合并取代（superseded）的岛求解", "NB4"),
    "RN9": ("岛合并时不把被取代的求解标为superseded", "NB4"),
    "RN10": ("exhaustedIsland改回取逐outer诊断字段（诊断关时q为NaN、各球最大修正为空）", "NB6"),
}
n_source = {name: "设计5.3节" for name in ("RN1", "RN2", "RN3", "RN4", "RN5")}
# P3-H follow-up: RN3 was registered with NB2 W50; in the full red run P3-NEWTON-RED W1-W51 and G1-G6 FAIL and the process
# crashes after G7, so NB2 never runs; it names W1 W14 W15 W50 (detected before the crash) instead.
n_source["RN3"] += "；P3-H跟进把预定门由NB2 W50改为W1 W14 W15 W50（全量红控中进程在G7之后崩溃，NB2没有运行）"
n_source.update({name: "独立审查%s" % review for name, review in (("RN6", "N1"), ("RN7", "N3"), ("RN8", "N2"), ("RN9", "N2"), ("RN10", "N3"))})
# P3-H (phase3-p3h-retreat-2026-09-25): the retreat controller in the World, window separation and the separation drive.
# RH5 of the design (crush dwell 0.16 s) is the P3-M red control RR3 of phase3-math-2026-09-23/gas (the controller is unchanged).
h_rows = {
    "RH1": ("挤压、压扁与遮盖返回去掉0.35s最短停留（设计RH1，改P3RetreatController.swift）", "HD1 HD6"),
    "RH2": ("过滤重新成立的球窗对（返回）不经严格合法检查直接加入（设计RH2）", "HD6"),
    "RH3": ("拆分的失败段把全部球送到后层（求解器决定退避，设计RH3）", "H2"),
    "RH4": ("自由缝宽判据默认关闭（freeSpanReleaseFactor=0，1.x默认，设计RH4，改P3RetreatController.swift）", "HD4"),
    "RH6": ("H3把切换后的动能预期写成来自releaseEnergy（不超过|releaseEnergy|），正确实现下变红（设计RH6，改WorldTests.swift）", "HD1"),
    "RH7": ("延迟球窗对的E_sep不进能量（开关仍记账）", "HD5 C16"),
    "RH8": ("遮盖退避也要求挤压达到门限（1.x口径，与Q64相反，改P3RetreatController.swift）", "HD6"),
    "RH9": ("从不生成分离驱动项", "C13 C14"),
    "RH10": ("分离驱动的功不进账本输入", "C15"),
    "RH11": ("分离驱动方向由b指向a（把两球推向一起）", "C13 C14 C15"),
    "RH12": ("移动窗口经延迟对E_sep做的功不进外部功率", "C16"),
    "RH13": ("控制器直接改已提交层级（不等下一段起点的命令，段失败也已改层）", "H2"),
    "RH14": ("控制器帧在帧首即提交（不随首段提交）", "H2 HD1"),
    "RH15": ("插入窗口开启的E_sep不记账", "HD5 C16"),
    "RH16": ("分离驱动上限不含重量（F_d只取F_sep）", "C15"),
    "RH17": ("分离驱动不看预测进度，总以上限推", "C15"),
    "RH18": ("重算控制器帧前不撤回上一次未提交帧写进pendingLayers的层级命令（独立审查H1）", "H2"),
    "RH19": ("窗口对deferred→excluded（遮盖退避、换层）不记separationRelease=-E_sep(x0)（独立审查H2）", "HD6"),
    "RH20": ("自由参考形不按restFrameRotation旋转到当前朝向（只平移，独立审查H4）", "HF1"),
    "RH21": ("自由参考形的restFrameRotation角度取反（独立审查H4）", "HF1"),
    "RH22": ("窗口对admitted→excluded（挤压退避）不记releaseEnergy=-E_AW(x0)，转换仍带switchedEnergy（独立审查H3）", "HD1"),
}
# P3-H follow-up (phase3-p3h-hold-2026-09-25): the rigid-mode hold after a retreat (Q77).
hold_rows = {
    "RH23": ("刚体模态保持从不生成保持项（保持状态照常开始与提交）", "HD7"),
    "RH24": ("保持的耗散行不进ledgerDissipation", "HD7"),
    "RH25": ("保持的耗散行记成势差E_hold(x1)-E_hold(x0)而非grad E_hold(x1)·(x1-x0)（目标近零时少记一半）", "HD7"),
    "RH26": ("保持的目标取零刚体速度而非退避时刻的刚体速度", "HD7"),
    "RH27": ("保持的转动行不进Newton系统（能量仍在）", "HD7"),
    "RH28": ("保持的权重不淡出（窗口内恒为1，窗口末跳到0）", "HD7"),
    "RH29": ("遮盖退避不开始保持（只有挤压与压扁）", "HD7"),
    "RH30": ("保持窗口T缩短到0.3s（k与淡出不变；disc的HD7仍通过，round在淡出后被弹起，独立审查F1）", "HD8"),
    "RH31": ("保持取k=2000/s、T=0.3s（独立审查F1的变异；HD1至HD7仍绿，round被弹起）", "HD8"),
    "RH32": ("压扁退避不开始保持（只有挤压与遮盖，独立审查F4）", "HD7"),
    "RH33": ("保持的平移行用均匀份额1/N而非m_i/M（非均匀质量时与形变模态耦合，独立审查F5）", "HD7"),
    "RH34": ("触地球的保持目标保留V*指向地面的分量（窗口仍在下降时把球压向地面，独立审查F3）", "HD7"),
    "RH35": ("移除Q78/F2标定的相对目标速度死区，round恢复到95%高度重新变慢", "HD8"),
}
# P3-E1 (phase3-p3e1-medium-2026-09-26): environment medium, per-particle masses, variable mass and species.
medium_rows = {
    "RE1": ("附加质量Ca·rho·v_i计入重量m_w,i（设计E.4的RE1）", "E2"),
    "RE3": ("阻力C不随rho_env缩放（水中仍为空气值，设计E.4的RE3）", "E4"),
    "RE5": ("增质量时保持速度（两条质量路径，设计E.4的RE5）", "E5"),
    "RE7": ("忽略kappa_knot（乳胶按普通面积份额，结口三角仍计数）", "E3"),
    "RE8": ("逐粒子惯性目标用球级比值W/M而非m_w,i/m_i（没有结口乳胶的力矩）", "E3"),
    "RE9": ("mediumChangeWork不计入该段gasInputWork（介质记录里仍有）", "EM1"),
    "RE10": ("变质量时退避保持的目标(V*, w*)不更新", "EM2"),
    "RE11": ("环境通道的过渡用原始设置值而非max(0.5s, 设置)（Q20、Q21）", "EM3"),
    "RE12": ("setGas接受液体水内容物（按其摩尔质量当作气体，Q77）", "EM3"),
    "RE13": ("p_env(t1)的充盈映射不提交进气室（下一段读旧气压的映射）", "EM3"),
    "RE14": ("环境通道开启时惯性目标仍用step的gravity参数而非g(t1)", "E4"),
    "RE15": ("逐粒子增质量耗散只记正确值的一半，速度更新仍守恒", "E5"),
    "RE16": ("在水环境登记时把当时水密度误当成Kernel空气阻力系数的参考密度", "E4"),
}
p3f_rows = {
    "RS1": ("冻结混合权在s=0硬切换，丧失连续性", "S1"),
    "RS2": ("冻结材料度量继续使用fill参考态，而非命令到达时的形态快照", "S3b"),
    "RS3": ("s=100保留1.x的k_r=0.01，而非零张力", "S4"),
    "RS4": ("等斜坡越过s_f后才拍快照，同时按s(t)实时增大k_r", "S3a"),
}
p3d3_rows = {
    "RD41": ("推力方向倒转", "GSD4s"),
    "RD42": ("推力只给气嘴唇粒子", "GSD4s"),
    "RD43": ("喷流跨层作用", "GSD5s"),
    "RD44": ("开口流出不扣气量", "GSD4s"),
    "RD45": ("喷流场置零", "GSD5s"),
    "RD46": ("喷流输入功不进账本", "GSD4s"),
    "RD47": ("去掉喷流动量上限", "GSD5ms"),
    "RD48": ("相对气流输入功符号倒转", "GSD5ls"),
}
p3h_manual = "手工重生（tools/manual/{name}.py；P3-H把ledgerInput的第一行改成let input = ...，集成ACD的版本上下文与删去行都不符，改动行只比集成ACD的版本多let input = 前缀，故障相同）"
for name in ("RX4", "RX8", "RX11", "RX12", "RX13", "RX14"):
    manual[name] = p3h_manual.format(name=name)
manual["RD31"] = "手工重生（tools/manual/RD31.py；P3-E1把惯性目标移进World.inertialTarget，集成ACD的删去行已不存在，改动行改在其均匀路径的return上，故障相同）"
manual["R33"] = "手工重生（tools/manual/R33.py；P3-E1把惯性目标移进World.inertialTarget，集成ACD的删去行已不存在，改动行改在其均匀路径的return上，故障相同）"
for name in ("RA17", "RD28", "RD32", "RD34", "RD38", "RX6", "RX10"):
    manual[name] = "手工重生（tools/manual/%s.py；P3-F与P3-E1合批后原补丁锚点变化，保留原故障语义）" % name
for name in ("R22", "R23", "RB5", "RB8", "RB11", "RB16", "RB17", "RB18", "RB34", "RB42", "RB47"):
    manual[name] = "手工重生（tools/manual/%s.py；P3-D3气流相对位移及账本改写了原补丁锚点，保留原故障语义）" % name
status = {l.split("|")[0]: l.strip().split("|") for l in open(status_file) if l.strip()}
lines = ["新编号\t原轨\t原编号\t故障\t预定变红的门\t故障描述来源\tdiff重生"]
for name, st in status.items():
    _, origin, orig, mode, source = st[:5]
    sources = source.split(",")
    def origin_of(path):
        return "BFD分支" if path.startswith("boundary-drag-impl") else "集成ACD"
    if mode == "ok":
        how = "上下文匹配（%s）" % "、".join("%s的%s" % (origin_of(s), os.path.basename(s)) for s in sources)
    elif mode == "reanchored":
        how = "按改动行重锚（上下文变化，改动行与%s的%s相同）" % (origin_of(sources[0]), os.path.basename(sources[0]))
    elif name in manual:
        how = manual[name]
    else:
        raise SystemExit("unhandled control %s: %s" % (name, source))
    if name in inherited:
        cols = inherited[name]
        gates = cols[4].split()
        if name in ("R23", "R59", "R73", "R94", "R110"):
            for g in bfd_gates[name].split():
                if g not in gates: gates.append(g)
            how += ("；集成ACD的版本在合并后的源码上下文不符打不上，" + ("其改动行少了BFD分支给HandInputs加的rotation参数，故障相同"
                    if name == "R94" else "其改动行与BFD分支的版本相同"))
        if name in gate_override:
            new, why = gate_override[name]
            gates = new.split()
            how += "；预定门由集成ACD登记的%s改为%s（%s）" % (cols[4], new, why.format(old=cols[4]))
        lines.append("\t".join([name, cols[1], cols[2], cols[3], " ".join(gates), cols[5], how]))
    else:
        fault, gate = bfd_faults[orig]
        assert bfd_gates[orig] == gate, (orig, bfd_gates[orig], gate)
        lines.append("\t".join([name, "BFD", orig, fault, bfd_gates[orig], "boundary-drag-impl-2026-09-24/README.md", how]))
for name, (fault, gate) in y_rows.items():
    lines.append("\t".join([name, "集成BFD", "-", fault, gate, "本README", "新增"]))
for name, (fault, gate) in n_rows.items():
    lines.append("\t".join([name, "Newton上限", "-", fault, gate, "newton-budget-impl-2026-09-25/README.md",
                             "新增（tools/manual/%s.py，%s）" % (name, n_source[name])]))
for name, (fault, gate) in h_rows.items():
    lines.append("\t".join([name, "P3-H", "-", fault, gate, "phase3-p3h-retreat-2026-09-25/README.md", "新增（tools/manual/%s.py）" % name]))
for name, (fault, gate) in hold_rows.items():
    source = "phase3-p3h-f2-deadzone-2026-09-26/README.md" if name == "RH35" else "phase3-p3h-hold-2026-09-25/README.md"
    lines.append("\t".join([name, "P3-H跟进", "-", fault, gate, source, "新增（tools/manual/%s.py）" % name]))
for name, (fault, gate) in medium_rows.items():
    lines.append("\t".join([name, "P3-E1", "-", fault, gate, "phase3-p3e1-medium-2026-09-26/README.md", "新增（tools/manual/%s.py）" % name]))
for name, (fault, gate) in p3f_rows.items():
    lines.append("\t".join([name, "P3-F", "-", fault, gate, "phase3-p3f-softness-2026-09-26/README.md", "新增（tools/manual/%s.py）" % name]))
for name, (fault, gate) in p3d3_rows.items():
    lines.append("\t".join([name, "P3-D3", "-", fault, gate, "phase3-p3d3-2026-09-26/README.md", "新增（phase3-p3d3-2026-09-26/math/red/%s.py）" % name]))
n3_rows = {
    "RZ1": ("任意方向墙面虽计算接触但不进Newton组装", "N3c"),
    "RZ2": ("connected模式保留屏间缝墙，hard模式反而开边", "N3b"),
    "RZ3": ("屏幕墙移除时的接触势释放不进段账本", "N3d"),
    "RZ4": ("删除一只球后仍将其墙面释放势记入幸存球的下一段", "N3f"),
}
for name, (fault, gate) in n3_rows.items():
    lines.append("\t".join([name, "N3显示器边界", "-", fault, gate, "phase3-n3-half-plane-2026-09-26/README.md", "新增（tools/manual/%s.py）" % name]))
q77_retired = {
    "RD26": "2.0.0不提供水内容物，非零液体体积的充盈映射不在产品范围",
    "RD27": "2.0.0不提供水内容物，非零液体体积的气量目标不在产品范围",
    "RD28": "2.0.0不提供水内容物，液体质量项不在产品范围",
    "RD29": "无液体时standardGasGoal等于standardMoles，故障仅在非零液体体积下可见",
    "RD37": "无液体时standardGasGoal等于standardMoles，故障仅在非零液体体积下可见",
}
for index, line in enumerate(lines):
    name = line.split("\t", 1)[0]
    if name in q77_retired:
        lines[index] = line + "；【退役Q77】" + q77_retired[name]
open(out, "w").write("\n".join(lines) + "\n")
