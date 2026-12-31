# 详情收藏、作者屏蔽、评论与搜索结果

2026-12-31（UTC） · [R08、R13](../../register/fixes.md) · [O02、O04、O06、O16](../../register/performance.md)

在 `codex/agent-center-tab` 快进至 `1fa34a583c20` 后开始。沿用现有的设置事务、数据库格式、漫画源接口和 Prism 依赖。

## 实现和边界

- `45487317` 手机收藏弹层。原来的拖动条露出了 Prism 的背景，收藏正文另绘 Material 表面。现在整张弹层共用表面色，保留把手、两档高度、键盘避让和返回手势。去掉手机的标题行，新建文件夹跟随本地搜索框，保留网络和本地排序、桌面标题栏。长网络目录名可分两行，完整名称可在提示中查看。目录树和当前漫画所属的文件夹共用一次目录读取，空搜索跳过折叠内容。
- `651b0383` 搜索结果。移除单源搜索的漫画多选、全选、批量收藏和对应的返回拦截。单本菜单、源筛选的多选字段和收藏管理的多选保留。输入框只复用同一词典中已收齐的前缀结果，不复用被数量上限截断的结果。URL 和来源 ID 仍计入原有上限。
- `a2d833ba` 作者屏蔽和详情滚动。作者标签、漫画卡片和设置共用作者写入逻辑。作者匹配去除首尾空白并区分大小写，长按后可解除，说明按最早命中的规则展示。普通标签保持精确匹配。无法区分旧版本误写的规则与手工添加的同名词，因此保留旧关键词。滚动只更新标题和回顶按钮，详情正文保持原实例。
- `0ec1749a` 评论与缩略图。详情评论和回复共用实色路由与标题栏颜色，阅读器独立侧栏保留原主题。评论按页过滤，规则内容相同则复用编译结果，旧词仍按小写子串匹配。章节评论按页更新头像标记和只读快照。头像和独立预览图按屏幕密度限制解码尺寸，原图裁切坐标不变。共享头像登记为 UI，评论过滤登记为漫画源业务文件，未新增跨功能依赖。

## 本地回归

Linux x86_64、Flutter 3.47.9、Dart 3.13.7。依赖首次在线解析未完成，改用本地缓存和原锁文件，执行 `flutter pub get --offline --enforce-lockfile` 与 `dart tool/prepare_prism.dart`。定向回归覆盖 59 个文件。

```bash
flutter test --no-pub --reporter expanded --concurrency=3 \
  test/features/comic_details test/features/search \
  test/features/comic_widgets/{comic_block_persistence,comic_list,comic_list_lifecycle,keyword_filter_consumers,thumbnail_fade}_test.dart \
  test/features/favorites/{favorite_hierarchy,favorite_hierarchy_management,favorite_hierarchy_tv,favorite_folder_browser,folder_creation_presentation,favorites_repository,favorites_manager,folder_name_case,local_favorites_refresh,create_folder_ownership}_test.dart \
  test/prime_migration/comic_blocking_test.dart \
  test/foundation/{keyword_rules,application_preferences,application_behavior_preferences,discovery_preferences,favorite_preferences}_test.dart \
  test/features/settings/{keyword_settings_store,keyword_rules_widget,keyword_display_persistence}_test.dart \
  test/components/{sidebar_presentation,mobile_large_sheet}_test.dart \
  test/features/reader/{comments_controller,chapter_comments_presentation,chapter_reply_lifecycle}_test.dart \
  test/agent/agent_showcase_filtering_test.dart
flutter test --no-pub -r expanded benchmark/lists/search_append_bench.dart
flutter analyze --no-pub
python3 .github/scripts/check_structure_imports.py
python3 .github/scripts/check_architecture_dependencies.py
(umask 022 && python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py')
git diff --check 1fa34a58
```

首次静态分析发现搜索基准仍使用已删入口和异步提示缺少挂载检查。缩略图首轮编译需要显式声明图片提供者类型。320 宽、1.5 倍字号下超长网络文件夹名把本地入口推到可见区外，增加两行上限和完整提示后复测通过。架构检查发现阅读器直接依赖漫画组件，已按现有边界调整并重新核验。

调整文件归属后重跑 59 个文件，共 638 项通过。40 页搜索追加基准通过，每页 30 本，校验 18 本显示和 12 本隐藏。另用临时 Flutter 夹具在 390 × 844 视口下渲染简体中文的深浅色收藏弹层和评论页，四种组合通过。41 个改动的 Dart 文件格式检查、Flutter 静态分析、导入边界、业务依赖、文档和差异检查通过。Python 脚本测试首次因环境默认权限掩码 0077 导致两个 Debian 夹具失败，按项目约定仅对子进程使用 022 后，366 项中通过 359 项，7 项 Windows 命令行测试因缺少 PowerShell 跳过。

## 分段对照

在同一云端 Linux 环境以临时 Flutter 测试夹具、内存 SQLite 和内置简体词典测量。使用 `flutter test --no-pub -r expanded --concurrency=1`，各段以 Stopwatch 预热 3 次后取 11 次中位数，单位为毫秒。每次核对匹配数量。调试环境有编译、调度和缓存波动，数字只用于比较下列负载。

| 负载 | 起点 | 最终复测 |
| --- | ---: | ---: |
| 100 条区分大小写的包含规则过滤 1,000 条评论，每十条命中一条 | 34.151 | 0.648 |
| 1,000 名作者，1,200 本漫画中半数标签命中末条，取第一条原因 | 14.003 | 0.195 |
| 读取同一组 100 条词、100 个选项和 1,000 名作者的快照 200 次 | 30.050 | 4.358 |
| 100 个父目录各含 30 个子目录，重复读取 100 轮 | 1.755 | 0.277 |
| 600 个目录的详情收藏面板读取和归属查询，仅末个目录命中 | 8.962 | 7.957 |
| 从空开始逐字输入 `artist123`，每步至多 201 条 | 20.872 | 5.558 |
| 逐字输入「女主角无匹配」，每步至多 201 条 | 15.858 | 3.470 |

作者查询另取基线实现同进程预热 25 轮，单纯判断命中每组遍历上述 1,200 本 20 次，中位数从 6.883 降至 4.202 毫秒。单独构建 600 个目录的树耗时波动较大，末轮从 2.432 到 3.050 毫秒。未引入复杂的批量 SQL。详情滚动用 390 × 844 的视口和 100 个标签，依次跳到 40、130、50、0，每次推进一帧，9 轮共 36 次。操作区附带重建由 36 次降为 0，去掉前两轮后每轮中位数从 143.257 降至 42.323 毫秒。两倍屏读取 1024 × 1024 的方图，实际头像为 72 × 72，独立预览为 400 × 400，拼图沿用原始提供者。

未跑全量或平台构建，未验证真机帧率、实际网络源和设备峰值内存。
