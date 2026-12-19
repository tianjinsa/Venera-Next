# Agent 长历史检索与连续阅读的位置、预读和章节提示

2026-12-20 · 第四轮 · A09、O07、R12。起点 `78a1840fafaf1915368fddfd2fdea7282e6c1dde`，与开始时远端 `codex/agent-center-tab` 一致。继续使用前三轮的历史面板局部通知、阅读器工具栏与图片工作队列。依赖、构建脚本和上游功能均未变动。

以下实测来自 Cloud Linux x86_64、Flutter 3.47.9、Dart 3.13.7 的调试测试。临时夹具与正式回归分开运行，样本只衡量指定操作。未测量手机或 TV 的帧时间、内存及 GPU 开销，不能据此判断 120 Hz 表现。

## Agent 历史

`28f5fd93e42caea6dd431f3e515f36c1fdbb5a32` 保留 SQLite 的标题、正文、大小写和通配符匹配规则。根据全量列表决定是否在后台检索，达到 128 个会话或估算存储 2 MiB 即使用只读连接。阈值用于避开小库的线程启动成本，大附件也计入估算，即使正文较短也可能启用后台检索。过滤成单个结果后仍按全量数据决定。在途查询最多一个，排队的输入只处理最新值，清空、删除、重命名和关闭不会被旧结果覆盖。等待时保留原列表，暂停旧结果的指针、焦点和辅助操作，失败后可以重试。主动写入后的同步刷新继续沿用原有流程。

用临时数据库生成 1,000 个会话，各 10 条消息。每条重复 64 次 `reader UI test. `，末条加入公共词，每条带会话序号。每个样本先对最后一条做一次保存检查点，交替执行原先的同步 `store.conversations` 和新控制器入口。预热两对再取 11 对中位数，单位为毫秒。记录调用返回与结果可用两个时刻，不含界面布局。连续输入同一轮事件内依次提交 `c`、`co`、`com`、`comm`、`commo`、`common`、`common-token`，验证最终只发布一次。

| 查询 | 原同步查询 | 新调用返回 | 新结果可用 |
| --- | ---: | ---: | ---: |
| 无匹配 | 14.388 | 0.183 | 15.845 |
| 命中全部会话 | 27.676 | 0.175 | 31.852 |
| 命中一个会话 | 15.627 | 0.152 | 16.169 |
| 连续输入 7 次 | 198.685 | 0.291 | 60.186 |

单次查询等待结果略有增加。收益集中在输入线程更早返回，以及连续输入时省去中间扫描。没有改数据库结构，也没有新增全文索引或在内存中保留完整正文。

同次改动让单项选择只增减本次会话的字节数，刷新结果时重新核对可见 ID 与大小。1,000 个会话、390 × 844、DPR 1 下，长按第一项至动画结束，按下标读取会话的次数在普通列表从 1,013 次降至 13 次，手机面板从 1,012 次降至 12 次。全选和确定删除仍按当前结果顺序处理。

`b0f9ce31a2bb3b059ca0fc5cd8bc42a3a93e1d4f` 修复宽屏历史侧栏在 240 宽、两倍字号下多选操作向右溢出 47 个逻辑像素。标题行可随文字增高，操作空间不足时换行。回归覆盖选择、重试、筛选后的大小、按钮边界和删除目标。

## 阅读器

`6ebf76fd2fcd79c70e776afd32f3094a46d051de` 修复保留同一视图、图片从 3 张换成 8 张后，预读第 5 张访问旧标记列表越界。标记跟随图片列表和任务归属。瀑布流按起止页、首章及导航版本识别重复预读范围，前插、追加和跳转可继续补齐。单个在途解码复用原任务，保留并发限制、过期任务取消和原生资源清理。

连续列表原来先由滚动控制器匹配一次归属，再由视图重复一次。本次改为先同步归属再通知视图，缩放、图像尺寸改变和显式导航仍可主动同步。只有一张列表时直接使用它的滚动位置。模拟 20 次位置通知加首次挂载，读取公开行边界的次数从 21 次降至 0 次。远距离跳转短暂出现两张列表时仍按边界匹配，测试覆盖交接与退出。

单独回放预读不能证明整体提速。固定 200 张本地图片、前读 16 张，重复 10,000 次同一范围检查，中位用时从 6.474 降到 0.286 毫秒。单个在途请求采用相同的长地址，重复提交 2,000 次，记录缓存键读取从 20,000 次降到 6,000 次，实际只开始一次加载。分进程测量完整位置处理时结果有波动，改用下面的同进程配对。

将起点与修改后的连续视图、滚动控制器、预读器置于同一测试进程，其他依赖一致。800 × 600，取两种本地 PNG 各生成 200 项，等待可见图就绪，确认两份已发布边界相同。每次批量重放 500 次位置通知，核对当前页。交替先后顺序，预热 4 对再测 15 对。不含图片读盘、手势采样、布局或实际绘制。

| 图片 | 原中位用时，毫秒 | 新中位用时，毫秒 | 新版用时更短 |
| --- | ---: | ---: | ---: |
| 40 × 80 | 16.470 | 15.625 | 11/15 |
| 40 × 4 | 34.845 | 28.678 | 12/15 |

`fe36a73bc4f1130f88c906fbb1c1d290a2435454` 将章节按钮的位移改为独立绘制，保留 180 毫秒过渡、安全区、立即撤销交互及减弱动画设置。在 800 × 600、右侧留 12、底部留 26 的场景，每步 10 毫秒，前 9 步阅读容器布局和绘制次数均从 9 降至 0。中途收起再反向展开，核对按钮位置和点击范围。跨章提示由滚动控制器直接驱动绘制，连续 20 步、每步 8 像素，提示文字组件替换从 20 次降至 0 次，末端填满。保留原有拖动距离、文字和图标。

Material、Prism 实色、Prism 标准玻璃三种配置分别比较 390 × 640、DPR 1 的渐变背景，右侧留 9、底部留 23，依次显示、收起到一半、反向显示、收起。每 30 毫秒采样，共 63 对画面，RGBA 一致。这是测试渲染器结果，真机玻璃合成成本仍需设备核验。

## 验证与接续

复现了预读越界、大字号溢出、多选整表遍历和重复布局。调试阶段修正了单项列表模式的类型、测试中替换首项的写法以及同进程夹具的布局方向。最终代码分组复测后集中运行以下 52 个文件，601 项通过。另按名称运行 23 项阅读器集成测试，覆盖翻页、工具栏、音量、滑块、章节悬浮操作和阅读画面交接。两个命令没有重复计数。

```bash
flutter test --no-pub -r expanded --concurrency=3 \
  test/agent/agent_{history_entry,history_search,history_scroll,page,chat_interaction,mobile_surfaces,images_history_page,storage_tools,controller,context_controller,session,queue_view,message_queue,glass_dialogs,text_files_page,images_resources,text_files,stream_tail,floating_composer,model_header}_test.dart \
  test/features/reader/{continuous_owner,continuous_input,waterfall_flow,waterfall_controller,waterfall_loading_stability,image_precache,image_precache_pressure,image_downloads,gallery_precache,gallery_page_continuity,scroll_aware_display_image,display_image_provider,image_cache_policy,auto_reading_viewport,current_image_viewport,reader_controller,chapter_navigation}_test.dart \
  test/features/reader/{chapter_navigation_button,chapter_swipe_indicator,reader_menu_lock,reader_menu_lock_position,mobile_reader_chrome,shell_presentation,shell_favorite_notifications,information_overlay,progress_accessibility,progress_navigation,chapter_menu,volume_controller,tv_input}_test.dart \
  test/features/settings/{changelog_document,about_changelog}_test.dart
flutter test --no-pub -r expanded test/features/reader/reader_exit_integration_test.dart \
  --name 'phone gallery keeps its toolbar|taps, volume, slider|animated repeats share|loading final image|one long image|phone strip keeps|cached page turns retain|floating action|floating callbacks|old floating viewport|old gallery ready|phone toolbar stays|reduced motion switches|new look-ahead raster|prepared gallery slides'
```

本轮 16 个 Dart 文件格式检查、`flutter analyze --no-pub --fatal-infos --fatal-warnings`、`dart tool/check_git_dependencies.dart`、`tool/code_audit` 目录的 `dart analyze --fatal-infos` 和 `dart run bin/self_check.dart` 通过。`.github/scripts/` 下的 `check_structure_imports.py`、`check_architecture_dependencies.py`、`release_version.py --check`、`tests/test_agent_docs.py` 及 `git diff --check` 通过。

没有本地全量测试、打包或发布。构建以交付时核对的最终分支 SHA 和 GitHub Actions 链接为准。后续先对比真实设备上大附件、小正文的检索等待与输入帧时间，再决定是否细分后台查询阈值。阅读器可按开栏、关栏分组采集连续翻页解码和合成数据，保留当前手势与视觉效果。
