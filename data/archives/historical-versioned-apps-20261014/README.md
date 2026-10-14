# 17个历史签名App完整冷保存

2026-10-14完成。17个独立版本对照包的全部编译正文、资源、Info.plist、BuildInfo和原签名已完整保存。这里保留真实版本/构建/revision/CDHash身份；未知精确compiler/profile，不声称可逐字节重编，也不产生新的产品发布或验收。

`historical-versioned-apps.tar.xz` 为单worker `xz -9 -T1`，14,019,520 B，SHA-256 `20d2bb59925651df42502ca4963365f3f6ec7c1daed6daa7745da18d5731dd87`。完整360成员清单在 `archive-member-manifest.json`；源357项元数据/255文件/272,363,648 B在 `source-manifest.json`，后者同时作为冷成员 `control/source-manifest.json` 内嵌。审阅原件也作为control成员保留。签名正文与163个provenance xattr按不透明字节保存，不解码其值。

实际只用该冷包恢复全树，全部正文SHA、类型、mode/UID/GID、纳秒mtime/atime/birthtime、flags、ACL/xattrs均匹配，每个文件具有独立private inode；17个真实恢复App均通过 `codesign --verify --deep --strict` 且CDHash等于原件。ctime、device/inode和分配块为原始取证身份，不能在新inode重建。atime在每项应用后立即核验；之后读者的atime变化属于易变字段。原件在最新进程/lsof/源CAS通过后仅同卷rename，顶层目录ctime改变有单独记录。

原件和成功恢复测试树已移到唯一 `__deprecated/historical-versioned-apps-20261014/{source,restoration}/`。那里不提供恢复保证；所有有用正文、metadata与恢复recipe均已在本目录保存。移动释放0块，实际删除及最终空间账目由root协调者另记。原路径由协调者最终迁移台账映射到本包 `payload/<原路径>`。历史冻结记录不改写。

五个raw包仍保护：1.2.2 build16、2.1.0 build22、2.1.0 build21、Dev和uncommitted legacy candidate。其全部审阅文件SHA、mode/UID/GID/nsmtime和严格签名均与原audit匹配。早期「旧包原位保留」在此次17个完整冷保存范围由当前用户全部可释放资料审阅及root精确分工覆盖；五个明确保护包继续原位保留。

## 离屏恢复

在项目根运行以下模板，替换`NEW`为新且不存在的名称。destination和proof均不得存在；绝不覆盖当前build、启动App、渲染UI或安装/激活。保持至少10 GiB余量加272,363,648 B恢复预算。当前macOS用户须有保存UID/GID/flags/ACL/xattrs的能力；能力或正文不匹配直接阻断，不归一化源metadata。

```bash
python3 data/archives/historical-versioned-apps-20261014/recipes/restore_apps.py --archive data/archives/historical-versioned-apps-20261014/historical-versioned-apps.tar.xz --destination data/investigations/historical-app-restoration-NEW --archive-sha256 20d2bb59925651df42502ca4963365f3f6ec7c1daed6daa7745da18d5731dd87 --members data/archives/historical-versioned-apps-20261014/archive-member-manifest.json --proof data/investigations/storage-consolidation-20261014/report/historical-app-cold-preservation/future-restoration-NEW.json
```

[验证回执](verification.json)、[执行和退役证据](../../investigations/storage-consolidation-20261014/report/historical-app-cold-preservation/README.md)、[metadata recipe来源](recipe-provenance.json)提供详细核验与恢复身份。此包保全只证明本地可恢复，不声称已上传或有异地备份。

## 版本对照索引

| 原包/冷包payload成员根 | version / build | BuildInfo revision | 原CDHash |
|---|---|---|---|
| `build/BalloonSpace-1.2.1.app` | 1.2.1 / 15 | `81525ad` | `a5951b69d1d2703d445bb03b7805bf52dbdc9f40` |
| `build/BalloonSpace-2.0.0-build1.app` | 2.0.0 / 1 | `7385653` | `09ca83c2bf0729a2c78b4afe77443927075490d1` |
| `build/BalloonSpace-2.0.0-build2.app` | 2.0.0 / 2 | `e23b6e9` | `35cf41c4ee8012e61a0605d7c039c800826b5b8f` |
| `build/BalloonSpace-2.0.0-build3.app` | 2.0.0 / 3 | `955608d` | `167a212c8a7a8fa102c2cb6d5b27fe07cd46d063` |
| `build/BalloonSpace-2.0.0-build4.app` | 2.0.0 / 4 | `de011ac` | `37f710296e20d703da6e7667daba445a096e1fd5` |
| `build/BalloonSpace-2.0.0-build5.app` | 2.0.0 / 5 | `1046f02` | `29e5aad781c008da27a3bb5aff206cff79179936` |
| `build/BalloonSpace-2.0.0.app` | 2.0.0 / 6 | `692e786` | `56c14f84e64cda6e01a1f4b21deb731568c0d6f9` |
| `build/BalloonSpace-2.1.0-build1.app` | 2.1.0 / 1 | `cd3feda` | `6d45423037e557d43ea7aebd7bd014c5131e6f43` |
| `build/BalloonSpace-2.1.0-build17.app` | 2.1.0 / 17 | `5621d86` | `ab39c9254c5728966bf1a0efc1b7f7d9b7ac336e` |
| `build/BalloonSpace-2.1.0-build18.app` | 2.1.0 / 18 | `28b1d2b` | `31e994f726be37d8d9d887c24b588cfb43085e3d` |
| `build/BalloonSpace-2.1.0-build19.app` | 2.1.0 / 19 | `568d85b` | `9b15ab2f1e4c94bd661415e3f38e28396a410e07` |
| `build/BalloonSpace-2.1.0-build2.app` | 2.1.0 / 2 | `522c725` | `f7a3d50419aa90aef98bfdbc3e10a310e7f8ac96` |
| `build/BalloonSpace-2.1.0-build20.app` | 2.1.0 / 20 | `59f7b8f` | `90c1594941bf63164cfc81df4e0095b8238c1da7` |
| `build/BalloonSpace-2.1.0-build3.app` | 2.1.0 / 3 | `e6ee598` | `1f5115ac1aebf77ee642a885455cb55c4fb05a9b` |
| `build/BalloonSpace-2.1.0-build4.app` | 2.1.0 / 4 | `8730537` | `d375534252862c22501410f4c48688d04240cc74` |
| `build/BalloonSpace-2.1.0-build5.app` | 2.1.0 / 5 | `372efc0` | `b196b55f305c0b76aa375856e62caa8a5567b05f` |
| `build/BalloonSpace-2.1.0-build6.app` | 2.1.0 / 6 | `859bb58` | `e9d3fb6799b9c9a33793babadb1280533f12ffbe` |
