---
name: venera-cloud-startup
description: 在 Codex Cloud 启动或恢复 Venera Next 任务时核对工作分支，保护已有修改并复用 Flutter 环境。
---

# 启动与恢复

先阅读根目录的 [AGENTS.md](../../../AGENTS.md) 和 [agent.md](../../../agent.md)。本技能负责核实现场，后续按[分支维护](../venera-agent-branch-maintenance/SKILL.md)执行。已核实且未变化的环境信息可以直接复用。

## 工作区

第一次编辑前在实际 checkout 做只读检查。

```sh
cd /workspace/Venera-Next
git rev-parse --show-toplevel
git branch --show-current
git status --short --branch
git log -1 --format='%H %s'
git remote get-url origin
```

- 目标为 `tianjinsa/Venera-Next` 的 `codex/agent-center-tab`。只在该分支开发，保留 `main` 给 fork 同步。
- 分支错误且工作树干净时，切换到本地目标分支。分支不存在时，先核实远端，再只获取目标分支并跟踪它。切换后复核根目录、分支、状态和 HEAD。
- 分支错误且有改动时保留现场，说明受影响文件，继续可独立完成的只读分析。正确分支上也要保护原有改动。避免重置、清理、自动暂存、强切或新建 checkout 绕过冲突。
- 任务需要最新版本时核对目标远端引用。检查本地独有提交和差异，授权范围内可在干净、仅落后的分支上快进。分叉时先查明来源，避免覆盖提交或顺带合入上游。

## 工具与恢复

优先用已配置的 SDK、锁文件、原生库和缓存。缺少能力时按具体错误修复，可参考 `/workspace/venera-setup-notes.txt`。依赖变化时用 `flutter pub get --enforce-lockfile`，再运行 `dart tool/prepare_prism.dart` 为当前项目补齐 Prism 的 Flutter 3.47 导入，保留项目配置，不改 SDK。路径按本次环境核实，以下是常用值。

```sh
export PUB_CACHE=/workspace/.pub-cache XDG_CONFIG_HOME=/workspace/.config
export ANALYZER_STATE_LOCATION_OVERRIDE=/workspace/.dartServer
export CARGO_HOME=/workspace/rust/cargo RUSTUP_HOME=/workspace/rust/rustup
export PYTHONPATH=/workspace/python-tools CI=true
export LD_LIBRARY_PATH=/workspace/Venera-Next/build/test-native/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
command -v git flutter dart python3
```

日志和临时夹具放在 `/workspace/work/<任务>/`。重连后先查看已有进程、日志末尾和对应 SHA，复用有效结果。按需核对环境连接和凭据可用性，勿输出密钥或整份环境变量。
