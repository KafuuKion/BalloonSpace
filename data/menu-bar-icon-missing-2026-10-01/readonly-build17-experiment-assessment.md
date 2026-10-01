# 同一正式二进制改build17的身份试验评估

日期：2026-10-01。本文件只评估主线提出的试验，不执行复制、改包、签名、启动或系统写入。当前结论：该试验可以检验「同bundleID下更新版本/再登记与图标呈现有关」这一组合假设，不能凭一次17副本成功或失败，单独证实或排除CFBundleVersion是图标根因。

## Apple来源及适用条件

确切主来源是[Apple Launch Services Programming Guide：Launch Services Concepts](https://developer.apple.com/library/archive/documentation/Carbon/Conceptual/LaunchServicesConcepts/LSCConcepts/LSCConcepts.html)中「Preferred Application for a Document」的第4项第5子项，原文短句为「give preference to the one with the latest version number as identified by CFBundleVersion」。它描述默认文档应用选择：先处理用户显式绑定及按文档特征得到的候选；多个候选再按该历史指南的签名、原生应用和卷位置等条件比较，最后比较同应用多版本的CFBundleVersion。紧随其后的Note明确Apple保留在以后系统版本更改选择条件的权利。非file URL的默认选择也有类似版本比较。

关于按bundleID定位，Apple的[LSFindApplicationForInfo文档](https://developer.apple.com/documentation/coreservices/1449588-lsfindapplicationforinfo)允许按creator、bundleID、名称或其组合查找，并说明匹配多个应用时，按寻找默认打开应用的同样方式选一个。该API已弃用。由此可以查证的是历史定位规则与历史默认候选规则之间有联系；不能扩大为所有当前NSWorkspace接口、macOS26.5.1系统菜单栏允许列表、已有状态项可见性都严格按最高build号决定。

当前[NSWorkspace.urlsForApplications(withBundleIdentifier:)](https://developer.apple.com/documentation/appkit/nsworkspace/urlsforapplications(withbundleidentifier:))只公开返回所有可用URL并按适合启动的程度排序，最合适者在前，没有在这个文档中承诺仅按CFBundleVersion排序。试验应实际记录排序和默认URL，不把历史规则当作macOS26当前排序结果。

## 项目是否要求全局递增

本轮检索CLAUDE.md、docs、packaging和构建脚本，未找到CFBundleVersion跨产品版本全局递增的正式约定。`docs/development-guide.md`2.5要求版本只维护在packaging/Info.plist，旧包保留，出包后记录版本/build/revision；没有写跨版本不得重置build。`docs/handoff/agent-session-2026-09-29-changes.md`明确记录2.0.0阶段CFBundleVersion从16改为1。`packaged-app-identities.json`证实1.2.2为16，2.0.0和2.1.0系列各自使用1至6。因而不能称build6违反现有全局递增合同；可以称它在保持同bundleID的情况下低于较旧版本的build16。

现存Launch Services登记同样显示1.2.2/Dev为version16、2.1.0正式包为version6。此事实已在[只读原始登记](readonly-launchservices-owned-records.txt)与[摘要](readonly-launchservices-owned-summary.json)留档。将实验副本改为17会超过这些已取得的同ID记录，但是否改变当前默认URL或菜单栏允许条目归属仍须实测。

## 试验变量和可解释结果

原build6包不动，副本与原包保持sameID+Name、同一正式Release物理代码及同一图标资源，可以避免把新连接源码或debug崩溃引入比较。按指定副本路径正常open，并确认实际启动PID路径，可以排除「观察的其实是旧版本进程」这一问题。

单次「新路径+build17+正常open」同时改变路径、登记/修改时间及版本；修改Info.plist还需要保持有效签名。现有构建脚本采用adhoc重签，Info.plist受代码签名覆盖，重签通常改变Mach-O签名部分，所以不能仅以整份可执行文件SHA相同作为「同一物理代码」的必要条件，也不能把重签后的整文件摘要变化误当物理源码变化。需保存原二进制与复制前摘要，记录只改Info.plist及签名步骤，并核对可执行代码和资源未替换。若不正确签名而启动失败，那是包有效性实验失败，不能解释图标。Apple说明Info.plist被签名封存，且签名会修改主可执行文件：[TN3126签名哈希](https://developer.apple.com/documentation/technotes/tn3126-inside-code-signing-hashes)、[TN2206签名详解](https://developer.apple.com/library/archive/technotes/tn2206/)。

|观察结果|可支持或排除的内容|仍不能推出|
|---|---|---|
|17副本持续存活且图标出现，原build6此前持续存活时不出现|支持更新身份元数据或新登记会影响呈现；同一正式物理代码和同资源可排除必须修改物理/图标代码才恢复|不能单独归因build17，路径、登记时间、重新签名、系统布局状态仍共同变化|
|17后NSWorkspace默认URL从1.2.2/Dev转到17副本，但图标仍不出现|证明本次候选选择发生变化；削弱「只要最高版本成为默认候选就足以恢复图标」|不能排除另一条菜单栏许可、空间或代理呈现路径，也不能说版本对系统完全无影响|
|17登记存在、正常存活，默认候选未变|表明该观察条件下build17未强制改变所查排序/默认URL|不能排除登记尚未刷新、其它偏好优先或允许列表使用不同规则|
|17副本和build6副本在相同处理后都可见|削弱build数值本身的必要性；支持复制/正常启动/再登记或布局变化的影响|不能确定是哪项恢复，也不能证明原用户场景已稳定修复|
|进程崩溃、IPC不响应、实际PID来自另一包、或包签名无效|这次可见性比较无效，应先解释实验执行失败|不能报告17成功或失败，不能据此评价图标根因|

若希望把「build号」与「新副本/重签/登记」分开，最小对照是先对同一build6正式包制作未经版本提升、但经历相同复制与签名处理的build6对照，再观察build17副本；两者都必须确认单一实际PID和相同显示场景。新路径仍是变量，只有结果与NSWorkspace排序、登记字段和实际可见性一起记录，才有机会缩小原因。该对照是后续设计，不在本只读阶段执行。

正常open可自动改变Launch Services登记和Recent Items。退出App并恢复settings/world文件，不保证撤销登记或恢复默认候选选择。保持不注销任何版本时，最高17副本的记录可能在试验后继续存在；若主线将其移入__deprecated，原路径是否仍被解析、默认URL是否变化也要读回，不能把「已退出」称为系统身份完全恢复。该限制需记在试验结果里，不要求现在修改或重置系统数据。

菜单栏允许开关保持不动有助于避免把许可变化引入比较；同一bundleID也意味着试验并未建立隔离的系统身份。若17成功后系统列表仍只显示1.2.2，这可以直接削弱「必须出现2.x独立条目才能显示」；如果条目名称更新且图标出现，只能建立相关变化，尚不能证明名称更新是因果。

建议验收记录只包含必要字段：正式包BuildInfo和基础摘要、实验改动清单、签名结果、实际PID/启动路径、检查时存活与自身IPC响应、statusItem/image状态、同ID默认和排序URL、用户看到的图标与允许列表名称、退出及本项目设置恢复结果。不记录其他应用条目，不对物理做性能采样，不更改全局允许开关。
