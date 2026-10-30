# Notes当前完整包恢复与校验

本外部归档含完整30文件/13目录；SHA及原件/核验副本当前__deprecated精确位置见USER-CLEAR-MANIFEST.json与current-storage-index.json。归档/control保留，批次最终删除由用户。

在新空目录解包并将恢复副本校正为staff组，命令见notes-package-RESTORE-GUIDE.md。旧指引里的/tmp位置是当次历史核验位置，已移动到独立__deprecated批次。

解包后对新恢复副本使用本目录的可重复只读验证器（输出路径必须是新的且位于恢复package之外）：

```sh
python3 VERIFY-RESTORED-TREE.py /path/to/new-empty-restore/package /path/to/new-empty-restore-verification.json
```

验证器与本目录cold_archive.py比较notes-package-source-final.json中全部43条content/mode/uid/gid/mtime/flags/xattrs/ACL。源无regular hardlinks。原inode/device、nlink和APFS分配不作为冷恢复相等条件。任何组校正或核验不合格则保留原件，不声称无损。
