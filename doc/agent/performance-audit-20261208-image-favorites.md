# 阅读器单页收藏性能优化（2026-12-08）

基线为 `3e0753697e022659d32f7fbdc13937da1a910f63`，工作分支为 `codex/agent-center-tab`。

## 生效路径

阅读器发起单页收藏后，`ReaderImageFavoriteController.collect` 通过捕获的 `ImageFavoriteAccess` 进入 `HistoryManager.accessImageFavorites`。新增路径原来在当前写入准入内查询同一本漫画两次。保存还会先把带完整图片字段的章节树转为 JSON 并重新解码，再逐页查重和重建紧凑存储。

新增收藏现在使用同一份已读取的漫画。仓储用集合保留每个有效章节号和页码的首项，并按原顺序规则排序，直接生成紧凑的章节 JSON。SQLite 表和已有行格式继续沿用。自动封面与手动收藏标记、无效章节错误、空漫画删除、事务和准入顺序继续遵循原规则。取消收藏仍通过既有事务重读后移除。

## 同路径对照

Linux x86_64，Flutter 3.47.9、Dart 3.13.7、SQLite 3.46.1。夹具使用真实历史数据库和正常 WAL 配置。每档是单章已有 100、1,000 或 5,000 个收藏页，其中第一张为自动封面，再新增一张。每轮先预热 3 次，再测 15 次，每次在计时前恢复同一份旧库数据。

反馈时间从调用 `collect` 计至控制器的 `onResult`，包含单页选择、写入准入、提交和通知。主 isolate 同步时间从准入回调开始计至首次异步让出，包含实际 SQLite 读取、解码、变更和保存。下表是交替执行两轮旧版与优化版的中位数，单位为毫秒。

| 已收藏页 | 轮次 | 同步耗时 | 成功反馈耗时 |
| ---: | ---: | ---: | ---: |
| 100 | 1 | 1.872 → 2.419 | 2.386 → 2.993 |
| 100 | 2 | 1.921 → 1.134 | 2.378 → 1.485 |
| 1,000 | 1 | 11.463 → 2.561 | 11.968 → 2.921 |
| 1,000 | 2 | 11.246 → 1.980 | 11.531 → 2.412 |
| 5,000 | 1 | 169.702 → 10.986 | 170.038 → 11.484 |
| 5,000 | 2 | 177.893 → 7.599 | 178.208 → 7.978 |

逐次计数在三档均为两次读取降至一次，保存一直为一次。5,000 页两轮的读取部分分别为 8.447 → 3.821 ms 和 6.442 → 2.766 ms，保存部分分别为 161.060 → 6.177 ms 和 166.140 → 4.764 ms。100 页的两轮变化方向相反。测量终点是控制器回调，手机存储长尾和 Toast 的实际呈现帧仍需真机测量。

## 回归与复跑

优化后 98 项定向回归和 3 项基准通过，覆盖读库次数、去重首项、紧凑字段、原始列表顺序、自动封面、并发排队、旧库替换、失败回滚和阅读器与收藏页的交互。旧版新增用例在读取计数为 2 时按预期失败。最终复跑的 13 项通过，严格定向 Dart 分析、格式和导入边界检查通过。

Linux 测试需要可加载的系统 `libsqlite3.so`。备用云电脑通过任务目录中的 `libsqlite3.so.0` 别名和 `LD_LIBRARY_PATH` 提供该库。

```sh
flutter test --no-pub -j 1 -r expanded \
  benchmark/image_favorites/reader_collection_bench.dart \
  test/features/reader/image_favorite_actions_test.dart \
  test/features/history/image_favorites_repository_test.dart \
  test/features/history/image_favorites_admission_test.dart
```

可在同一 checkout 的干净产品源码上临时换回基线文件，使用同一 benchmark 复跑旧版。脚本退出时恢复原文件。

```sh
(
  set -eu
  actions=lib/features/history/image_favorite_actions.dart
  repository=lib/features/history/image_favorites_repository.dart
  git diff --quiet HEAD -- "$actions" "$repository"
  backup=$(mktemp -d)
  cp "$actions" "$repository" "$backup/"
  restore_sources() {
    cp "$backup/image_favorite_actions.dart" "$backup/image_favorites_repository.dart" lib/features/history/
    rm "$backup/image_favorite_actions.dart" "$backup/image_favorites_repository.dart"
    rmdir "$backup"
  }
  trap restore_sources EXIT
  base=3e0753697e022659d32f7fbdc13937da1a910f63
  git show "$base:$actions" > "$actions"
  git show "$base:$repository" > "$repository"
  flutter test --no-pub -j 1 -r expanded benchmark/image_favorites/reader_collection_bench.dart
)
```
