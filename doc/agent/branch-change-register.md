# 分支登记表

这里记录 `codex/agent-center-tab` 现在要保留的行为。**日常任务只查命中的编号。** 需要上次实测或原因时，再查[迁移索引](migration.md)。`main` 留给 fork 同步。

| 分表 | 编号 | 常见入口 |
| --- | --- | --- |
| [Agent](register/agent.md) | A01–A16 | 主标签 A01，后台 A02，协议与模型 A03–A04，会话 A05–A09，工具与联网 A10–A13、A16，聊天与展示 A14–A15 |
| [性能与数据](register/performance.md) | O01–O18 | 历史 O01、O10，封面 O02–O03，屏蔽与收藏 O04–O06，阅读器 O07–O09，源目录 O11，源初始化 O12，WebDAV 归档 O13、漫画库 O14，追更 O15，聚合搜索与筛选 O16，图片收藏 O17，下载与本地阅读 O18 |
| [交互与修复](register/fixes.md) | R00–R14 | 收藏 R00–R03，阅读出入 R04–R05，进度 R06–R07，屏蔽原因 R08–R09，设置与翻页 R10–R12，弹窗 R13，WebDAV 同步 R14 |
| [构建与分发](register/build.md) | C01–C06 | 质量门禁 C01，Android C02–C03，资源与并发 C04，桌面与 Apple C05–C06 |
| [仓库维护](register/maintenance.md) | M01–M02 | Skill 与记录 M01，启动、分支和提交 M02 |

```sh
rg '^\| (A01|A14) \|' doc/agent/register
```

## 更新规则

- 每个编号只在所属分表保留一行。写清可观察行为或数据约束、实现路径和回归入口。路径从仓库根目录起算。测试名是检查入口，运行结果归档到当次记录。
- 行为或路径变化时原地改该行。新增独立约束沿用本组下一编号并更新范围。默认状态为「保留中」。替代或移除时保留编号，写明决定、替代行为和验证链接。
- 只有整合上游时才按[合并清单](register/upstream.md)逐表核对全部编号和 Next 新增行为。归因参考[上游候选](upstream-issue-candidates.md)。[拆分前原表](https://github.com/tianjinsa/Venera-Next/blob/b8a98197c5c7edd0f48cbc12adf2b20fb062c3cc/doc/agent/branch-change-register.md)保留旧标题和原始顺序。
