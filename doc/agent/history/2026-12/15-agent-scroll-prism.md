# Agent 历史双向翻阅与 Prism UI 更新

[月目录](README.md) · [登记表](../../branch-change-register.md) · A14 A01 R13 C01

从 `codex/agent-center-tab` 的 [`9525bdcb`](https://github.com/tianjinsa/Venera-Next/commit/9525bdcb268a71c0c399977cb8d4e1bda55e62a0) 开始。[滚动修复](https://github.com/tianjinsa/Venera-Next/commit/365bdd25258b1515aa1d8f48e7944de12368ff6b)与[Prism UI 更新](https://github.com/tianjinsa/Venera-Next/commit/d71a547a8ef51348ce1f10557c9afc2d4ebd3e09)分开提交。验证使用 Cloud Linux、Flutter 3.47.9、Dart 3.13.7。

## 消息为什么会跳

对话记录始终保存在会话中。“加载更早的消息”每次把可翻阅的范围往前扩展 16 项。Flutter 会回收屏幕外的行，重新挂载时，后台解析和已缓存的 Markdown 都经过分帧提交。之前先显示 56 逻辑像素的正文占位，再替换为实际内容。长回复还会从末尾开始分批插入段落。

历史区从原点向上排列，后来追加的消息向下排列。靠原点的一行重新挂载后，如果起点不变，正文增高就会把在读内容推开。翻回历史区的新消息和上翻追加区的旧消息因此会向相反方向跳。原先分帧提交时，即使已经离开自动跟随状态也会跳动。相同手势改用同步返回正文后，跳动消失。

现在两侧列表都记录行从哪端进入。在读者离底翻阅时，先测量高度即将改变的行，调整排版起点，越过原点的差额交给视口在绘制前校正。分块先显示与在读内容相邻的部分，再向外扩展。排版校正不会调用 `jumpTo`。离底时前后各预排一屏，待排版的历史正文暂留半屏空间，减少后一条消息短暂露出。首次进入和贴底跟随仍使用原来的 100 像素缓存和分帧策略。

## 逐帧复现

Android 布局为 390 × 844，像素比 1，玻璃关闭。先写入 48 条，再追加 16 条，穿过长 Markdown 和围栏代码，点两次加载，翻到开头再返回末尾。将上一帧的位置加上本次手势实际移动量，与排版后的位置比较。误差容限为 0.1 逻辑像素。新增的 `agent_history_scroll_test.dart` 还检查可见段落、首尾可达、惯性滚动后主动回底和下一轮追加。原代码在 `row-58` 上应到 232，实测 257。修复后通过。

临时对照每 16 毫秒移动 65 逻辑像素。只看移动后仍应留在视口内的消息。如果某条消息消失，或自身高度未变却产生额外位移，就记一帧异常。表中同时列出走完整段的实际帧数。跳过内容会缩短行程。

| 排版路径 | 原版上翻 / 下翻 | 修复后上翻 / 下翻 |
| --- | --- | --- |
| 同步返回 | 0 / 0，共 1,299 帧 | 0 / 0，共 1,299 帧 |
| 缓存命中后分帧 | 5 / 24，共 801 帧 | 0 / 0，共 1,299 帧 |
| 后台解析 | 5 / 24，共 801 帧 | 0 / 0，共 1,299 帧 |

原版仍可跟踪的消息最大额外移动 564 逻辑像素。修复后加速到每帧 80～220 逻辑像素，缓存和后台解析各 650 帧。以每秒 6,800 逻辑像素的初速度连续甩动，两组各 1,663 帧。额外检查解析结果延迟 2、4、7 帧，快速反向滑动和长回复跨越两区交界的情况。上述 Android 对照共 15 组、22,252 帧，两个方向的异常帧数均为 0。

使用相同数据和后台解析，在 iOS 主题的 390 × 844 手机布局和 Linux 主题的 900 × 720 宽屏布局下使用每帧 65 逻辑像素的滚动输入。分别记录 1,299 和 897 帧，均加载两批、到达两端，未观察到额外位移。

## Prism UI 与 SDK

[上游 8 个提交](https://github.com/chen08209/prism_ui/compare/54d965df44e240c26b9d41460cd0b37fb86d2126...be311026e8951345a39a9152559aa924fd9dc021)之后，`main` 与默认 HEAD 都指向 `be311026e8951345a39a9152559aa924fd9dc021`，软件包版本仍是 0.1.3。新版移除了 `visualDensity`，直接换依赖会产生 3 条分析问题。移除旧参数和导入，验证四种文字按钮的默认尺寸为 76 × 32，边缘内外各 1 像素的点按分别生效、忽略。

Next 原有导入使用 `route_motion_hold.dart`，Prism 公共入口还导出 `prism_list.dart`。两处通过 `widgets.dart` 都拿不到当前 SDK 的 `ScrollCacheExtent`。第一次跑上游用例时后者编译失败。准备脚本现在只在项目私有副本的这两个文件中各添加相同的 `rendering.dart` 类型导入。重复准备、核对锁定提交及完整文件、分别模拟额外改动并拒绝均通过。共享 Pub 源保持干净。安全检查、许可证和回退步骤见[依赖说明](../../../development/dependencies.zh.md#手机界面)。

## 验证范围

- 最终 Next 定向测试共 63 个文件、610 项通过。另有阅读器设置和玻璃采样 5 项、TV 配置 9 个文件 95 项通过。旧阅读器用例名未匹配，按下面的现行名称重跑。
- `agent_long_ui_bench.dart` 和 `agent_tab_bench.dart` 的 5 个场景通过，覆盖稀疏中文、开放和闭合的 C++ 围栏、密集输出中途拖动及 0、8、80 轮对话切入。256 个数据包的拖动回放中，手指停留的 64 帧移动总量为 0。新增测试最初缺少模型配置，页面没有回底按钮，补齐配置后复验。历史面板还需在动画帧间接收真实解析线程的结果，原先仅推进虚拟时间会超时，现保留稳定帧检查。
- 用 Next 的包配置跑上游 `test/widgets` 中的 `navigation_dock`、`list_row`、`sheet_builder_scope`、`text_selection_menu`、`chip`、`side_sheet`、`press_surface`、`list_row_separator`、`context_menu`、`prism_list`、`platform_size`，共 157 项通过。最后两份测试使用临时副本。前者补同一类型导入，后者在平台遍历结束后立即恢复 `debugDefaultTargetPlatformOverride`，避免 Flutter 3.47 在执行清理回调前检查到残留值。未修改断言。
- 严格锁定解析、Git 依赖与许可证、严格静态分析、独立 code_audit 分析、改动文件格式、结构导入、架构依赖、版本和文档检查、`git diff --check` 通过。Python 脚本单测 359 项通过、7 项跳过。
- 未跑 Flutter 全量、真机或平台构建，未派发工作流。逐帧数字来自 Widget 测试，不能据此推断真机帧率。

```bash
flutter pub get --enforce-lockfile
dart tool/prepare_prism.dart
dart tool/check_git_dependencies.dart
flutter analyze --no-pub --fatal-infos --fatal-warnings
(cd tool/code_audit && dart analyze --fatal-infos)
flutter test --no-pub --concurrency=3 -r expanded \
  test/components/{mobile_*,app_dialog,async_confirm_dialog,async_confirm_dialog_ownership,input_dialog_ownership,context_menu,navigation_bar_insets,navigation_bar_lifecycle,navigation_hero_lifecycle,tv_navigation}_test.dart \
  test/features/favorites/favorite_confirmation_ownership_test.dart \
  test/app_shell/mobile_tab_scene_test.dart \
  test/agent/{agent_glass_dialogs,agent_model_editor}_test.dart \
  test/foundation/edge_back_gesture_test.dart \
  test/features/reader/{tv_input,mobile_reader_picture_sheet,mobile_reader_chrome}_test.dart \
  test/features/settings/settings_page_test.dart \
  test/tool/{git_dependencies,resolved_git_dependencies}_test.dart \
  test/agent/{agent_history_scroll,agent_chat_interaction,agent_markdown_worker,agent_markdown_scroll,agent_floating_composer,agent_stream_tail,agent_long_content,agent_history_entry,agent_page,agent_session,agent_mobile_surfaces,agent_message_queue}_test.dart \
  test/agent/{agent_model_header,agent_model_picker,agent_settings_showcase,agent_showcase_filtering,agent_settings_layout}_test.dart \
  test/features/search/{mobile_search_option,mobile_search_results,mobile_search_widgets}_test.dart \
  test/features/favorites/{favorite_folder_browser,create_favorite_folder_dialog}_test.dart \
  test/features/settings/{keyword_rules_widget,changelog_document,about_changelog}_test.dart \
  test/features/comic_widgets/comic_list_test.dart
flutter test --no-pub --concurrency=3 -r expanded \
  test/features/reader/reader_exit_integration_test.dart --name 'phone bars and themed reading settings stay responsive|reader gear matches main settings|glass choice reuses the backdrop from both reading settings entries'
flutter test --no-pub --concurrency=3 -r expanded --flavor tv --dart-define=EXPECT_TV=true --dart-define=TV_BUILD=ci-test --dart-define=TV_REVISION=tv-test \
  test/app_runtime/tv_build_profile_test.dart \
  test/components/{tv_navigation,application_update_prompt}_test.dart \
  test/features/favorites/{favorite_folder_browser,favorite_hierarchy_tv,favorite_hierarchy_management}_test.dart \
  test/features/reader/tv_input_test.dart \
  test/foundation/{tv_reader_policy,application_update_service}_test.dart
flutter test --no-pub --concurrency=1 -r expanded --dart-define=VENERA_STREAM_SCROLL=true \
  benchmark/agent/agent_long_ui_bench.dart benchmark/agent/agent_tab_bench.dart
python3 .github/scripts/check_structure_imports.py
python3 .github/scripts/check_architecture_dependencies.py
python3 .github/scripts/release_version.py --check
(umask 022 && python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py')
```
