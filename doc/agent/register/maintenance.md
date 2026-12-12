# 分支维护与启动入口（M01–M02）

[登记表索引](../branch-change-register.md) · [迁移与验证](../migration.md)

| 编号 | 必须保留的维护行为 | 入口与验证 |
| --- | --- | --- |
| M01 | 根 `AGENTS.md` 和 `agent.md` 直接引用两份仓库 Skill。日常修改核对相关条目并登记实测结果，整合上游时核对完整登记表。现行行为按编号维护。每轮验证只写一次，月目录按主题和编号定位。 | `.agents/skills/venera-agent-branch-maintenance/SKILL.md`，核对元数据、相对链接、保留项编号与根入口。[索引与编号回归](../../../.github/scripts/tests/test_agent_docs.py) |
| M02 | 启动或恢复时核验 `/workspace/Venera-Next` 与 `codex/agent-center-tab`。分支错误时仅在工作树干净时切换，保留已有改动。首次编辑、提交及推送前复核。复用工具链，按任务指定身份或项目默认身份署名，按需运行定向测试或派发 Actions。 | `.agents/skills/venera-cloud-startup/SKILL.md`，核对分支、工作树、身份和验证范围。外部云环境设置单独管理。 |
