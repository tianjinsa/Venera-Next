# 翻页共用连续阅读的图片流，减少开栏连翻时的离屏绘制

[月目录](README.md) · R12 O07 O09 · [上一轮开关栏对照](14-reader-horizontal-and-turns.md)

`codex/agent-center-tab` 初始工作树干净，从 `db4fa864` 快进 19 个提交至基线 `9706529f478886f41a3f9b64da78d8592bfce369`。本轮产品提交 `d9176b690d72279cfc8b564cddff4747b6e02ee2`。

## 两种模式的实际差别

`c0b5e7c2` 已去掉手机按钮玻璃，工具栏保留用于浅色画面的图标阴影。连续阅读在一个缩放层里移动图片，旧分页为每页维护 PhotoView，还会在选页和邻页解码完成时用 `Picture.toImage` 将静态大图缩放、调色，准备后续直接绘制。快速连翻时，上一页的离屏绘制会与下一次滚动争用渲染资源。

Flutter 3.47.9 的 `lib/ui/painting/picture.cc` 将快照交给光栅线程。使用 Impeller 并有活动 Surface 时，`shell/common/rasterizer.h` 和 `snapshot_controller_impeller.cc` 使用该 Surface 的 AiksContext。`impeller/display_list/dl_dispatcher.cc` 的离屏和屏幕绘制都会调用文字阴影缓存的 `MarkFrameStart` 和 `MarkFrameEnd`。`impeller/entity/contents/text_shadow_cache.cc` 会清除该次绘制未使用的项。只含漫画页的离屏绘制可以使下次开栏绘制重新计算图标阴影。

用下列命令单独测量这个影响。DPR 2，390 × 56 逻辑像素，8 个原有 ReaderChromeAction，加载 Material Icons。逐对轮换直接重画和中间插入不含文字的 4 × 4 快照，插入操作完成后才开始计时。丢弃前 4 对，每组取 60 次工具栏重画并读回的中位毫秒数。无阴影只作实验对照。

```sh
flutter test --no-pub tool/reader_toolbar_probe.dart
flutter test --no-pub --enable-impeller tool/reader_toolbar_probe.dart
```

| 渲染器 | 原样重画 | 插入快照后 | 去阴影重画 | 去阴影插入快照后 |
| --- | ---: | ---: | ---: | ---: |
| Skia | 0.48 | 0.51 | 0.48 | 0.36 |
| Impeller 第一次 | 2.85 | 9.04 | 1.40 | 1.41 |
| Impeller 第二次 | 2.98 | 9.55 | 1.42 | 1.40 |

这组实验说明静止图标的绘制成本也会受中间任务影响。设备的引擎版本、渲染器和驱动会影响结果，仍须用真机确认实际占比。

## 实现与取舍

- 两种阅读模式共用 `ReaderImageFlow`、一个缩放控制器、`ComicImage` 和显示图片流。连续模式保留变长列表。分页保留定长 PageView 的整屏吸附、跨章边界、评论和选页回报。当前图的尺寸、自动阅读就绪和绘制来自同一帧。选中页改变后原位复位，保留已加载的图像。
- 图片能平移时优先交给缩放手势，到边缘后向外滑交给分页。单独封面按图像占用区计算，真正的跨页按整个视口计算。界面文字方向与阅读方向分离。
- 手滑、按键动画和直接跳页从滚动开始暂停生成适屏图，保留已完成结果、在途任务、源图解码及下载预取。移动中未命中时直接双线性绘制原图，在图片上应用颜色矩阵。停稳 180 毫秒后恢复画质，优先准备当前页，再检查最终窗口的邻页。放大期间保留原图，不生成新的适屏图。内存额度、最多三张和压力回收规则保持不变。
- 被动跟页不启动离散 Slider 的额外动画，保留读屏逐页增减、焦点、键盘和拖动。启用辅助功能的两轮测试里，开栏连按的输入或调度步从 288 到 192，关栏为 192。关闭翻页动画后从 120 到 40，关栏为 40。

## 连续输入对照

Cloud Linux x86_64，Flutter 3.47.9，Dart 3.13.7，flutter_tester debug。由 `test/features/reader/reader_exit_integration_test.dart` 的手机夹具派生临时探针。用 `git archive` 读取基线应用和本地 photo_view 的源码，在仓外包配置映射两个包。两版分别断言 PageView 的 PhotoView 祖先数为 0 和 1。

- 从左到右单页，390 × 800、DPR 2、standard、Roboto 和 Material Icons，开页码、关闭时钟电量和语义树。16 张不同路径的本地 1080 × 1620 条纹渐变 PNG，224 MiB 解码额度，全部预解码，预加载 3。按适屏图 16 或 0 MiB、线条增强关或开做四组。先跑旧版、新版，再倒序跑新版、旧版，反转设置组合的顺序。每进程各三轮，去掉第一轮，每组保留四轮，每轮交替先开栏或先关栏。主对照在共享图片流与读屏改动完成后进行，随后补充放大时取消排队任务、滑块端点处理与冷加载回归。
- 每组回到第 1 页，等工具栏和预取稳定。一步推进模拟时间 8,333 微秒。音量键每六步发一次回调，共 24 次。手滑从 (360, 400) 开始，十步每步向左 34，松手后再推进九步，共十次。关闭动画时另发十次音量键回调。两版开关栏分别落在第 13、9、11 页，保留原先打断动画的规则。
- 表中为输入窗口内有输入或请求刷新步骤的宿主耗时 P95，单位毫秒。计时含发送事件和一次 pump。每 12 步让出 2 毫秒给真实事件循环，这段等待不计入。未用截图、调试绘制计数或手机呈现时钟。

| 16 MiB，关闭线条增强 | 旧关栏 | 新关栏 | 旧开栏 | 新开栏 | 开栏超过 8.33 毫秒的步数，旧 → 新 |
| --- | ---: | ---: | ---: | ---: | --- |
| 按键连翻 | 12.84 | 3.62 | 12.62 | 3.95 | 49/384 → 0/336 |
| 快速手滑 | 5.86 | 2.14 | 4.79 | 2.78 | 36/800 → 2/800 |
| 关闭动画按键 | 14.12 | 6.24 | 15.10 | 7.00 | 46/80 → 0/40 |

原版三组输入中每轮分别收到 12、9、10 次显示图更新，新版均为 0。计入输入后再推进 100 步的收尾，开栏每轮累计处理时间中位数分别由 283.3、284.9、210.8 降至 123.6、194.1、80.2 毫秒。停稳后仍有准备适屏图的峰值。

只将适屏额度改为 0，开栏按键 P95 为 4.05 → 3.35，手滑为 2.92 → 2.34 毫秒。只打开线条增强并保留 16 MiB 额度，开栏按键为 14.39 → 3.45，手滑为 5.09 → 2.38。宿主常规步进实验能复现生成适屏图带来的尖峰，未稳定复现旧版开栏总比关栏更慢。图标实验和帧诊断分别补充渲染机制与设备测量。

### 直接画原图的代价

另用同尺寸纯色 PNG，开启线条增强，每三步遇请求刷新时用 `OffsetLayer.toImage` 重放整屏图层并释放结果。Skia 两轮去首轮，开栏八次按键、四次拖动分别采到 12、27 次截图。旧版常命中适屏图，新版中途需要画更多原图。截图等待中位数从 1.65、6.18 增至 7.21、9.01 毫秒。同组连续阅读为 19.14、20.58 毫秒。Impeller 三轮去首轮，十次按键、五次拖动，开栏截图中位数分别为 3.65 → 1.57、1.65 → 0.86 毫秒，连续阅读对照组也有变动。截图本身会插入离屏工作，波动较大，无法据此换算真机帧率。

## 真机复核

在同一设备、刷新率、章节和设置下先预热，打开阅读诊断，按关、开、开、关顺序分别连按音量键和快速手滑，等工具栏淡入淡出结束后再输入。每种输入单独采集，连续模式做同机对照。导出的 `scrollFrameSamples.toolbarChanges` 最多保留 32 次显示状态记录，`byToolbar` 按帧的 vsync 起始时刻归类拖动和吸附期间的 UI 与光栅耗时。状态表示目标显示状态，包含正在淡入淡出的时段。未开启诊断不采样。瞬时跳页可能没有跨帧的滚动阶段，应一并看全局帧记录。

## 验证记录

```sh
flutter test --no-pub --concurrency=3 -r expanded test/features/reader test/prime_migration/reader_color_effects_test.dart test/foundation/{photo_view_controller_lifecycle,photo_view_image_ownership,tv_reader_policy,reader_diagnostics}_test.dart test/features/settings/reader_settings_persistence_test.dart
flutter test --no-pub --concurrency=3 -r expanded --enable-impeller test/features/reader/{gallery_input,gallery_rotation,gallery_page_continuity,gallery_precache,page_raster_cache,progress_accessibility}_test.dart test/foundation/{photo_view_controller_lifecycle,photo_view_image_ownership}_test.dart test/prime_migration/reader_color_effects_test.dart
flutter analyze --no-pub --fatal-infos --fatal-warnings
python3 .github/scripts/release_version.py --check
python3 .github/scripts/check_structure_imports.py
python3 .github/scripts/check_architecture_dependencies.py
(umask 022 && python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py')
dart tool/check_git_dependencies.dart
(cd tool/code_audit && dart analyze --fatal-infos && dart run bin/self_check.dart)
python3 .github/scripts/tests/test_agent_docs.py
git diff --check
git diff --cached --check
```

- 单独封面双击和放大后快速起拖先复现失败，修复后同时覆盖 RTL 界面的四种轴向和反向组合、图片边缘翻页、旋转、缩放复位和评论滚动。混合音量键及手滑的测试核对开关栏两种状态下的页码、滑块、历史和图层复用。
- 第二轮阅读器回归 1,250 项通过，23 项跳过，1 项因切入页的加载动画持续请求帧而等待超时。在 1600 × 2400 冷加载实验中，将等待限为 2 秒模拟时间，计时结束时翻页已完成，真实解码回调返回后加载指示器消失。配置会将预加载数归一到至少一页，直接填 0 无法保证冷加载。测试改为只驱逐目标图，延迟原生首帧，先验证视口已落定，再等待真实图片就绪。三个方向的单页、双页共 6 项复测通过。
- 最后一轮阅读器定向回归 1,251 项通过，23 项 Windows 专用用例跳过，零失败。Impeller 定向 109 项通过。清除连续阅读中静态分析指出的冗余类型检查后，运行 `flutter test --no-pub --concurrency=3 --dart-define=READER_FIRST_VIEW_RUNS=2 tool/reader_first_view_probe.dart test/features/reader/{continuous_owner,current_image_viewport,continuous_input}_test.dart`，29 项通过。首图实验将输出重定向到仓外。
- 同一手机夹具补测 40 张 1080 × 1620 大图，不预先解码全章，解码额度 40 MiB。开始时缓存两张，三步让出 4 毫秒供真实文件回调。切回第 1 页同样要先等真实解码，再等动画稳定。开关栏各发 60 次音量键回调都落在第 31 页，14 次快速手滑都落在第 12 页。四次收尾各保留一个挂载的图片组件、三张适屏图，待解码为零。这里验证落点和加载完成，不计设备性能。
- Flutter 严格分析、32 个改动 Dart 文件的格式、版本同步、结构和架构边界、Git 依赖清单、代码审查工具分析与自检、文档索引和差异检查通过。脚本测试 366 项，其中 7 项跳过。未派发远端全量测试或构建，未在 Android、iOS 或 Windows 真机上验收。
