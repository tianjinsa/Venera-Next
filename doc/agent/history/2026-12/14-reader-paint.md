# 工具栏翻页与阅读设置玻璃下拉

[月目录](README.md) · R10 R11 R12

从 `codex/agent-center-tab` 远端 #77 `cde414335fcc1f8a4fb68d324228073a68bd0017` 开始，修复及回归见 `4d8fee389efb0f0aa4aa74cd700467d6ac55a273`。Cloud Linux，Flutter 3.47.9、Dart 3.13.7、Prism UI `54d965d`，Flutter debug widget test。没有连接 Android 手机或 TV。

## 分页显示工具栏

- 实际选页时，Flutter 离散滑块会插值移动滑块头。即使未传入标签，默认数值指示器仍在 Overlay 中监听位置动画。它可以越过底栏的绘制边界，带动外壳重新绘制。读到收藏状态后又会重新构建一次底栏。
- 显式关闭没有标签的数值气泡，保留离散动画、逐页无障碍语义、方向键和拖动。隔离滑块和手机收藏按钮的绘制，把收藏读完成通知限于按钮。保持画廊、图片预取、页码、工具栏淡入淡出及原有漫画层边界不变。
- 在 `reader_exit_integration_test.dart` 的本地夹具放 12 张 600 × 900 PNG。视口 390 × 800、DPR 2，ultra、线条增强和页码开启，调光关闭。工具栏完全落定后从第 1 页连续滑到第 4 页。分页从 (360,400) 每步左移 28，连续从 (190,655) 每步上移 58。每次拖动 10 步，松手后再推进 56 步，每步 8333 微秒。开关各重复两次，表中用第二次。松手后每 12 步给真实文件读写留出 2 毫秒。
- 临时探针统计 `debugOnProfilePaint` 收到的绘制调用，包括访问可复用的层。下表的画面外层为 `ReaderColorEffects` 对应的渲染对象，底栏为 `ReaderBottomBar`，不含各自独立重绘的子层。控件构建用 `debugOnRebuildDirtyWidget` 计数。

| 模式 | 工具栏 | 画面外层调用 | 底栏调用 | 全树绘制调用 | 滑块构建 |
| --- | --- | ---: | ---: | ---: | ---: |
| 分页 | 关 | 3 → 3 | 0 → 0 | 1526 → 1523 | 3 → 3 |
| 分页 | 开 | 33 → 3 | 33 → 0 | 6938 → 1985 | 6 → 3 |
| 连续 | 关 | 3 → 3 | 0 → 0 | 404 → 401 | 3 → 3 |
| 连续 | 开 | 33 → 3 | 33 → 0 | 5780 → 827 | 6 → 3 |

两种模式都有额外绘制。分页 198 步中有 192 步访问 `RenderSliverFillViewport`，原先有 30 步同时绘制底栏，修复后为 0。分页开栏时，空数值浮层绘制调用由 33 次降到 0 次，画廊图片绘制调用前后均为 11 次，工具栏开关下的玻璃快照均为 0。工具栏打开时新增局部绘制层，停稳时场景从 42 层变为 44 层。连续模式没有分页的吸附过程。本对照能定位重复工作及其与翻页重合的时机，无法仅凭这些计数解释设备上两种模式的全部差异。

## 阅读设置下拉

使用同一夹具的第 4 页。首页路径在上层推入实色的应用设置页，再点击阅读设置，齿轮路径直接从阅读器打开阅读设置。将「夜览模式」移到视口中间，分别点击整行标题和右侧值，每次推进 38 × 16 毫秒。用 `LiquidGlassDebug.captures` 区分合成帧，累加 `lastCapture.snapshots`，用 `tester.layers` 检查场景。表中为第二轮 ultra，整行点击。

| 入口 | 玻璃快照 | 构建回调 | 表单构建 | 绘制调用 | 场景层数 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 首页 | 38 → 3 | 1151 → 416 | 1 → 0 | 4706 → 600 | 52 → 52 |
| 齿轮 | 38 → 3 | 1178 → 495 | 1 → 0 | 4729 → 611 | 87 → 55 |

- 直接点右侧值，两入口修复前后都只取 3 次快照。点整行时，Prism 的 Android 按压水波会持续约 617 毫秒。菜单采样范围已固定，下面的列表仍在产生新的绘制记录，导致快照反复失效。玻璃选项行在所属路由被覆盖时关闭本行的 Ticker，Prism 会清掉残余水波。菜单自身继续执行原来的展开、折射和选择动画。关闭玻璃的对照始终没有快照。
- 单独把齿轮改成不透明全屏，漫画图层退出场景，层数降到 55，整行点击仍有 38 次快照。单独停止下层按压动画，仍有 87 层，快照降到 3 次。保留两处修复。手机齿轮在滑入完成后才隐藏下层，滑出开始前恢复，保留原路由的交互暂停、保存归属和返回手势。桌面、电子墨水及其他局部侧栏沿用旧路径。
- 设置保存守卫原先逐个依赖 `ModalRoute.of`，菜单改变当前路由时会重建整个表单。两个入口都单独传递保存所归属的路由，仅在身份变化时重新绑定。嵌套导航仍使用自己的路由。

## 分段计时

另跑一组不挂绘制和构建回调的计时对照。每个版本使用相同夹具和步进，ultra 下交替先测开或关、先测首页或齿轮，六轮去掉首轮。翻页用 Stopwatch 单独计每次 `tester.pump`，不计发送手势及等待文件读写的间隔。按每次滑动后首次观察到逻辑页变化的那步和其后 10 步分组，每组 15 次选页和 150 个后续样本。菜单首次从点击标题计到第一次 pump 完成，随后计 24 次 pump，共 5 次首次和 120 个展开样本。单位为毫秒。

| 场景 | 首次选页或菜单首步中位数 | 后续步骤中位数 | 后续步骤 P95 |
| --- | ---: | ---: | ---: |
| 分页关工具栏 | 12.07 → 8.26 | 1.01 → 0.76 | 2.16 → 2.16 |
| 分页开工具栏 | 14.02 → 11.59 | 2.57 → 1.12 | 11.65 → 5.22 |
| 连续关工具栏 | 1.74 → 1.27 | 0.49 → 0.23 | 9.40 → 9.14 |
| 连续开工具栏 | 1.56 → 1.44 | 1.40 → 0.83 | 14.04 → 12.19 |
| 首页下拉 | 53.89 → 21.23 | 2.67 → 1.07 | 5.25 → 4.86 |
| 齿轮下拉 | 44.78 → 21.67 | 3.28 → 1.19 | 7.64 → 4.51 |

关闭工具栏的计时也有变化，主机负载与缓存会影响跨进程的绝对值。分页开栏时，选页后 10 步相对关栏的中位数差由 1.56 缩至 0.36 毫秒。选页本身仍比连续模式耗时，且菜单首步还有挂载成本。连续模式部分 pump 没有新绘制。上述数据仅反映测试进程的工作量，不能换算成手机帧率。真机仍需用同一章节、同一显示设置在 profile 模式分别核对 UI 和 Raster 时长、连续慢帧及横竖屏返回。

## 验证

- 两处改动合批运行 48 个 Flutter 测试文件，653 项通过，23 项 Windows 专用用例在 Linux 跳过。覆盖分页滑动和音量翻页、连续滚动、进度条和无障碍、收藏、侧栏生命周期、TV 输入及设置保存。
- 两入口新增回归使用 Android 平台样式、412 × 800 视口。断言下拉有连续的玻璃形变，背景快照为 1 到 6 次，展开时表单不重建。首页取消后不改值，齿轮选择暖色只写当前漫画。等待真实保存和关闭完成后，仍是原画廊、第 3 页，工具栏仍打开。
- Python 脚本测试共 366 项，359 项通过，7 项依赖 PowerShell 的 Windows 检查跳过。改动的 9 个 Dart 文件格式、Git 依赖、版本、结构导入、架构依赖、工具分析、Flutter 严格分析和 Git 空白检查通过。
- Cloud 未跑全量 Flutter 测试或本地打包。Android 构建请求使用 `skip_tests=true`，同一工作流覆盖手机和 TV，并保留工作流要求的静态检查及产物校验。

复跑定向回归和静态检查使用 Bash，在已按仓库要求准备好依赖的环境运行。

```bash
flutter test --no-pub --concurrency=3 -r expanded \
  test/features/reader/{reader_exit_integration,automatic_reader_mode,bottom_actions,brightness,chapter_navigation_button,continuous_input,continuous_owner,gallery_input,gallery_page_continuity,gallery_precache,gallery_rotation,gesture_lifecycle,image_favorite_actions,image_favorite_controller,image_favorite_swipe,mobile_reader_chrome,mobile_reader_picture_sheet,page_layout_settings,progress_accessibility,progress_navigation,reader_menu_lock,reader_menu_lock_position,settings_effects,shell_favorite_notifications,shell_presentation,sidebar_binding,sidebar_cleanup_ownership,sidebar_disposal,slider_navigation,tv_input,volume_controller}_test.dart \
  test/features/settings/{reader_settings_persistence,reader_side_margin,setting_persistence,custom_settings_persistence,settings_page,setting_field,settings_task_presenter,app_controls_persistence,application_behavior_persistence,explore_settings}_test.dart \
  test/components/{mobile_choice,mobile_popup_color,mobile_popup_commit,mobile_side_sheet_round3,app_dialog,sidebar_presentation,settings_save_host}_test.dart
(umask 022 && python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py')
dart format --output=none --set-exit-if-changed $(git diff --name-only cde41433 HEAD -- '*.dart')
dart tool/check_git_dependencies.dart
python3 .github/scripts/release_version.py --check
python3 .github/scripts/check_structure_imports.py
python3 .github/scripts/check_architecture_dependencies.py
(cd tool/code_audit && dart analyze --fatal-infos)
flutter analyze --no-pub --fatal-infos --fatal-warnings
git diff --check cde41433 HEAD
```
