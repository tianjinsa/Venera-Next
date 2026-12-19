# 连续列表的翻页、导航过渡与首页图片收藏

2026-12-20 · 第三轮 · R01、O01、O04、O06、A01、A09。起点 `6a25c25ec43ccfdb71fb085e6d7f48312396aa4f`，与当时远端 `codex/agent-center-tab` 一致。保留前两轮的阅读器、Agent 输入区、网格 Hero、顶栏和侧栏改动。本轮不改依赖、构建流程或上游功能。

各项计数和计时来自 Cloud Linux x86_64、Flutter 3.47.9、Dart 3.13.7 的调试测试。组件回放用 `flutter_tester`，动画每步推进 8,333 微秒。时间步长用于对齐动画，无法据此判断设备刷新率。临时测量夹具与正式回归分开运行。

## 历史记录与筛选

`67e280c5031b6d1429f2222bf8a04657f80355fa` 在同一查询内保留类型和 ID 组成的去重索引。新页检查完成后一次更新，读错可用原游标重试，重查只发布当前请求的结果。最后一页释放索引。需要追加时仍复制列表引用以保留旧快照，重复页只推进游标。

每页 60 条，预先生成不重复的历史记录和游标，使用内存服务。读取首批后清零 ID 访问计数，计时追加至末尾。每版预热 3 轮，另测 9 轮取中位数，不含 SQLite、布局与封面。

| 最终条数 | 首批 ID 再读取次数，改前 → 改后 | 追加合计，微秒，改前 → 改后 |
| ---: | ---: | ---: |
| 120 | 180 → 0 | 133 → 98 |
| 1,200 | 6,360 → 0 | 2,389 → 1,046 |
| 6,000 | 45,840 → 0 | 41,910 → 7,133 |

`611493c72a730d2bd800afd84787f178307ef991` 让批量选择、网格和翻页使用同一份可见结果。仅在使用屏蔽规则时保存当前列表每行的筛选输入和结果。旧行仍检查字段及标签内容，避免同源同 ID 的两项互相影响，也能识别标签原地改变。无关设置不再触发整页重建。页面以只读列表存入 PageStorage，删除时替换受影响的页。

- 整个首屏被过滤时没有可见末项，旧界面一直显示加载动画。若前一页可见，下一页全被过滤，前一页末项又会自动请求第三页。两个场景都保留原始屏蔽说明，显示一次请求一页的「下一页」，失败后直接重试同一游标。未知总页数时不自动追到出现内容为止。
- 分页从第 1 页跳到第 3 页再转连续模式，旧请求停在 1、3。改后按 1、3、2、4 请求，展示顺序为 1、2、3、4。游标来源实际只有两页时，跳到第 10 页原本重复请求末尾游标，改后停在第 2 页并可返回。

使用 `benchmark/lists/search_append_bench.dart` 的数据和结果断言，390 × 844、DPR 1、简略布局、3 个关键词及 1 个作者，40 页各 30 项，每页可见 18 项。临时夹具同进程交替使用起点和最终列表代码，其余界面依赖一致，预热 3 对再测 12 对。每次从完成响应至 `idle` 和单次 `pump` 结束，排除网络。累计创建屏蔽匹配数据的次数从 24,600 降至 1,200，最终 720 项可见、480 项隐藏。

| 耗时中位数，毫秒 | 改前 | 改后 | 改后用时更短 |
| --- | ---: | ---: | ---: |
| 第一页 | 25.576 | 25.981 | 6/12 |
| 第四十页 | 8.005 | 7.625 | 8/12 |
| 全部响应合计 | 312.831 | 296.067 | 11/12 |

没有观察到稳定的首屏提速。整页仍需收集连续页、比较元数据并布局可见卡片。

## 动画与交互

- `4b5c148a330d6254d8f022424dd68f462de9478b` 保留导航栏的原始宽度和位移，复用当前布局的侧栏与子导航器。在 700 高、5 个入口、1 个操作的界面上，宽度从 390 依次变到 812、1366、812、390。明暗主题各 64 步，分别统计初次尺寸更新后的动画帧。每种主题中，导航器配置替换 64 → 0 次，页面构建 64 → 2 次，图标构建 525 → 15 次。逐帧核对主区域左边界和底栏显隐。每段第 4、8 步和结束时采样，24 对画面 RGBA 相同。另测 60 毫秒内切回标签，选中高亮从当前宽度折返。
- 同一提交把列表五点动画移到绘制阶段。分别给出 132 × 24、96 × 18、200 × 40 的约束，各回放 144 步。每组动画构建器重建 144 → 0 次，圆点容器重建 720 → 0 次。每 6 步采样一张 2 倍像素图，72 对完全一致，裁切、颜色和原有周期保留。
- `5e952cdbcdb5dcfd7b215ce8228db025267b871e` 将历史检索与当前会话通知分开。1200 × 900 的 Agent 页面包含 96 条当前消息、12 个其他会话，聚焦历史搜索框后输入 12 次，包含逐字输入、无结果和清空。两版合计均返回 34 条，历史面板配置均替换 12 次，消息列表、输入框和展示区各从 12 次降到 0 次。一次回放中输入至推进一帧的中位时间从 58.003 降到 29.261 毫秒。继续使用 SQLite 标题和正文查询，未测大量历史的冷查询延迟。拖动、惯性滚动回归改用重命名触发完整会话通知。
- `6935e8d00cb31ebd2e453afd7ee46296c59fb211` 修复图片收藏模块后面还有其他内容时切换统计直接跳到首页末尾。800 × 600、下方留有 2,000 高的内容，完整可见时外层偏移原来从 0 跳到 1,716.4，修复后保持 0。另在卡片前放 450 高的内容并预留 80 高的浮动底栏，确认最后一行可见。窄屏 280 宽、2 倍文字的标题和分类栏原先各溢出 337 和 25 逻辑像素，调整为按宽度换行，大数字空间不足时条形图另占一行。用 Open Sans 检查 280、320、390、812 四种宽度，按整行确定高度，避免截断底部文字。
- 统计柱条从各自计时改为共用 200 毫秒动画，保留圆角和明暗渐变。600 × 480、20 项，从首次显示开始推进 25 步，活跃动画回调 20 → 1，动画构建器和容器各从 500 次重建降到 0 次。分类不再被固定宽度挤成两行，测试字体下首行上移 23。以首行对齐比较相同的柱条区域，明暗各取第 3、8、15、21、25 步，最大单通道差 1/255。

## 验证与接续

起点或中间实现已复现旧行重复读取、整页屏蔽、跳页缺口、耗尽游标重用、卡片跳页和文字溢出。调试时修正了换查询测试的分页大小和 Dart 循环写法。首个截图夹具等待异步编码时中止，改用 `tester.runAsync` 后重跑完成。最终合并运行以下 78 个文件，812 项通过，无跳过。

```bash
flutter test --no-pub -r expanded --concurrency=3 \
  test/agent/{agent_chat_interaction,agent_context_controller,agent_controller,agent_floating_composer,agent_history_entry,agent_history_scroll,agent_markdown_scroll,agent_mobile_surfaces,agent_model_header,agent_page,agent_queue_view,agent_session,agent_stream_tail}_test.dart \
  test/app_shell/{mobile_tab_scene,summary_presentation}_test.dart \
  test/components/{appbar_controller_lifecycle,comic_display_preferences,js_loading_cleanup,loading_dialog_lifecycle,loading_lifecycle,mobile_collection_ui,mobile_content_surface,mobile_navigation_overlay,mobile_scroll_top,mobile_search_focus,mobile_search_route,mobile_ui,navigation_bar_insets,navigation_bar_lifecycle,navigation_hero_lifecycle,sidebar_presentation,smooth_scroll_lifecycle,tv_navigation}_test.dart \
  test/features/comic_details/{archive_download_dialog,comments_lifecycle,thumbnail_ownership,thumbnail_pages}_test.dart \
  test/features/comic_widgets/{comic_list_lifecycle,comic_list,detailed_reading_progress,keyword_filter_consumers,reading_status_layout}_test.dart \
  test/features/discovery/discovery_pages_test.dart \
  test/features/favorites/{favorite_confirmation_ownership,favorites_display,favorites_view_persistence,local_favorites_refresh,network_favorites_lifecycle,read_later}_test.dart \
  test/features/history/{history_manager,history_progress_description,history_refresh_widget,history_repository,history_retention_change,history_summary_lifecycle,image_favorites_cache_race,image_favorites_manager,image_favorites_repository,reading_stats_layout}_test.dart \
  test/features/image_favorites/{image_favorites_admission_widget,image_favorites_binding,image_favorites_summary_lifecycle,time_filter_widget}_test.dart \
  test/features/search/{mobile_search_option,mobile_search_results,mobile_search_widgets,search_filter,search_persistence}_test.dart \
  test/features/settings/{about_changelog,changelog_document,home_layout,keyword_rules_widget}_test.dart \
  test/features/sync/comic_archive_page_test.dart \
  test/foundation/edge_back_gesture_test.dart \
  test/prime_migration/{comic_blocking,history_page,history_pager,history_pagination}_test.dart
```

本轮 18 个 Dart 文件的格式检查、`flutter analyze --no-pub --fatal-infos --fatal-warnings`、`dart tool/check_git_dependencies.dart`、`tool/code_audit` 中的 `dart analyze --fatal-infos` 和 `dart run bin/self_check.dart` 通过。`.github/scripts/` 下的 `check_structure_imports.py`、`check_architecture_dependencies.py`、`release_version.py --check`、`tests/test_agent_docs.py` 及 `git diff --check` 通过。

没有全量测试、工作流派发、打包或手机与 TV 真机验证。下一轮先看新远端和本次记录。可优先分离测量 Agent 长历史检索在写入后的数据库耗时与界面耗时，或复查阅读器开栏时的图片解码和合成。不要用组件重建次数推断 GPU 耗时或 120 Hz 表现。
