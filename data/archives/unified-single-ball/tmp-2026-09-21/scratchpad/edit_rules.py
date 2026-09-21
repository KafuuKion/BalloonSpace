import io,sys
root='~/Documents/Dev/BalloonSpace/'
def rw(p,f):
    s=open(root+p,encoding='utf-8').read(); t=f(s); assert t!=s,p; open(root+p,'w',encoding='utf-8').write(t)

# CLAUDE.md
anchor='出包文件名带版本号：`build/BalloonSpace-<版本>.app`，版本只改`packaging/Info.plist`一处，旧版本保留供对比，不要覆盖，细则见`docs/development-guide.md`2.5。'
add=anchor+'\n\n版本线命名（需求方2026-09-21定案）：基于初版legacy引擎的产品线为1.x，只做小幅迭代与修正；Astra与Fable正在进行的统一求解重构为2.x，合入产品前不占1.x号段。长时间跑数不得由subagent静默轮询等待：脚本须阶段性写盘，预计超过约30分钟的跑数由agent把命令交需求方在本机bash直接跑，细则见`docs/development-guide.md`2.6与2.7。'
rw('CLAUDE.md',lambda s:s.replace(anchor,add,1))

# development-guide 2.6/2.7
g_anchor='\n## 3. 技术标准\n'
g_add='''
### 2.6 版本线命名（需求方2026-09-21定案）

- 基于初版legacy物理引擎的产品为**1.x**：只做小幅迭代与修正（当前正式包1.2.2 build16）。
- Astra与Fable正在进行的统一位置求解重构为**2.x**：在实验分支推进，未合入产品前不改`packaging/Info.plist`、不占1.x号段，合入产品时版本号跳到2.0。
- 文档、提交信息与状态记录提到重构成果时用「2.x」指代，提到legacy修正用「1.x」，避免把重构的未验收结果记成1.x进展。

### 2.7 长时间跑数的额度纪律（需求方2026-09-21定案，来自U6b事故）

- subagent不得静默轮询等待长跑。每次唤醒都会把它整段无缓存的长上下文冷启动一次：U6b按「每10分钟轮询一次、40小时约4.8万token」估算，实际额度消耗高出数百倍，直接耗尽了周额度。
- 预计单次超过约30分钟的跑数，agent不自己跑着等：把完整命令、参数与产物落点写进README与回报，交需求方在本机bash直接跑，跑完由需求方唤醒下一步。
- 跑数脚本必须阶段性写盘（每段或每N帧追加写结果与拒记），中断时已跑部分不丢。被消息唤醒或被kill时，以已落盘内容为准回报，标明「中断于第几帧」。
- 编排者等待agent时的`scripts/dev/keepalive.sh`是主对话每55分钟一次的缓存保活，与上面禁止的subagent高频轮询不是一回事；估计剩余超过10小时时也停止保活。
'''
rw('docs/development-guide.md',lambda s:s.replace(g_anchor,g_add+g_anchor,1))

# orchestrator doc
o_anchor='**回报与核验**\n'
o_add='''**长时间跑数（需求方2026-09-21定案，见开发指引2.7）**
- subagent不得为等长跑而sleep或轮询：每次唤醒冷启动它整段上下文，U6b每10分钟一次轮询把周额度耗尽。
- 预计超过约30分钟的跑数，agent写清命令、参数与产物落点后交需求方在本机bash跑，不自己等。
- 跑数脚本必须阶段性写盘；被唤醒或kill时按已落盘部分回报并标「中断于第几帧」。

**版本线命名（需求方2026-09-21定案，见开发指引2.6）**
- legacy引擎产品线为1.x，只做小幅迭代与修正；Astra与Fable的统一求解重构为2.x，合入产品前不占1.x号段。

'''
rw('docs/handoff/fable-orchestrator-rehaul-2026-09-19.md',lambda s:s.replace(o_anchor,o_add+o_anchor,1))
print('ok')
