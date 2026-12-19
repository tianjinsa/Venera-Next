# 漫画网格追加、历史日期与收藏侧栏动效

2026-12-19 · R01、O01、O06。起点 `53cad01007adffdb52dba0a8b2afcd4618198049`，网格和历史 `cb3c43d05780109372266a1d54f9d1264830399c`，顶栏、标签和手机侧栏 `82b14019b4f652a813b1e52cf541f957db112b46`。

## 漫画列表追加

网格在筛选后按对象逐项比对已有前缀。前缀不变时沿用已有 Hero 编号，只给新增条目分配编号。每个条目用各自的编号定位元素，避免同源同 ID 的两项映射到同一块封面。替换、前插和重排仍按来源、ID 和出现顺序匹配。追加时仍会复制列表和检查前缀，有屏蔽规则时仍按原设置筛选。

Cloud Linux x86_64，Flutter 3.47.9、Dart 3.13.7，`flutter_tester` debug。临时夹具使用预先生成的漫画，每次追加 60 条，共 12 次，网格关闭二次过滤，检查原有 Hero 序列和全部编号唯一性。下表两组测量口径不同。

| 起始条数 | 屏外旧条目读取 sourceKey 次数，改前 → 改后 | 12 次数据刷新合计中位数，微秒，改前 → 改后 |
| ---: | ---: | ---: |
| 60 | 12,600 → 0 | 959.5 → 42.5 |
| 1,200 | 53,640 → 0 | 3,381.5 → 99.5 |
| 5,000 | 190,440 → 0 | 12,421 → 361 |

- 读取次数取自 390 × 844、DPR 1、简略模式的真实网格，每次追加前清零计数，统计该次追加前已存在且索引不小于 40 的条目。包括布局在内的单次 `pump` 耗时有波动，1,200 条组的中位数从 28.96 毫秒升至 37.42 毫秒，另外两组下降。为核对这次波动，又在同进程内对两个版本交替复测。
- 独立计时仅包含创建 `SliverGridComics` 配置和调用各版本的 `SliverGridComicsState._refreshComics`，首批载入和生成输入快照都在计时外。每轮调换测量顺序，预热 6 轮再测 20 轮，取中间两项的均值。未计入布局、元素查找、绘制或图片解码。

同进程复测保持同一套界面依赖，依次测 1,200、60、5,000 条。每个长度预热 2 对再测 10 对，逐对交换两个版本的先后。每轮对 12 次追加中的后 9 次 `setState` 至 `pump` 结束取中位数，表中汇总 10 轮的中位数。短列表没有稳定提速。两组长列表多数轮次用时下降。环境预热程度不同，只在同一行内比较。

| 起始条数 | 改前，毫秒 | 改后，毫秒 | 改后用时更短 |
| ---: | ---: | ---: | ---: |
| 60 | 6.168 | 6.565 | 5/10 |
| 1,200 | 12.555 | 10.006 | 7/10 |
| 5,000 | 7.526 | 5.935 | 8/10 |

## 历史、顶栏与动效

- 历史页网格前只有一个固定吸顶栏，直接按当前滚动位置取行，避免拖动时按上一帧的位置显示日期。详细和简略布局都用 240 条逐日记录，拖动 65、42、−70 逻辑像素，分别推进 16 毫秒。起点两种布局都曾显示旧日期，改后每一步都更新。另测按住滑块 3 秒、2 倍文字、拖到底部、取消及更换控制器。60 条记录没有选中项时打开搜索，末尾 20 条的 ID 读取从 20 次降到 0 次。
- 下列工作量回放每步 8,333 微秒，截图单独采样。滚动条用 390 × 844、顶部留白 52、内容高度 12,000，稳定显示后每次向下 80，共 120 步。外层重建和上箭头组件替换各从 120 次降到 0 次，两个版本滑块位置误差都小于 0.001 逻辑像素。显隐、拖动和内容高度改变时仍更新。
- 390 × 844、顶部安全区 24，普通顶栏、收藏搜索顶栏和全局搜索栏分别在 Prism standard 和关闭玻璃两种设置下，从 0 滚至 80 再回到 0，每步 4。用 `debugOnRebuildDirtyWidget` 统计，六组各自的顶栏重建均从 38 次降到 0 次，两个全局搜索组的 `EditableText` 也从 38 次降到 0 次。各组高度保持 76。输入、焦点、控制器、安全区和桌面阴影另有回归。
- 8 个标签，由第一个切至第二个再返回，单程线性 300 毫秒，各采 38 步。首个 `ClickInkWell` 实例替换从 76 次降到 2 次，标签内绘制探针累计从 608 次降到 16 次。逐步检查最近项颜色。另在 4 个标签上回放偏移 0、0.15、0.3、0.49、0.5、0.8、1、0.7、0.3、0，两版逐帧 RGBA 相同，相邻帧均有变化。
- 手机侧栏使用 Prism standard 和 100 项列表，入场和退场各从第一步后再采 28 步。每程中面板 `Material` 和把手的实例替换各从 28 次降到 0 次，左缘坐标与原二次曲线一致。改变宽度时仍重新布局。另在入场 60、140、230、350 毫秒和退场 70、140、230 毫秒对比明暗主题各 7 张 390 × 844 截图，10 张完全相同，剩下 4 张仅下方圆角边缘有差异，每张最多 12 个像素、单通道最大差 3/255。停稳后画面完全相同。

## 验证范围

下列 44 个文件的 422 项回归通过。初次回归中本地收藏测试未找到 SQLite，指向环境已有的共享库后通过。一批测试因拖动回调级联表达式的编译错误中止，修正后重新执行了全部所列用例。未改项目依赖。

```bash
flutter test --no-pub --reporter expanded --concurrency=3 \
  test/components/{app_scrollbar_lifecycle,smooth_scroll_lifecycle,mobile_scroll_top,mobile_side_sheet_round3,mobile_collection_search,sidebar_presentation}_test.dart \
  test/prime_migration/history_page_test.dart \
  test/features/favorites/{local_favorites_refresh,favorite_folder_browser,folder_creation_presentation}_test.dart \
  test/foundation/edge_back_gesture_test.dart \
  test/features/comic_widgets/{comic_list,comic_list_lifecycle,keyword_filter_consumers,thumbnail_fade,reading_status_layout,detailed_reading_progress}_test.dart \
  test/features/favorites/{network_favorites_lifecycle,read_later,favorites_display}_test.dart \
  test/prime_migration/{history_pager,comic_blocking}_test.dart \
  test/components/{mobile_collection_ui,mobile_folder_sheet_widgets_round3,comic_cover,context_menu}_test.dart \
  test/components/{appbar_controller_lifecycle,mobile_search_focus,mobile_search_route,mobile_search_morph_round3,mobile_ui,mobile_popup_color,mobile_popup_commit}_test.dart \
  test/features/search/{mobile_search_widgets,mobile_search_results,mobile_search_option}_test.dart \
  test/features/discovery/discovery_pages_test.dart \
  test/features/comic_details/chapters_test.dart \
  test/features/image_favorites/{image_favorites_admission_widget,time_filter_widget}_test.dart \
  test/features/history/reading_stats_layout_test.dart \
  test/features/settings/{settings_page,about_changelog,changelog_document}_test.dart
```

改动文件的 `dart format --output=none --set-exit-if-changed`、`flutter analyze --no-pub --fatal-infos --fatal-warnings`、`dart tool/check_git_dependencies.dart`、`tool/code_audit` 中的 `dart analyze --fatal-infos` 和 `dart run bin/self_check.dart` 通过。`.github/scripts/` 下的 `check_structure_imports.py`、`check_architecture_dependencies.py`、`release_version.py --check`、`tests/test_agent_docs.py` 及 `git diff --check` 通过。

仅验证云端逻辑、组件行为和软件渲染。未跑全量测试、GitHub Actions、平台打包或手机与 TV 真机测试。模拟步长不能验证 120 Hz、GPU 帧时或功耗。
