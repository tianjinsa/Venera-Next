# 连续翻页保留工具栏、Agent 键盘联动和设置页切换

2026-12-19 · R12、A14、R11。起点 `00297529505f2a35c7cc0cecea7fd2cce02da553`，阅读器 `ea53bb29c0589ae3483ec3d5ff7bdaa6d0cf92fb`，Agent 与设置 `de6e8beb9856ea2318a8990efd7ff8f4c7e2c147`。

## 工具栏开关对照

Cloud Linux x86_64，Flutter 3.47.9、Dart 3.13.7，flutter_tester debug。使用 `test/features/reader/reader_exit_integration_test.dart` 的本地漫画夹具，12 张不同路径的 100 × 150 PNG，DPR 1，显示页码、关闭时钟和电量。每组回到同一起始页，先关栏再开栏，输入相同。统计 `debugOnRebuildDirtyWidget` 的指定组件及收藏查询次数。

- 纵向连续和瀑布流用 390 × 720、Prism standard。夹具中关闭翻页动画，每次音量键后等当前图片就绪，共 6 次。起点和改后、开栏和关栏均逐页到达 2、3、4、5、6、7，历史、页码和滑块同步。每组外壳、亮度层和底栏各从重建 6 次降到 0 次，滑块和收藏查询均保持 6 次。再用进度条跳回第 3 页，保留原视口。
- 同版本打开动画复测。连续与瀑布流从第 1 页开始。分页用 568 × 320、Prism 控件、玻璃关闭，先向左手滑到第 2 页。各发送 6 次音量键，每次推进 6 个 8,333 微秒的模拟步，末尾等动画停稳再采样。两个工具栏状态下得到相同页序，外壳、亮度层和底栏均未重建。分页的画面重绘计数均为 3。这里统计模拟输入与组件工作量，未测设备刷新率、GPU 帧时或功耗。

| 模式 | 关栏页序，末项为停稳页 | 开栏页序，末项为停稳页 | 每组滑块重建 / 收藏查询 |
| --- | --- | --- | --- |
| 纵向连续、瀑布流 | 1,2,2,2,2,2,3 | 1,2,2,2,2,2,3 | 2 / 2 |
| 横向连续，两种方向 | 1,2,2,3,3,4,4 | 1,2,2,3,3,4,4 | 3 / 3 |
| 从左到右分页 | 2,3,3,4,4,5,5 | 2,3,3,4,4,5,5 | 3 / 3 |

同章普通翻页只按需更新当前页、收藏和触摸限制。换章、评论页、进度目标改变，或桌面和墨水屏需要完整刷新时保留原路径。未变更输入频率、翻页动画、图片质量、退出保存或缓存预算。

## 章节定位与输入校验

- 瀑布流保留各章结束位置和章序索引，末章与连续章序直接定位，其他位置按累计图数二分或查章序表。追加只写新槽，前插重算受影响的后缀。另测了纯二分和单独用表的方案，后者 4 章时比起点略慢，未单独采用。可见图片携带章序，命中和长按都校验原图，避免跨组重号选到另一章。变换矩阵只在当次同一视口观测中复用。
- 临时 Dart AOT 探针用 `dart compile exe` 编译起点和候选的 `waterfall_flow.dart` 与 `image_position.dart`。每章 12 张，每轮 2 万次从末尾循环访问最后 24 张，依次取 `imageCount`、`imageRefAt`、`imageIndexOf`、`segmentOfChapter`，累加反查序号和章节图片数。每进程 9 轮去前 2 轮取中位数，六组正反顺序交错后再取中位数。各版本校验和一致。短目录差异接近云端波动，主要收益在长目录。

| 已载入章节 | 起点（毫秒） | 仅用章序表和二分（毫秒） | 保留方案（毫秒） |
| ---: | ---: | ---: | ---: |
| 4 | 0.720 | 0.831 | 0.653 |
| 100 | 10.356 | 1.059 | 0.846 |
| 1,000 | 115.883 | 1.597 | 1.250 |

- 输入请求复用上次目录快照，仍按组逐项校验，避免仅凭对象身份漏掉原地改名或重排。加载请求只在自身冻结的目录里记住最近章号。独立测量快照改动前后，每轮 100 次新建进度请求、与原目标比较并校验原手势，9 轮去前 2 轮取中位数。1,000 章从 9.40 降至 5.94 毫秒，10,000 章从 81.36 降至 51.90 毫秒，均通过 900 次校验。目录仍逐项检查，耗时随长度增长。

## 界面与回归

- Agent 手机夹具 320 × 844、2 倍文字、standard、4 条消息，键盘底部占用依次设为 120、180、240、300，每步 16 毫秒。末段消息列表的组件实例替换次数从 4 降到 0，底部留白随动，贴底与输入框命中保留。控制器有新内容时照常更新。
- 手机设置保持 9 个入口顺序，按 3、4、2 分组。宽屏选中分类可由读屏辨别，切换详情在绘制时平移。1,000 × 780 从外观切到网络，旧版 80 毫秒已处于终点，改后仍在滑入，系统减弱动效时立即就位。检查了浅色、深色、320 宽 1.5 倍文字和宽屏的测试渲染。
- 下列定向回归通过 649 项，Linux 跳过 23 项 Windows 专属用例。另跑临时开启动画对照 5 项和界面渲染 4 项。未执行全量、原生 Windows 窗口或 Android 手机与 TV 真机测试。

```bash
flutter test --no-pub --reporter expanded --concurrency=3 \
  test/features/reader/{reader_exit_integration,waterfall_flow,waterfall_controller,waterfall_loading_stability,continuous_owner,continuous_input,current_image_viewport,shell_favorite_notifications,progress_accessibility,chapter_request,mobile_reader_chrome,shell_presentation}_test.dart \
  test/features/settings/{settings_page,home_layout,reader_settings_persistence}_test.dart \
  test/agent/{agent_chat_interaction,agent_floating_composer,agent_history_scroll,agent_markdown_scroll,agent_stream_tail,agent_history_entry}_test.dart \
  test/features/reader/{chapter_comments_presentation,chapter_navigation,chapter_navigation_button,chapter_image_loader,display_image_provider,gallery_input,gallery_page_continuity,gallery_precache,gallery_rotation,gesture_lifecycle,image_export,image_picker,page_navigation,progress_navigation,slider_navigation,tv_input,reader_menu_lock,exit_guard}_test.dart \
  test/features/settings/setting_persistence_test.dart \
  test/components/settings_save_host_test.dart
```

`flutter analyze --no-pub --fatal-infos --fatal-warnings`、改动文件 `dart format --output=none --set-exit-if-changed`、`dart tool/check_git_dependencies.dart`、`tool/code_audit` 的 `dart analyze --fatal-infos` 和 `dart run bin/self_check.dart` 均通过。另通过 `.github/scripts/` 下的 `check_structure_imports.py`、`check_architecture_dependencies.py`、`release_version.py --check` 和 `tests/test_agent_docs.py`。
