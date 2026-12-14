# 工具栏翻页、分页连翻与阅读设置玻璃下拉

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

## #78 构建前验证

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

## #78 真机复测后的分页连翻

用户确认 #78 的阅读设置页已流畅，分页显示工具栏时快速连翻仍卡。保留设置页改动。以下复测从 `e96b384823b5c910c3dc87ed5876533dc4a43e19` 开始，代码与回归提交为 `a543fa53796dc595309f910aea89255dcb6eeed4`。连续阅读模式与这里的分页连翻分开处理。

### 同章对照

- 沿用上面的 Linux Flutter 环境和本地夹具，12 张 600 × 900 PNG，390 × 800、DPR 2，加载 Roboto 与 Material Icons。手机外观，ultra，页码和线条增强开启，调光关闭，开启翻页动画，预加载 3 张。预先走过第 1 至 11 页并等待图像就绪，回到第 1 页，等工具栏落定。模拟普通触摸阅读，不启用辅助语义。另测动态打开语义、键盘和手动拖动进度。
- 每步 8333 微秒。10 次接连滑动，每次从 (360, 400) 开始，10 步各向左移动 34 逻辑像素，松手推进 10 步，下一次触摸会打断吸附。末尾留 100 步给收尾，检查页面落定、滚动停止并记录实际请求的帧。两种工具栏状态下都是第 1 页到第 9 页，8 次选页。另测每隔 20 步发出一次 `reader.toPage(reader.page + 1)`，10 次命令均到第 11 页，包含动画中断后跳转。
- 计时与构建、绘制计数分开运行。用 Stopwatch 从派发当步输入前计到 `tester.pump` 返回，保留完整输入窗口并计入最后一段实际调度的收尾帧。每 12 步给文件读写留出 2 毫秒，单独等待的时间不计入。不同进程之间宿主负载波动明显，因此另外在同一进程用临时开关同时切换三项优化，交错测量原逻辑与新逻辑、开栏与关栏四种组合。每轮循环移位改变顺序，共九轮，去掉预热轮。开关已移除。
- 表中每轮耗时是各段累计工作时间在八轮中的中位数，各段的中位数不宜直接相加。P95、P99 和慢步次数合并八轮样本，时间单位为毫秒。滑动各组每轮均有 258 次帧请求，含拖动 100 步、松手后 100 步和最后仍在吸附的 58 步。命令组保留 200 步输入窗口，包含没有帧请求的空步。8.33 和 16.67 毫秒仅用于对比工作量，不计为设备掉帧。

| 场景 | 每轮请求帧数 | 每轮耗时 | 步耗时 P95 | P99 | 超 8.33 ms 步数 | 超 16.67 ms 步数 | 最长连续超 8.33 ms 步数 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 滑动关栏 | 258 | 192.1 → 198.2 | 3.60 → 3.75 | 6.17 → 6.89 | 3 → 5 | 1 → 0 | 1 |
| 滑动开栏 | 258 | 255.6 → 192.3 | 3.67 → 3.73 | 8.36 → 6.73 | 22 → 5 | 1 → 0 | 1 |
| 滑动开栏 · 拖动 | 100 | 186.0 → 142.8 | 7.38 → 5.75 | 9.06 → 7.55 | 20 → 5 | 0 | 1 |
| 滑动开栏 · 松手 | 100 | 48.2 → 31.1 | 0.81 → 0.61 | 2.81 → 1.02 | 2 → 0 | 1 → 0 | 1 → 0 |
| 滑动开栏 · 末次收尾 | 58 | 16.0 → 16.8 | 0.55 → 0.53 | 2.67 → 2.64 | 0 | 0 | 0 |
| 命令关栏 | 110 | 144.5 → 133.4 | 6.17 → 5.99 | 8.36 → 8.10 | 17 → 12 | 1 → 2 | 1 |
| 命令开栏 | 155 → 110 | 176.2 → 124.5 | 5.58 → 4.95 | 9.34 → 8.20 | 33 → 15 | 0 → 1 | 1 |

开栏时滑动整段的高耗时步骤主要集中在拖动阶段，松手后也少了重复工作。滑动整段的 P95 基本持平，改善集中在 P99。最后一次吸附的耗时没有明显下降。关栏滑动整段从 192.1 到 198.2 毫秒，不能据此认为所有场景都提速。命令开栏组每 10 次输入少请求 45 帧，回到关栏时的请求数量。个别超过 16.67 毫秒的样本仍然存在。

### 离屏输出

另用独立进程分别测 #78 和最终实现。相同滑动路径，每组交替测三轮，去掉预热轮。在已请求绘制的步骤中每四步取第 1 和第 4 步，根图层构建场景后，计 `Scene.toImage(780, 1600)` 等待图像返回的时间，包含软件栅格、合成和读回，每组共 258 个样本。单位为毫秒。

| 工具栏 | 全部采样步中位数 | 全部采样步 P95 | 拖动 P95 | 松手 P95 | 末次收尾 P95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 关 | 25.12 → 20.43 | 42.61 → 39.29 | 45.20 → 38.49 | 40.17 → 41.94 | 42.61 → 39.13 |
| 开 | 26.27 → 20.60 | 44.81 → 36.39 | 42.18 → 34.97 | 44.05 → 36.61 | 51.16 → 35.54 |

独立进程的开栏与关栏计时一起下降，无法把离屏耗时变化全部归因于工具栏。保留图标阴影与画面颜色处理，未改动真机渲染后端。

### 验证过的重复工作

- 上一轮隔离了进度条绘制，离散滑块仍然为每次选页启动 75 毫秒的补间。现在手机分页下，未直接操作的滑块不显示分段刻度，随选页立即到位。直接拖动、键盘焦点及辅助功能开启时保留原生逐页分段。开启的工具栏全程可见，用户仍能手动关闭，无自动隐藏和定时恢复。
- 在画廊报告选页时开始读当前页的收藏状态。能在下一次构建前完成的读取直接显示结果，避免先禁用收藏键再启用。构建时仍按原有身份绑定和校验，慢读仍显示加载状态，失效与重试路径保持不变。
- 新手势打断上次吸附时，滚动状态可能在同一帧内先停再动。画廊按同一图片和控制器复用当前采样质量的 PhotoView 配置。持续移动用双线性采样，真正停稳后恢复原质量。没有增加位图缓存。
- 以下计数来自 #78 和最终实现各自独立运行的整段对照。临时探针分别使用 `debugOnRebuildDirtyWidget` 和 `debugOnProfilePaint`。底栏整体绘制在 #78 已为零。逐步开启优化时，仅改变进度条与收藏读取就能消除大部分工具栏重复工作，图片控件构建仍为 30 次，复用图片配置后才减少。

| 场景 | 全树构建 | 全树绘制 | PhotoView 构建 | 进度条绘制 | 收藏按钮构建 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 滑动关栏 | 1120 → 958 | 2528 → 2294 | 30 → 12 | 0 | 0 |
| 滑动开栏 | 1824 → 982 | 3760 → 2286 | 30 → 12 | 80 → 8 | 16 → 0 |
| 命令关栏 | 2075 → 2034 | 2055 | 25 | 0 | 10 → 9 |
| 命令开栏 | 2550 → 1700 | 3535 → 1985 | 25 | 100 → 10 | 20 → 0 |

本轮没有 Android 设备。Flutter 测试绑定的 FrameTiming 回调数量与推进的帧数不匹配，存在大量空白时长，无法据此报告 UI 或 Raster 线程帧时长。上述 Linux 调试计时与离屏采样受宿主负载、缓存和软件渲染影响，不能换算为 Android 帧率。仍需在同一台手机、同一章节核对快速拖动、命令连翻和最后一次吸附时的慢帧，尤其是未预热的大图及启用辅助功能的场景。

### 合批检查

- Flutter 58 个定向文件合批，789 项通过，23 项 Windows 专用用例跳过。覆盖画廊预取、快速翻页与缩放、收藏、触摸与键盘、辅助功能、TV 输入、连续模式和 #78 设置页两入口回归。
- 新增手机连续手势用例逐步断言工具栏显示与透明度、页码、滑块值和最终位置，检查滑块绘制次数、未变化的收藏按钮和 PhotoView 构建次数。初版在末尾只推进模拟时钟，真实图片读取尚未结束导致超时。已改为等待图片就绪后单独检查手动收栏。300 页用例核对键盘、动态启用语义和直接拖动。
- Python 脚本测试 359 项通过，7 项缺少 PowerShell 跳过。7 个 Dart 文件格式、Git 依赖、版本、导入结构、架构依赖、工具分析、Flutter 严格分析和 Git 空白检查通过。未在 Cloud 运行全量 Flutter 测试或本地打包。手机和 TV 共用 Android 构建，指定 `skip_tests=true`，工作流仍执行强制静态检查和产物校验。

复跑合批测试时使用仓库指定的 Flutter SDK 和 Bash。静态检查沿用本篇上半部分的命令，把差异起点换成 `e96b3848`。

```bash
flutter test --no-pub --concurrency=3 -r expanded \
  test/features/reader/{reader_exit_integration,automatic_reader_mode,auto_reading_viewport,bottom_actions,brightness,chapter_navigation_button,continuous_input,continuous_owner,current_image_viewport,display_image_provider,eink_refresh,gallery_input,gallery_page_continuity,gallery_precache,gallery_rotation,gesture_lifecycle,history_progress,image_cache_policy,image_favorite,image_favorite_actions,image_favorite_controller,image_favorite_swipe,image_precache,image_precache_pressure,image_selection,mobile_reader_chrome,mobile_reader_picture_sheet,page_layout,page_layout_settings,page_navigation,page_raster_cache,progress_accessibility,progress_navigation,reader_controller,reader_menu_lock,reader_menu_lock_position,scroll_aware_display_image,settings_effects,shell_favorite_notifications,shell_presentation,sidebar_binding,sidebar_disposal,slider_navigation,tv_input,viewport_binding,volume_controller}_test.dart \
  test/foundation/{image_work,photo_view_controller_lifecycle,photo_view_image_ownership,read_image_provider,reader_image_provider,reader_diagnostics}_test.dart \
  test/features/settings/{reader_settings_persistence,reader_side_margin}_test.dart \
  test/components/{mobile_choice,sidebar_presentation,settings_save_host}_test.dart \
  test/prime_migration/reader_color_effects_test.dart
```
