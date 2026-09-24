#!/usr/bin/env python3
"""Builds math/red-registry.tsv of the integration: new name, origin track, original name, fault (from the origin README
tables), named gates the red control must fail, regeneration of its diff."""
import os, re, subprocess, sys
proto, status_file, out = sys.argv[1:4]
def readme_rows(path, pattern=r"^\|(R[A-Z]?\d+)[^|]*\|([^|]*)\|([^|]*)\|"):
    rows = {}
    for line in open(os.path.join(proto, path)):
        m = re.match(pattern, line)
        if m: rows.setdefault(m.group(1), (m.group(2).strip(), m.group(3).strip()))
    return rows
desc = {}
for path, rng in [("world-contact-2026-09-23/README.md", range(1, 26)), ("world-contact-phase2-2026-09-23/README.md", range(26, 54)),
                  ("phase3-p3-0-2026-09-24/README.md", range(54, 75)), ("perf-opt-2026-09-24/README.md", range(75, 92)),
                  ("phase3-p3b-grab-2026-09-24/README.md", range(92, 111))]:
    rows = readme_rows(path)
    for i in rng: desc["R%d" % i] = (rows["R%d" % i][0], path)
a_rows = readme_rows("phase3-p3a-friction-2026-09-24/README.md", r"^\|(R[FA]\d+)\|([^|]*)\|([^|]*)\|")
c_rows = readme_rows("phase3-p3c1-layers-2026-09-24/README.md")
d_rows = readme_rows("phase3-p3d1-gas-2026-09-24/README.md")
def expected_from_script(path):
    text = open(os.path.join(proto, path)).read()
    return {k: v.split() for k, v in re.findall(r'(R\d+)\) echo "([^"]*)"', text)}
b_expected = expected_from_script("phase3-p3b-grab-2026-09-24/math/run-math.sh")
c_expected = expected_from_script("phase3-p3c1-layers-2026-09-24/math/run-math.sh")
d_expected = expected_from_script("phase3-p3d1-gas-2026-09-24/math/run-math.sh")
def fails(log):
    return {l.split(":")[0][5:].split(" ")[0] for l in log.split("\n") if l.startswith("FAIL ")}
def git_show(ref, path):
    return subprocess.run(["git", "-C", proto, "show", "%s:./%s" % (ref, path)], capture_output=True, text=True).stdout
status = {l.split("|")[0]: l.strip().split("|") for l in open(status_file) if l.strip()}
x_rows = {
    "RX1": ("摩擦帧的球对循环去掉加入判断（排除与延迟的球对也建跨球帧）", "W62"),
    "RX2": ("摩擦帧的地面循环去掉地面对的加入判断（移除中的球仍建地面帧）", "W62"),
    "RX3": ("摩擦帧的球对判断由「已加入」改为「过滤成立」（延迟的球对也建跨球帧）", "W63"),
    "RX4": ("统一账本的输入行漏掉frictionInputWork", "W64"),
    "RX5": ("统一账本的耗散行漏掉handDissipation", "W64"),
    "RX6": ("变质量更新从段起点移到求解之后（段终点）", "W65"),
    "RX7": ("摩擦帧在段起点层级转换之前构造", "W66"),
    "RX8": ("统一账本的输入行漏掉separationAdmission", "W67"),
    "RX9": ("统一账本的耗散行漏掉massAccretionLoss", "W67"),
    "RX10": ("统一账本的输入行漏掉massOutflowKinetic", "W67"),
    "RX11": ("统一账本的输入行漏掉admissionEnergy", "W67"),
    "RX12": ("统一账本的输入行漏掉releaseEnergy", "W67"),
    "RX13": ("统一账本的输入行漏掉externalWork", "W67"),
    "RX14": ("统一账本的输入行漏掉resampleEnergy", "W67"),
    "RX15": ("摩擦帧的窗与折线循环也为排除的球与窗对建帧（窗在另一层级时仍有窗摩擦）", "W62"),
    "RX16": ("有对的转换的段不记frictionDissipation", "W67"),
    "RX17": ("统一账本的耗散行漏掉dragDissipation", "W67"),
}
lines = ["新编号\t原轨\t原编号\t故障\t预定变红的门\t故障描述来源\tdiff重生"]
for name, st in status.items():
    _, origin, orig, mode, source = st[:5]
    if origin == "P3-B":
        i = int(orig[1:])
        if i <= 91:
            b = fails(open(os.path.join(proto, "phase3-p3b-grab-2026-09-24/math/red-%s.log" % orig)).read())
            a = fails(git_show("claude/v2-p3a-2026-09-24", "phase3-p3a-friction-2026-09-24/math/red-%s.log" % orig))
            gates = sorted(a & b, key=lambda g: (re.sub(r"\d.*", "", g), int(re.sub(r"\D", "", g) or 0)))
        else:
            gates = b_expected[orig]
        fault, where = desc[orig]
    elif origin == "P3-A":
        fault, gate_text = a_rows[orig]
        gates = [g for g in re.split(r"[、，,\s]+", gate_text) if re.match(r"^W\d+$", g)]
        where = "phase3-p3a-friction-2026-09-24/README.md"
    elif origin == "P3-C1":
        fault, where, gates = c_rows[orig][0], "phase3-p3c1-layers-2026-09-24/README.md", c_expected[orig]
    else:
        fault, where, gates = d_rows[orig][0], "phase3-p3d1-gas-2026-09-24/README.md", d_expected[orig]
    manual = {"RA16": "手工重锚：改动行在集成后多了加入判断，故障不变（b > a）",
              "RC24": "手工重锚：两行转换移到seed之后、摩擦帧之前（插入组没有删除行可定位）"}
    if mode == "ok": how = "上下文匹配（%d个来源版本给出同一diff）" % len(source.split(","))
    elif mode == "reanchored": how = "按改动行重锚（上下文变化，改动行与%s相同）" % source.split("/")[0]
    else: how = manual[name]
    lines.append("\t".join([name, origin, orig, fault, " ".join(gates), where, how]))
for name, (fault, gate) in x_rows.items():
    lines.append("\t".join([name, "集成", "-", fault, gate, "本README", "新增"]))
open(out, "w").write("\n".join(lines) + "\n")
