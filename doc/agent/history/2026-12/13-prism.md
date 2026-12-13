# Prism UI 升级与手机交互

[月目录](README.md) · [登记表](../../branch-change-register.md) · A01 R13 C01

从 `codex/agent-center-tab` 远端 `e675184678c957e227866438e8d1f6780355b15b` 开始。Prism UI 的[上游差异](https://github.com/chen08209/prism_ui/compare/8f5fc22ca1a6bccb064589494ca69cedb38edb50...54d965df44e240c26b9d41460cd0b37fb86d2126)共 37 个提交，包版本仍为 0.1.3。Next 变更见 [`875ddb0a`](https://github.com/tianjinsa/Venera-Next/commit/875ddb0a8484006bb7f72dfb7a54bbf6b2a9060f)。

## 兼容与取舍

- 仅更换 SHA 后，Flutter 3.47.9 编译在 `route_motion_hold.dart` 找不到 `ScrollCacheExtent`。按钮、卡片和脚手架都会间接导入它。Flutter 3.50.3 试跑能编译该类型，但现有 Android 工具链低于 SDK 要求，Material 与 Cupertino 旧入口等产生 514 条弃用提示。该版本试跑在 471 项通过后手动中止，未作为交付验证。
- 保留 Flutter 3.47.9。每次解析依赖后运行 `dart tool/prepare_prism.dart`，从 Pub 的锁定 Git 源生成项目内副本，仅为该文件补上从 `flutter/rendering.dart` 导入 `ScrollCacheExtent`。核对实际 HEAD、改动文件和完整内容，拒绝额外改动。应用的 Git 依赖清单、CI 及本地构建说明同步更新。[依赖与回退](../../../development/dependencies.zh.md#手机界面)。
- 在 Next 的移动主题下提供随字号测量的 `MeasureScope`，解决设置行缺少测量上下文的断言。玻璃弹窗使用与内容相同的圆角，保留侧栏不对称圆角。原确认路由仍控制点外取消和保存中拦截。
- 新版浮动导航按标题分配宽度。通过实际图标的布局位置定位 Agent 角标，保持整段按压由导航接收。卡片转场走 `buildCardPage` 与路由作用域，保留 Next 的页面复用、路由语义和 iOS 边缘返回。阅读器玻璃采样检查迁移到 `LiquidGlassDebug.lastCapture`。
- 菜单与输入保留 Next 的搜索提交和模型编辑逻辑。全局搜索直接用 Prism 的文本框，继续支持超过 256 字符的内容。检查双击选词、全选后编辑菜单重新打开和点外关闭。

## 云环境更新要求

请更新 Venera-Next 云环境的安装脚本（当前为 `/workspace/environment/install.sh`）和启动说明，使用 `codex/agent-center-tab` 的最新代码。继续按 `pubspec.yaml` 选择 Flutter 3.47.9（Dart 3.13.7），保留现有 Rust 1.92.0、原生库、独立 code_audit 依赖和分析器缓存。无需升级 Android 工具链。不要把试验用的 Flutter 3.50.3 设为默认。

1. 在 `/workspace/Venera-Next` 根目录，保留 `python3 /workspace/environment/pub_get.py` 严格解析和恢复分析配置的逻辑。成功后追加 `dart tool/prepare_prism.dart`，再运行 `dart tool/check_git_dependencies.dart`。每次重新生成包配置后都要执行。保留 `PUB_CACHE=/workspace/.pub-cache`，不直接编辑缓存或 SDK。
2. 预热 Prism UI 的 `54d965df44e240c26b9d41460cd0b37fb86d2126`。如果快照恢复后 Pub 克隆遇到 `hardlink different from source`，可从已抓取该提交的本地 Git 镜像用 `git clone --no-hardlinks --no-checkout` 创建缺失的包检出，再按锁定 SHA 执行 `git checkout --detach`，重新严格解析。不要覆盖已有检出。
3. 用新会话验证重复执行准备脚本、严格分析、手机列表和弹窗、导航、编辑菜单及依赖校验。保留已有工作区修改，不自动推送或触发平台打包。

## 验证记录

Cloud Linux 使用 Flutter 3.47.9 和 Dart 3.13.7。按下面的分组在仓库根目录复跑，均使用 `flutter test --no-pub --concurrency=3 -r expanded`。

- 37 个文件覆盖手机组件、点外取消与保存中拦截、Agent、路由手势、阅读器和依赖校验。第一轮 396 项通过，新增搜索用例首次运行未找到全选菜单。改为双击第一个词并先断言选词结果，按需打开更多菜单。把导航测试加强为可见角标后，搜索、导航、弹窗和依赖校验四个文件复测 30 项通过。整组复跑 397 项全部通过。
- 浮动导航使用不对称标题和 390、320 两种逻辑宽度。两次 Agent 图标中心与屏幕中线相差都超过 1 个逻辑像素，角标锚点与图标的横向中心误差不超过 0.5，点按仍切换至 Agent。此用例使用与未读状态相同尺寸的可见角标。
- 单独运行 `test/features/reader/reader_exit_integration_test.dart --plain-name 'phone chrome and gear settings sample glass only while stationary'`，1 项通过。TV 配置 9 个文件、95 项通过，含方向键、收藏夹、阅读器与更新弹窗。
- 严格解析、重复准备 Prism、Git 依赖检查、`flutter analyze --no-pub --fatal-infos --fatal-warnings`、独立 code_audit 严格分析、12 个 Dart 文件的格式、结构导入、架构依赖、版本同步、差异空白检查通过。使用 `umask 022` 运行 `python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py'`，359 项通过、7 项跳过。
- 未跑 Flutter 全量或手机、TV 真机。以下为两组可复跑命令，构建状态以最终分支提交的 GitHub Actions 为准。

```bash
flutter test --no-pub --concurrency=3 -r expanded test/components/{mobile_*,app_dialog,async_confirm_dialog,async_confirm_dialog_ownership,input_dialog_ownership,context_menu,navigation_bar_insets,navigation_bar_lifecycle,navigation_hero_lifecycle,tv_navigation}_test.dart \
  test/features/favorites/favorite_confirmation_ownership_test.dart \
  test/app_shell/mobile_tab_scene_test.dart \
  test/agent/{agent_glass_dialogs,agent_page,agent_model_editor,agent_floating_composer}_test.dart \
  test/foundation/edge_back_gesture_test.dart \
  test/features/reader/{tv_input,mobile_reader_picture_sheet}_test.dart \
  test/tool/{git_dependencies,resolved_git_dependencies}_test.dart

flutter test --no-pub --concurrency=3 -r expanded --flavor tv \
  --dart-define=EXPECT_TV=true --dart-define=TV_BUILD=ci-test --dart-define=TV_REVISION=tv-test \
  test/app_runtime/tv_build_profile_test.dart \
  test/components/{tv_navigation,application_update_prompt}_test.dart \
  test/features/favorites/{favorite_folder_browser,favorite_hierarchy_tv,favorite_hierarchy_management}_test.dart \
  test/features/reader/tv_input_test.dart \
  test/foundation/{tv_reader_policy,application_update_service}_test.dart
```
