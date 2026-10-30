# 原App私有旧派生产物冷保存

仅保留四个过期raw Mach-O/.o的精确字节；不含当前App、源、module-cache或活跃依赖。原任务日期2026-10-27至28，实际本载体创建日期及压缩/核验见PRESERVATION-RECEIPT.json。

载体old-private-app-derived-outputs-20261028-pax.tar.xz，SHA256 `cd1faa862a70ced9889ef52b272982335af70366956828e236ddd74b561c7eb2`。MANIFEST.json列四成员内容SHA、bytes、mode、uid/gid、mtimeNS、原路径及精确重建命令。已通过xz -t及完整独立恢复的四成员全部字段核验；不是只列tar目录。新carrier仅本地已核，不声称远端备份；源/重建依据和原签名App仍保留。

恢复：先核载体SHA，在项目data下新建不存在的空恢复目录，然后用`xz -dc <carrier绝对路径> | tar -xpf - -C <新空目录>`。成员都为相对data/build-cache/...路径，不直接覆盖live输出。按MANIFEST逐项核内容SHA/大小/权限及mtimeNS；独立恢复实际使用Python tarfile并以manifest的ns字段恢复精确纳秒。用于原cache前须与当前owner协调，不能把旧失败Core作为当前9a9d对象。

源释放与当前路径映射见本主题RECOVERABLE-RELEASE-SUMMARY.json及原调查MOVE-RECEIPT.json；历史回执旧路径保留。恢复能力保全不等于当前发布/运行验收。

## App product-loop owner follow-up

Four known stopped App derivatives were subsequently conserved in [product-loop-cold-links-20261028](product-loop-cold-links-20261028/README.md). Full independent restorations preceded raw release. Exact mapping/accounting: `data/exports/liquid-integration-multisession-20261028/native-self-contained-candidate-20261028/product-loop-01/app-owned-space-release-01/RELEASE.json`. Current products, dependencies and WIP remain retained.
