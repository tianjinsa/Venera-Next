---
name: venera-agent-branch-maintenance
description: 在 codex/agent-center-tab 上维护 Venera Next 功能、验证变更、整合上游和交付提交，按任务范围选择适用步骤。
---

# 二次开发分支维护

先按[启动与恢复](../venera-cloud-startup/SKILL.md)核对现场。以用户本次目标、授权和验收条件为准。下面按场景列出检查点，调查和实现顺序根据证据安排。

## 修改与验证

- 阅读[分支登记表](../../../doc/agent/branch-change-register.md)、[迁移记录](../../../doc/agent/migration.md)和[贡献指南](../../../CONTRIBUTING.md)的相关条目。保留 Next 的功能边界、类型化设置、数据队列、任务归属及平台门禁。
- 复现用户场景，按风险选取回归。性能问题先分段测量，保留可复跑的对照和设备范围。功能变化或修复同步登记行为、入口、实测结果与限制，更新 [CHANGELOG.md](../../../CHANGELOG.md)。
- Cloud 可成组运行有界定向测试，复用已有依赖。长命令阻塞等待或同时处理独立工作。避免相互干扰的构建、同时修改受测代码和频繁轮询。失败时查摘要和必要堆栈，按原因补验。打包脚本的常规权限要求可在子进程单设 `umask 022`。
- 本地不自动跑全量或重型打包。只有需要全量时才复用同 SHA 检查或在 fork 派发 `tests.yml`（全量测试，无构建参数）。按用户要求跳过或停止的验证，明确记录范围。

## 仅在整合上游时

记录开发 HEAD、上次整合基线和目标提交，区分获取与实际合入。逐项核对 A01–A16、O01–O10、R00–R12、C01–C06、M01–M02，保留回归入口。按行为处理冲突，避免整文件覆盖。上游等价实现经验证后登记替代提交和结果。涉及上游归因时再查[候选记录](../../../doc/agent/upstream-issue-candidates.md)。发布、改应用身份或版本、提交 Issue 均按本次授权办理。

## 提交和远端任务

提交前和推送前复核根目录、完整分支、工作树与差异。按用户指定身份和协作者署名，未指定时用 [agent.md](../../../agent.md) 的默认身份。核实 author 和 committer，配置仅限本仓库。按目的分组，用中文说明行为和原因。

```sh
git diff --check
git diff --cached --check
git var GIT_AUTHOR_IDENT
git var GIT_COMMITTER_IDENT
git push origin HEAD:refs/heads/codex/agent-center-tab
git ls-remote origin refs/heads/codex/agent-center-tab
```

仅在已授权推送时执行推送，使用正常快进。构建用 `build.yml`，显式核对平台和 `skip_tests`，不传已删除的 `tests_only`。先查同 SHA 同参数运行，避免重复派发。交付附准确 SHA、Run 链接和已确认的状态。只要求派发时确认一次即可。需要等待全量时优先阻塞等待，手动检查首轮至少 20 分钟，后续至少间隔 10 分钟，用户询问除外。排队、进行中、部分通过和中止须分别说明。
