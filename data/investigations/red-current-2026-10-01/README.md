# 当前生产源码数学red前检

本轮按只读方式创建了隔离生产源码freeze并执行patch dry-run。前检本身没有编译、运行测试或red控制，没有修改源码、canonical behavior-prototype或canonical registry。数据和结果由本目录脚本生成。

## 当前结果

`red-patch-preflight-after-reanchor-20261001.json/.tsv`记录当前隔离登记副本状态：8/8生产数学镜像SHA已核；registry有341条active记录，337条具有diff并全部可在当前production freeze上dry-run，RZ1-RZ4缺diff。首次运行旧diff时，334条可落地、R27/R78/R83三条旧hunk失败；随后生成的after-reanchor运行结果覆盖了首次原始summary/TSV，因此首次summary/TSV已不存在。首次失败的完整旧补丁保留在[red-patch-preflight-failures.md](red-patch-preflight-failures.md)，新一次重算文件[red-patch-preflight-before-reanchor-reconstructed-20261001.json/.tsv](red-patch-preflight-before-reanchor-reconstructed-20261001.json)明确标为复算，不冒充首次输出。当前三条重锚语义及代码落点见[red-patch-reanchor-notes.md](red-patch-reanchor-notes.md)。dry-run成功只证明补丁可落地，不证明数学red能命中。

freeze位置为`data/investigations/red-current-2026-10-01/behavior-prototype`，符合red runner对`prototype.parents[3]`求仓库根目录的规则。`freeze-manifest.json`记录13个源SHA、来源、隔离registry及diff SHA、fixture解析和未冻结历史fixture的引用列表。13个源由production镜像8个、历史测试harness5个组成；其中包含P3RetreatController.swift。其余历史目录以reference symlink提供给WorldTests读取，未复制全量prototype历史日志/二进制。隔离registry只保留red-registry.tsv与red-*.diff。初始复制过程中多带入的registry辅助文件已完整移到项目`__deprecated/red-current-2026-10-01/copied-registry-extras/`留存。WorldTests的`#filePath`在runner变异目录中重定位，fixture从对应prototype路径读取；mesh资源由runner在每个变异目录内链接到仓库`Resources`。本次dry-run不执行测试，也不读取这些fixture。

## 下一轮完整数学red命令

以下命令会编译并运行变异控制，预计选择337条有diff控制。按现有预算和错峰规则运行，并使用一个全新输出目录。它只读取freeze与隔离registry，不更改canonical prototype或registry：

```bash
python3 data/investigations/red-current-2026-10-01/math/red_runner_current.py --mode fast --prototype data/investigations/red-current-2026-10-01/behavior-prototype-adapted --registry data/investigations/red-current-2026-10-01/behavior-prototype-adapted/phase3-integration-bfd-2026-09-24/math --output build/red-current-2026-10-01-full-adapted --evidence data/investigations/red-current-2026-10-01/full-adapted --base-from build/red-current-2026-10-01-adapted-base --jobs 9 --build-jobs 4
```

`--mode fast --base-from`仅在HEAD及13源SHA一致时复用pilot完整基线对象，再为每个控制编译变异源、链接并运行其登记门；不是patch预检。`--jobs 9`与`--build-jobs 4`沿用用户已授权的并发上限。R27、R78、R83已在隔离registry重锚并通过patch-only dry-run；三项pilot命中已验证，全量数学red仍待执行。不要对历史336/337合并结果覆盖或续跑。

## 可复核源

脚本：[prepare-current-red-preflight.py](prepare-current-red-preflight.py)。原始输入为仓库`Sources/BalloonWorld2`八个源码文件、历史red runner与测试harness源码、历史registry及其diff。生产与freeze的逐项SHA在[freeze-manifest.json](freeze-manifest.json)。

## 当前执行记录

2026-10-01，当前HEAD`ef259ec`。首次pilot基线编译失败，原因是历史runner把当前SwiftPM允许的`dpotrf_`、`dpotrs_`两项macOS13.3弃用警告提升为error；原始日志保留于`first-pilot-build-failure`，不计为物理门失败。独立`math/red_runner_current.py`仅取消该全局警告提升，并在每次成功编译后扫描所有warning，只有这两项既有弃用允许，其它warning返回失败。变更和SHA见`driver-compatibility.json`及diff，canonical runner未改。

兼容pilot选择R19、R27、R78、R83、R86、RA21、RB9、RB35、RB49，4路编译、9路运行、总进程上限9，基线构建101.468s，总墙钟186.915s，9/9登记门命中，exit0。原始metadata、逐项日志与summary在`pilot-compat`。随后由完全未修改的13个基线对象链接独立binary，W8、HD2共2/2通过；原始日志在`baseline-pilot`。全量控制的命中仍需对应未修改基线先通过。旧RA21未命中证据保留，当前它使HD2出现2拆分；R83仍是Jacobian条目表示次序故障，不是x/y分量错配。

## 旧harness适用性修正与全量运行

原142门用9路独立进程完成，140通过、W50与GS6失败、25.112331s、所有输入SHA未漂移，见`baseline-all-original`。W50的5个旧锚(assembly、两localCells solve、pattern、CCD)仍相同，只6个shared solve及trajectory/final-state锚因合法数值路径变化重锚；独立W8等数学门保留，不能靠新hash自证。GS6旧拒绝的是甜甜圈而不是Notes：Q63和提交`0e9a377`已将六材料扇区接成共享气体单元，原拒绝断言与生产合同冲突。新门对生产及Q67资产验证6region/2loop共享响应，并以只改shape的内存JSON负控精确验证一般六腔仍拒绝。原门、原失败日志、v1/v2建议文本均保留，真正可应用的v3 diff另存。

`prepare-adapted-harness.py`创建`behavior-prototype-adapted`新副本，原freeze不变，生产8源不变；只有WorldTests.swift发生上述有说明的变化。新harness所有337补丁dry-run通过。`build-adapted-baseline.py`全13源新编译102.550366s、链接0.298214s、未漂移；完整命令、对象/源码SHA与log在`adapted-base`。新142门全部严格单门通过、27.080455s、未漂移，见`baseline-all-adapted`；portable W50额外通过，见`baseline-w50-portable-adapted`。

当前全337项使用适配后的独立harness与新基线对象，实际命令保存在`full-run-command.json`和`full-adapted-command.log`，输出`build/red-current-2026-10-01-full-adapted`，原始日志复制到`full-adapted`。运行期间没有更改canonical registry、原freeze、生产、阈值或Git HEAD，没有并发App、性能测量或另一套Swift构建。

## 全量终点与独立复算

全量运行已于2026-09-30T18:33:16.655030UTC结束，exit0。开始时间17:47:01.636260UTC，总墙钟2774.956s；4路变异编译、9路测试运行、总进程上限9。337/337所选控制有效命中，没有编译错误、无结果、未命中或输入漂移。4条活动但缺少diff的RZ1-RZ4未执行，5条退役控制也未纳入，不把它们计为通过。

原始终点见[full-adapted/run-summary.json](full-adapted/run-summary.json)及[metadata.json](full-adapted/metadata.json)。[recompute-full-result.py](recompute-full-result.py)另从全部337条progress和原始单门日志核验：每条命中均有唯一`FAIL`对应其登记门、唯一`RESULT passed=0 failed=1 total=1`、无`PASS`，且该门在此前142项未变异基线中通过。13份编译源码、registry及337份diff SHA均与终点metadata相等，8份生产数学镜像与本次freeze逐字节相等。完整复算为[full-result-recomputed.json](full-result-recomputed.json)，所有检查通过。子测试的单独exit code没有被原runner逐项留档，故本次不凭空补写它们；单门主入口在失败后退出1的源码保留于freeze。

该结果支持本次生产数学源码和隔离登记的故障检出，不替代App接线、用户手感、实际呈现率或60fps验收。旧337项结果、旧RA21未命中以及旧harness失效证据均保留。
