# 阅读器退场、工具栏淡入与搜索返回键采样对照

[月目录](README.md) · R05 R12 O08 O09

基线为 `codex/agent-center-tab` 的 `bc905b7ed0566db99b5fafc8a80b336b34c53726`。Cloud Linux，Flutter 3.47.9、Dart 3.13.7、Prism UI 54d965d。以下对照只定位重复工作，Android 手机和 TV 尚未实测。

## 同一颗返回键后面有图片经过时

临时探针复用 `mobile_search_results_test.dart` 的数据源和 `reader_exit_integration_test.dart` 的本地漫画。390 × 800 逻辑像素，DPR 2，ultra。全局搜索用 `AggregatedSearchPage`，8 个模拟源，每源 8 项，封面为本地资源。滚动位置从 95 每次加 8，第一张已解码封面的矩形从 (30,38)–(128,174) 到 (30,−82)–(128,54)。16 步都覆盖固定返回键中心 (44,50)。阅读器用 8 张 1080 × 2216 本地 PNG，向左拖动单页画廊，每次 16 逻辑像素。已解码图片左侧从 −15.9 到 −255.9，始终覆盖返回键中心 (30,28)。每步推进 16 ms。每组 3 轮，舍去首轮，取剩余各步中位数。调光关闭，本组开启线条增强。

| 同一玻璃档位 | 返回键所在采样矩形 | 全页玻璃区域数 / 采样矩形面积和（逻辑像素²） | 每轮新图集 | 单步采集 / pump / 离屏输出（ms） |
| --- | --- | --- | --- | --- |
| 全局搜索 | 64 × 64 | 2 / 19096 | 16 | 2.80 / 6.74 / 22.98 |
| 画廊，仅实验时撤掉移动停采 | 106 × 60 | 6 / 30288 | 16 | 2.92 / 5.28 / 30.57 |
| 画廊，基线 | 停采 | 0 / 0 | 0 | 0.03 / 3.71 / 27.92 |
| 画廊，本次 | 停采 | 0 / 0 | 0 | 0.03 / 3.74 / 26.36 |

- `SliverSearchBar` 里的 `MobileGlobalSearchBar` 将返回键和输入框分开。阅读器的返回键和诊断键共用胶囊，还有底栏。两处都经 `MobileToolbarButton`、Prism tonal 按钮和同一类 `LiquidGlassHost`。合成时按位置、变换、相交的绘制记录等决定能否复用。视口平移足以令背景失效。两边都有图像实际经过，返回键不需要自己移动。搜索的 16 步没有重新记录 RenderImage，画廊持续采样实验有 2 次，仍然都要重新合成。矩形含模糊边距，求和未去重。图集还受分辨率、分带和对齐影响，本次搜索图集 136192 像素，画廊 49152 像素。不能只按按钮数或面积推断耗时。
- 临时在项目私有 Prism 副本的 `_capture` 计时，统计整次主机采集，包含同步提交图集，无法按按钮分摊 GPU 成本。用 `LiquidGlassDebug` 和累计新图集数检查复用。测完还原副本。没有修改搜索和 Prism 的交付代码。
- 额外控制实验保持玻璃连续采样。关闭线条增强时，大图和 390 × 800 小图的采集中位数为 2.71 和 1.52 ms。大图用原采样时离屏输出为 25.97 ms，开启线条增强后为 33.23 ms。只改用双线性分别为 21.81 和 30.80 ms。关闭玻璃且关闭增强时，大图也从 21.07 降到 18.95 ms。全屏图像缩放和可选颜色矩阵有独立开销。以上不能证明用户设备的唯一瓶颈。
- `gallery_view.dart` 按 PageView 的滚动状态切换图像采样，只在翻页途中用双线性，取消或停稳恢复原先的 medium。仅缩放时不切换。单图、多图使用原有显示流，保留控制器、图像处理参数和页面状态。没有为翻页增加全屏快照。保留连续翻页停采、80 ms 合并恢复、按住按钮延迟换材质的处理。
- 上下栏共用原先的 180 ms 控制器，改为固定位置同步淡入淡出，保留减弱动画、反向、命中、语义和焦点门禁。15 步展开的 ultra 暖机 pump 中位数 2.23 → 1.44 ms，前 12 步采样都是 0，含落定及其后两步共 3 → 3 次。首次落定的单步 58.26 → 62.94 ms，冷态恢复仍有尖峰。之前 14 步的记录见[阅读器设置](13-reader-settings.md)。

## 退出反馈、转场和收尾

上述画廊使用 `AppPageRoute` 的 300 ms 滑动返回简单书库占位页。与详情和本地入口的 `mobileTransition: false` 一致。该路由不走 Prism 卡片的动画快照。打开工具栏的组先完成一次翻页。退出前提交进度并用未完成的 Future 挂起写入。四组均在保存尚未完成时开始返回，路由移除后保存图标仍可见，随后释放写入并等到指示器消失。真实文件、解码、平台与保存任务仍由原来的会话、窗口和后台保存管理。未改章节加载、错误分类、进度、收尾或转场时长。

Flutter widget test 未收到可用的 FrameTiming。用 Stopwatch 分别记录 requestExit 返回、首次 pump、其后第 1–18 步 pump 和第 19 步移除路由。另在每步之后等待根图层 toImage 输出 780 × 1600，测量合成、软件栅格和读回的额外墙钟时间。这个指标包含测试开销，不能当作 Raster 线程时长，pump 也不等同于 UI 线程帧时间。下表均为修前 → 修后，单位 ms，最后一列是在 36 个中间步骤中超过 16.67 ms 的离屏输出次数。中间步骤的 pump 均未超过该值。

| 增强开启 | 请求返回 | 首次 pump | 首次离屏输出 | 中间 pump | 中间离屏输出 | 移除路由 | 离屏慢步 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 收起 ultra | 2.25 → 1.83 | 17.18 → 33.77 | 28.04 → 4.44 | 2.45 → 2.03 | 23.58 → 6.25 | 7.19 → 7.11 | 25 → 0 |
| 展开 ultra | 1.62 → 2.32 | 17.33 → 61.81 | 29.42 → 5.20 | 4.79 → 2.07 | 24.09 → 7.65 | 6.40 → 6.39 | 25 → 4 |
| 收起 off | 1.69 → 1.90 | 16.23 → 35.74 | 24.96 → 4.65 | 2.22 → 1.94 | 20.21 → 6.99 | 5.52 → 9.09 | 23 → 0 |
| 展开 off | 1.41 → 1.80 | 14.18 → 38.08 | 28.48 → 4.67 | 2.21 → 1.78 | 24.70 → 7.43 | 5.70 → 6.78 | 27 → 0 |

关闭线条增强复测，先测修改版再测基线，各四轮去首轮，表中仍为修前 → 修后。展开时先等翻页完成和解码就绪。ultra 翻页中段的离屏输出中位数从 23.09 降到 16.64 ms，off 从 20.20 降到 16.95 ms。对应的 pump 为 3.56 → 3.86 和 2.11 → 2.24 ms。采样档位切换增加少量构建，收益集中在整帧输出。每组退出动画中段共 54 步，修前仅展开 off 出现 1 步 pump 超过 16.67 ms，修后均未超过。

| 默认关闭增强 | 请求返回 | 首次 pump | 首次离屏输出 | 中间 pump | 中间离屏输出 | 移除路由 | 离屏慢步 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 收起 ultra | 1.79 → 2.28 | 13.80 → 31.84 | 18.99 → 5.99 | 2.04 → 2.09 | 17.84 → 7.94 | 5.29 → 6.45 | 31 → 0 |
| 展开 ultra | 1.42 → 1.91 | 19.57 → 35.96 | 20.40 → 5.93 | 4.36 → 1.61 | 18.22 → 7.78 | 6.59 → 6.22 | 30 → 0 |
| 收起 off | 2.04 → 1.67 | 15.84 → 27.12 | 19.61 → 6.20 | 1.96 → 1.68 | 15.63 → 7.30 | 9.94 → 5.62 | 24 → 0 |
| 展开 off | 1.60 → 1.59 | 15.43 → 28.66 | 19.92 → 5.50 | 1.93 → 1.69 | 16.85 → 7.74 | 6.83 → 7.23 | 27 → 2 |

- 收起 ultra 的退出快照数为 0 → 0，展开 ultra 为 19 → 1。另两组均为 0。四组首次构建回调从 303–315 次降到 146 次。退出时没有发现 RenderImage 逐步重新记录图片的证据。即便图层的绘制记录能沿用，把缩放、着色的画面平移到屏幕仍有合成成本。没有证据把主要开销归因于释放资源或写进度。
- 只在已确认弹出、允许快照、正常动画的手机普通阅读路由使用 Flutter SnapshotWidget，把原视图和玻璃合成到一张临时图，按屏幕分辨率作纯平移，避免再次过滤整张图。未提交退出、减弱动画、电子墨水、TV、桌面、Prism 卡片路由不启用这次快照。保留平台视图回退和尺寸变化时重新取样。保存图标仍在根覆盖层独立更新。
- **首帧代价**。首个 pump 现在包含一次整屏快照，不能把后续离屏输出的降幅外推到第一次反馈。此尺寸按 RGBA8 估算一张图约 4.76 MiB，另有实际渲染器开销，分辨率越高成本越大。真机需用 Android profile 在相同漫画和相同返回目标下分别看冷、暖启动，分开记录输入到首个可见位移、UI 与 Raster 帧、图形内存峰值和释放时刻。特别复核高分屏、快进快出、连续音量翻页、图像加载中返回、横竖屏、带封面的真实详情页和 TV 遥控器。不能据此宣称真机无掉帧。

## 验证

Linux 定向回归 52 个文件，801 项通过，23 项 Windows 专用测试跳过。四组手机退场分别走工具栏返回键或系统返回，检查展开和隐藏时复用控件和原图、滑动阶段不再创建玻璃图集、慢保存跨过路由销毁。覆盖 #265/#266 的真实 QuickJS 备用请求、迟到错误和清理等待，也核对了中途折返、焦点、减少动画、按住按钮、取消翻页、连续翻页与画质恢复。单跑设置拖动时 Linux 默认鼠标滚轮模式会吞掉首个触摸，夹具会先用取消的触摸切换输入模式。临时量测用原生图片就绪或保存图标消失作为等待条件，避免只推进模拟时钟。严格分析、格式、依赖、版本、架构、导入、文档与差异检查通过。未运行本地全量。

```bash
flutter test --no-pub --concurrency=3 -r expanded \
  test/features/reader/{reader_exit_integration,exit_guard,chapter_loader,chapter_request,reader_session,reading_session,history_writer,history_progress,reader_controller,window_controller,platform_effects,platform_effects_controller,volume_controller,gallery_input,gallery_precache,gallery_rotation,gallery_page_continuity,display_image_provider,scroll_aware_display_image,continuous_owner,waterfall_loading_stability,waterfall_controller,gesture_lifecycle,shell_presentation,shell_favorite_notifications,reader_menu_lock,reader_menu_lock_position,chapter_navigation_button,mobile_reader_chrome,mobile_reader_picture_sheet,progress_navigation,progress_accessibility,sidebar_binding,sidebar_disposal,sidebar_cleanup_ownership,brightness,settings_effects,eink_refresh,tv_input,page_layout_settings}_test.dart \
  test/features/settings/{reader_settings_persistence,reader_side_margin,settings_page}_test.dart \
  test/features/search/mobile_search_results_test.dart \
  test/components/{window_shutdown,window_selection_task,background_save,app_dialog,mobile_side_sheet_round3}_test.dart \
  test/foundation/{image_work,photo_view_image_ownership,reader_image_provider}_test.dart
```
