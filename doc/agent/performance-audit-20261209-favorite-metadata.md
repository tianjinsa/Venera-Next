# 默认收藏单条元数据更新（2026-12-09）

基线为 `fe68bac1a0482dd7e0e1079fb7405c07b749eb06`。Linux x86_64，Flutter 3.47.9、Dart 3.13.7、SQLite 3.46.1，真实 SQLite 仓库和收藏页面。夹具包含 5,000 条收藏。默认「全部」筛选从提交一条标题更新开始测量，到真实网格收到更新的条目为止。两组交换 A/B 顺序；每支预热一次、采样五次。时间为毫秒中位数。

| 指标 | 第一组 A → B | 第二组 A → B |
| --- | ---: | ---: |
| 单条标题更新 | 165.383 → 78.407 | 164.984 → 76.117 |
| 打开全部收藏 | 187.700 → 199.524 | 187.902 → 181.510 |
| 每次更新复用的旧条目 | 0 → 4,999 | 0 → 4,999 |
| 已完成筛选下的单条阅读进度变化 | 74.536 → 75.257 | 81.323 → 80.907 |

提交元数据和读取持久化行共用 SQLite 事务。提交后的同步通知携带这条记录。页面在当前目录快照可用时原位替换同一 ID 和来源的条目，沿用排序、过滤、选择及网格滚动状态。聚合页继续展示排序靠前的目录副本。批量通知、正在刷新或加载失败时继续走带代次保护的完整读取。前台仍扫描并复制条目引用，数据库解码缩至单行。

定向组件用例覆盖两种目录下的持久化记录、对象复用、滚动和次序，另覆盖跨目录重复漫画、合并通知后的刷新、详情退出及搜索。Linux 组件耗时用于同机对照；实际 Android 输入到呈现待真机量测。

增加并发刷新回归后的最终版本复测，更新中位数为 81.914 ms，五次均保留 4,999 个旧条目。

## 复跑

Linux 需可加载 `libsqlite3.so`。在已提交且以下生产文件干净的工作树执行，同一夹具测两版。

```sh
(
  set -eu
  set -- lib/features/favorites/favorites_manager.dart \
    lib/features/favorites/local_favorites_page.dart
  git diff --quiet HEAD -- "$@"
  delta=$(mktemp)
  git diff fe68bac1a0482dd7e0e1079fb7405c07b749eb06 HEAD -- "$@" > "$delta"
  flutter test --no-pub -j 1 -r expanded benchmark/lists/collection_ui_path_bench.dart
  git apply --reverse "$delta"
  trap 'git apply "$delta"; rm "$delta"' EXIT
  flutter test --no-pub -j 1 -r expanded benchmark/lists/collection_ui_path_bench.dart
)
flutter test --no-pub -j 1 -r expanded \
  test/features/favorites/local_favorites_refresh_test.dart \
  --name 'metadata keeps|all favorites preserves the first copy|completed view updates|reading-status exclusions|return from details keeps|search follows additions'
```
