# 项目代理约定

## 开发分支

- 云端启动或恢复先使用[启动 Skill](.agents/skills/venera-cloud-startup/SKILL.md)，修改、验证和上游整合使用[分支维护 Skill](.agents/skills/venera-agent-branch-maintenance/SKILL.md)。两份 Skill 位于标准 `.agents/skills/` 目录，并由根 `AGENTS.md` 直接引用。
- 二次开发和迁移工作均在 `codex/agent-center-tab` 分支进行。
- 第一次编辑、提交及推送前检查实际仓库根目录、完整分支名与工作树；不能因为环境默认 checkout、目录名或历史对话而假定分支正确，不在 `work` 或其他自动生成分支开发。
- `main` 保留用于 GitHub fork 自动同步，不向 `main` 提交或合并开发改动。
- 从[分支登记表](doc/agent/branch-change-register.md)选对应编号。只读相关行和必要的关联约束。需要历史时用 `rg "编号或关键词" doc/agent/history -g README.md` 定位单篇。行为或入口变化改分表，实测按[迁移索引](doc/agent/migration.md)只记一次。两个入口保持简短。
- 用户 2026-11-13 澄清：非全量测试可以在云环境运行，只有全量测试放在 fork 的 GitHub Actions。Cloud Codex 按修改范围运行有界定向回归，不自动启动本地全量或重型构建；全量使用工作分支独立的 `tests.yml`（「全量测试」），不经过构建、不提供跳过测试参数。`build.yml` 只负责所选平台构建，旧 `tests_only` 已移除；记录准确 SHA、run 链接和最终结果，详见两份 Skill。
- 测试耗时问题已有[分析与接续记录](doc/development/test_performance_analysis_20261110.zh.md)及统计快照。用户 2026-11-13 已要求按 runner 资源调整工作流并记录耗时／CPU 数据；测试夹具和文件拆分优化继续暂缓。后续复用已确认基线，全量只在 GitHub Actions 运行，不因启动新会话自动重跑或重复分析。
- 整合上游时按[合并清单](doc/agent/register/upstream.md)逐表核对所有编号，登记等价替代的提交和验证。仅在追溯特定问题时打开历史正文。
- 沿用 Venera Next 的功能目录、数据操作队列和类型化设置；不得用 Prime 的整文件覆盖替换 Next 的有效实现。

## 提交身份

当前任务明确指定了 author、committer 或协作者时，按该任务的要求署名。未指定时，代理提交的 author 和 committer 默认使用以下身份。

- 云端使用 `Codex Cloud (GPT-6) <codex@openai.com>`。
- 本地使用 `Codex (GPT-6) <codex@openai.com>`。

优先使用单次命令的 Git 身份参数。需要持久配置时仅设置本仓库，避免影响全局身份。提交前检查有效身份，提交后核对实际署名。
