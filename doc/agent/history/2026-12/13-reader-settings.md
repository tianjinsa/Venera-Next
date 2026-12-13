# 手机阅读器工具栏、共享主题与设置页间距

[月目录](README.md) · [登记表](../../branch-change-register.md) · R10 R11 R12

从远端 `codex/agent-center-tab` 的 `db4fa8647316ef8cd3ed94c455881169ad700fcf` 开始。Cloud Linux，Flutter 3.47.9，Dart 3.13.7，Prism UI `54d965d`。

## 现象与处理

- 工具栏原先由两处 `AnimatedPositioned` 每帧更新 Stack 布局。翻页和面板覆盖会停采，工具栏自身移动却没有。现在上下栏共用 180 毫秒的平移控制器，控件绘制和位置变化分别隔离，快速折返从当前位置继续。保留减少动画、焦点、手势、锁定和原来的玻璃偏好。移动中用同一套控件的底色，静止后恢复玻璃，按住按钮时推迟材质切换。
- 设置页的 300 毫秒滑入已有停采保护，移动中的采样数原本就是零。基线测量显示，关掉玻璃后首帧仍会挂载整页设置。改为先显示本书设置和画面调节，后续分组由 SliverList 按视口加载。已访问的行保留到离开页面，避免滚出屏幕后丢掉保存、预览或重试状态。
- 设置页停稳后，滚动列表和调整线条强度会反复触发返回键背景快照。手机齿轮面板将不透明的固定顶栏放到滚动视口外，给启用玻璃的顶栏单独的合成层，把采样范围限制为 52 逻辑像素高的静态条带。保留玻璃，避免在整页加离屏层。
- 初版 `9b4fde42` 从阅读器打开的手机面板使用固定深色背景（已由下方共享主题方案取代），覆盖安全区、顶栏、Material 与 Prism 控件。菜单锁改用设置行，调光与线条增强之间补 12 逻辑像素。检查了条件项、画面、翻页、自动阅读、缩放和末尾显示选项。主设置入口保留应用主题。用中文翻译和 Noto Sans CJK 检查四个滚动位置。用户截图未入库。
- `450ee9e6` 保护的是设置页出入场。`53e40844` 接入菜单锁；之后的 `f179dbe7`、`92e24795`、`9de2082c` 涉及加载、标题和亮度遮罩，已有的工具栏定位动画及设置表单结构更早就存在。画面组间距缺失也早于本轮 Prism 升级。现有证据不能把真机卡顿归因到某一次提交。

## 成对量测

临时探针复用 `reader_exit_integration_test.dart` 的本地 8 页夹具。390 × 800 逻辑像素、DPR 2，亮色宿主，关闭调光、开启线条增强。按 ultra、off、ultra、off 顺序运行，下面取各模式第二轮。每步推进 16 毫秒。用 `LiquidGlassDebug.captures` 区分新合成帧，累计 `lastCapture.snapshots`，通过 `debugOnRebuildDirtyWidget` 统计构建回调，Stopwatch 记录测试事件与 pump 耗时。

| 路径 | ultra 修前 → 修后 | off 修前 → 修后 |
| --- | --- | --- |
| 展开 14 帧，含恢复玻璃 | 11 → 2 次快照 | 0 → 0 |
| 展开单步耗时中位数 | 5.86 → 4.02 ms | 3.30 → 2.55 ms |
| 设置页 22 帧，含落定 | 3 → 3 次快照 | 0 → 0 |
| 设置页构建回调 | 2465 → 1248 | 2090 → 1023 |
| 设置页首次 pump | 186.4 → 92.7 ms | 152.6 → 88.0 ms |
| 列表上移 16 × 20 逻辑像素 | 16 → 0 次快照 | 0 → 0 |
| 线条增强滑块右移 14 × 12 逻辑像素 | 12 → 0 次快照 | 0 → 0 |

玻璃恢复仍有代价。ultra 展开阶段的构建回调从 228 增至 545，暖机轮最慢一步从 46.7 降至 33.8 ms，但首轮最慢一步从 32.4 增至 71.3 ms。调试环境受首次编译、缓存和主机负载影响，以上用于定位重复工作，不能换算为手机帧率。没有手机或 TV 真机数据。建议真机复核首次展开与落定、连续开合、横竖屏、长列表惯性滚动和滑块实时预览。

## 验证

- 一组 25 个文件，397 项通过，23 项 Windows 专用测试在 Linux 上跳过。新增回归覆盖开关玻璃、动画中途折返、设置页底色和间距、滚动、滑块、按需挂载及返回。既有用例复核了按住返回键跨过转场、保存、菜单锁、翻页和桌面面板。没有执行 Flutter 全量测试。
- Flutter 严格分析、7 个 Dart 文件格式、Git 依赖、版本同步、结构导入、架构依赖、文档索引和差异空白检查通过。
- 在仓库根目录执行以下命令可复跑定向回归。

```bash
flutter test --no-pub --concurrency=3 -r expanded \
  test/features/reader/{reader_exit_integration,mobile_reader_chrome,mobile_reader_picture_sheet,shell_presentation,shell_favorite_notifications,reader_menu_lock,reader_menu_lock_position,brightness,settings_effects,progress_accessibility,progress_navigation,sidebar_binding,sidebar_cleanup_ownership,sidebar_disposal,chapter_navigation_button,platform_effects,eink_refresh,tv_input,gesture_lifecycle}_test.dart \
  test/features/settings/{reader_settings_persistence,reader_side_margin,setting_persistence,custom_settings_persistence}_test.dart \
  test/components/{app_dialog,mobile_side_sheet_round3}_test.dart
```

## 复核两个入口与手机设置间距

- 以远端 `9b4fde42` 为基线。首页和齿轮原已共用 `ReaderSettings`，但齿轮额外指定背景、生成独立的色板，通用浮层还会覆盖脚手架底色。移除这两处覆盖，使用页面自身的 Material 和主题画布。普通浮层保留透明背景，漫画内保留本书模式、独立保存开关、菜单锁、实时预览、裁边和转场期间暂停玻璃采样。
- 在应用蓝色主题下对比页面、顶栏和夜间调光卡片的实际像素。深色时，首页页面及顶栏为 `#0F1114`，卡片为 `#090A0C`。齿轮原为 `#1C1C20` 和 `#111113`，修复后与首页一致。浅色时两入口同为白色页面和顶栏、`#F0F0F0` 卡片。测试比较两个入口的渲染结果，应用代码没有写死这些色值。
- 探索、阅读、外观、本地收藏、应用、网络、关于、调试共用设置页容器。无标题列表顶部留 8，底部另留 16 逻辑像素，已带小标题的分组保留 Prism 标题间距。首页设置列表和 Agent 设置复用首尾留白。独立设置行上下各留 6，成组卡片之间留 12，组内使用原有单物理像素分隔线。应用页分开存储、缓存与数据迁移。外观页分开主页定制，收藏页分开清理操作，画面调节快捷面板分开调光和线条增强。桌面沿用原有滚动顶栏。
- `settings_page_test.dart` 检查外观、应用、网络、调试以及独立卡片的渲染间距。`mobile_reader_picture_sheet_test.dart` 在快捷面板局部坐标测量间距。`reader_exit_integration_test.dart` 从两个真实入口取样并比较明暗主题和强调色，开启本书独立设置后修改调光，核对全局和另一漫画不受影响。
- 复用上方探针复测最终代码。ultra 下展开、设置进场及落定、滚动、拖动滑块分别记录 2、3、0、0 次快照，off 下均为 0。设置进场构建回调分别为 1231 和 1005 次。测试进程中 ultra 滚动单步中位数为 5.62 ms，基线为 5.40 ms，耗时未显示稳定改善。上述数据只支持减少采样和构建工作的结论。
- 严格分析、格式、Git 依赖、导入边界、架构、版本、文档索引与差异检查通过。
- Cloud Linux 定向回归 35 个文件，469 项通过，23 项 Windows 专用测试跳过。未运行全量测试，未在手机或 TV 真机上量测。

```bash
flutter test --no-pub --concurrency=3 -r expanded test/features/reader/{reader_exit_integration,sidebar_binding,sidebar_cleanup_ownership,sidebar_disposal,mobile_reader_chrome,mobile_reader_picture_sheet,brightness,settings_effects,reader_menu_lock,shell_presentation,tv_input}_test.dart \
  test/features/settings/{settings_page,reader_settings_persistence,reader_side_margin,setting_persistence,custom_settings_persistence,explore_settings,favorite_preferences_persistence,app_controls_persistence,application_behavior_persistence,home_layout,local_storage_settings,about_changelog,debug,debug_result_lifecycle,keyword_rules_widget,webdav_settings_persistence}_test.dart \
  test/components/{app_dialog,mobile_side_sheet_round3,mobile_choice,settings_save_host}_test.dart \
  test/agent/{agent_settings_layout,agent_settings_showcase,agent_web_search_settings,agent_model_editor}_test.dart
```
