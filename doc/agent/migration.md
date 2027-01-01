# 迁移与验证索引

当前行为查[分支登记表](branch-change-register.md)。查历史时先搜月目录的编号或关键词，只打开命中的主题。旧流程、性能数字和测试结论仅适用于记录中的版本。

```sh
rg 'A14|切入' doc/agent/history -g README.md
```

| 月份 | 核对入口 |
| --- | --- |
| [2027-01](history/2027-01/README.md) | 下载队列、归档传输与本地阅读 |
| [2026-12](history/2026-12/README.md) | 主标签、Agent、收藏、阅读器、缓存、构建、上游 v1.19.0、v1.20.0 与 v1.20.1 |
| [2026-11](history/2026-11/README.md) | 初次迁移、真机对照、手机交互、构建、上游 v1.18.6 |

[数据适配](history/2026-11/10-foundation.md#对-next-数据服务的适配) · [数据与代码回退](history/2026-11/10-foundation.md#数据与代码回退) · [上游整合](register/upstream.md) · [Prime 盘点](agent-branch-maintenance.md) · [拆分前原文](https://github.com/tianjinsa/Venera-Next/blob/b8a98197c5c7edd0f48cbc12adf2b20fb062c3cc/doc/agent/migration.md)

## 如何记录

1. 一次工作只写一份结果，放在 `history/YYYY-MM/DD-topic.md`。同轮补验更新原文。已有专题报告能覆盖时，月目录直接链接报告。
2. 标题写具体问题。正文写相关编号、起点与变更提交、原因和取舍、验证命令与实际结果、未验证范围。性能对照带上负载、环境与测量口径。分清通过、跳过、失败和中止。整合上游时补双方提交与逐组结论。
3. 在当月 `README.md` 加一行日期、主题链接和编号。新月份才更新上表。跨领域列多个编号，共用同一份记录。行为变化另更新对应分表，[更新日志](../../CHANGELOG.md)面向使用者简述变化。

[短记录示例](history/2026-12/12-runner.md) · [性能对照示例](history/2026-12/12-tabs.md)

移动或新增文件后，可在仓库根目录运行 `python3 .github/scripts/tests/test_agent_docs.py` 检查编号、索引与本地链接。

## 旧书签

<a name="手机主标签与-agent-切入2026-12-12"></a><a name="收藏侧栏搜索定位2026-12-12"></a><a name="网络漫画封面校验2026-12-12"></a><a name="android-手机六项回归2026-12-01"></a>
[主标签与 Agent](history/2026-12/12-tabs.md) · [收藏侧栏与封面](history/2026-12/12-search.md) · [Android 回归](history/2026-12/01-mobile.md)

<a name="手机搜索与收藏性能2026-11-28"></a><a name="阅读器工具栏可见时的翻页性能2026-11-28"></a><a name="翻页时的设置读取2026-11-28"></a><a name="反馈稿与-ci-等待2026-11-13"></a><a name="阅读首帧预热与内存压力续修2026-11-13"></a>
[搜索与收藏](history/2026-11/28-search.md) · [翻页与设置](history/2026-11/28-reader.md) · [反馈与 CI](history/2026-11/13-feedback.md) · [阅读首帧](history/2026-11/13-reader.md)
