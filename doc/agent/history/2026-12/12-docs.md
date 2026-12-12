# 分支登记与验证记录拆分

[2026-12-12](README.md) · [M01、M02](../../register/maintenance.md) · 迁移来源 [`b8a98197`](https://github.com/tianjinsa/Venera-Next/tree/b8a98197c5c7edd0f48cbc12adf2b20fb062c3cc/doc/agent)

原入口混排当前要求、旧流程、历史实测和重复摘要。两份入口合计从 256500 字节缩至 4651 字节。现行 47 项按编号分到五张表，合并检查单独存放。旧记录按主题整理为 42 篇，保留原实测与有差异的登记补充。查某次结果时先查月目录，同一次验证只写一份。

- `python3 .github/scripts/tests/test_agent_docs.py` 检查编号唯一性、月目录收录及本地链接。按维护 Skill 搜索 A01 和 A14 只返回两行。
- 对照拆分前的原文，121 个迁移子标题均保留。仓库内指向旧章节的链接已改到对应主题，旧入口保留这 9 个被引用的书签。其他旧标题可从索引的原文快照查找。
- 结构、架构、版本及差异检查通过。`python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py'` 共 365 项，358 项通过，7 项跳过。本轮未修改应用代码，未在本地运行 Flutter 全量或平台安装包构建。配套的 [Runner 整机采样](12-runner.md)单独记录。
