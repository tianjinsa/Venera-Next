# 手机阅读器工具栏和设置面板

[月目录](README.md) · [登记表](../../branch-change-register.md) · R10 R11 R12

从远端 `codex/agent-center-tab` 的 `db4fa8647316ef8cd3ed94c455881169ad700fcf` 开始。Cloud Linux，Flutter 3.47.9，Dart 3.13.7，Prism UI `54d965d`。

## 现象与处理

- 工具栏原先由两处 `AnimatedPositioned` 每帧更新 Stack 布局。翻页和面板覆盖会停采，工具栏自身移动却没有。现在上下栏共用 180 毫秒的平移控制器，控件绘制和位置变化分别隔离，快速折返从当前位置继续。保留减少动画、焦点、手势、锁定和原来的玻璃偏好。移动中用同一套控件的底色，静止后恢复玻璃，按住按钮时推迟材质切换。
- 设置页的 300 毫秒滑入已有停采保护，移动中的采样数原本就是零。基线测量显示，关掉玻璃后首帧仍会挂载整页设置。改为先显示本书设置和画面调节，后续分组由 SliverList 按视口加载。已访问的行保留到离开页面，避免滚出屏幕后丢掉保存、预览或重试状态。
- 设置页停稳后，滚动列表和调整线条强度会反复触发返回键背景快照。手机齿轮面板将不透明的固定顶栏放到滚动视口外，给启用玻璃的顶栏单独的合成层，把采样范围限制为 52 逻辑像素高的静态条带。保留玻璃，避免在整页加离屏层。
- 从阅读器打开的手机面板使用统一深色背景，覆盖安全区、顶栏、Material 与 Prism 控件。菜单锁改用设置行，调光与线条增强之间补 12 逻辑像素。检查了条件项、画面、翻页、自动阅读、缩放和末尾显示选项。主设置入口保留应用主题。用中文翻译和 Noto Sans CJK 检查四个滚动位置。用户截图未入库。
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
