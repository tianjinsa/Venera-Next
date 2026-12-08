# 收藏阅读状态与长对话性能检查（2026-12-08）

基于 `e307419e8c1923c110037b9d7198c305386ad50a`。测试使用 Linux x86_64、Flutter 3.47.9、Dart 3.13.7、SQLite 3.46.1，真实 SQLite 收藏和历史仓库，以及实际 Widget。UI 耗时来自 Linux 测试绑定。

## 已验证并实施

原来的收藏阅读状态筛选逐本调用 `HistoryManager.find`，读取完整历史行并拆分已读章节。5,000 条收藏打开「已完成」或落盘更新一条阅读进度时，都发起 5,000 次完整历史查找。

现在按漫画 ID 与来源类型从同一 SQLite 快照查询完成项，每批最多 400 个键。仍以当前页等于已知末页为完成条件。尚在等待写盘的阅读器快照覆盖已存状态，保留原顺序、选择行为与筛选结果缓存。实际 UI 回归确认一条进度在已完成和未完成之间改变时继续使用原网格。

夹具为 5,000 条收藏和同数历史，每本 120 个已读章节键，半数已完成。每组预热一次并采五次，顺序为旧、优、优、旧。打开终点为真实网格收到正确快照，更新从提交单条变更开始计。单位为毫秒中位数。

| 场景 | 轮次 | 打开 | 单条更新 |
| --- | ---: | ---: | ---: |
| 已完成筛选 | 1 | 257.708 → 171.484 | 202.523 → 68.851 |
| 已完成筛选 | 2 | 250.878 → 127.556 | 194.978 → 63.498 |
| 全部收藏对照 | 1 | 147.101 → 158.636 | 116.387 → 146.429 |
| 全部收藏对照 | 2 | 128.574 → 166.520 | 120.994 → 114.111 |

两轮优化版的筛选均观察到 0 次完整历史查找。按键批量查询命中原有组合主键，无需迁移。

## 候选与排除结果

- **默认全部收藏轻量更新仍是候选。** 5,000 条收藏里改一个标题，网格得到一份新列表，旧的 5,000 个漫画对象保留数是 0，当前加载路径仍按原收藏顺序查询并解码。下一步可先把已提交的单行元数据变更与排序、移动、换文件夹及导入分开处理，再测能否保留其余对象和滚动位置。
- **普通历史从顶部打开与更新整表的假设被该夹具排除。** 5,000 条已有历史，两步都只加载 60 行，未调用全表读取。测量在历史管理器初始化完成后开始。深滚动后的刷新是否重取所有已加载页是独立候选。
- **Agent 来包重建历史侧栏或重解析旧 Markdown 整体的假设被这组复测排除。** 80 个旧对话轮次、101 个会话、正在显示的 200 段长 Markdown，随后注入 12 包。宽屏历史侧栏构建 0 次，手机布局中侧栏收起。宽屏和手机都只重建活动轮 12 次，已存在的 21 个 Markdown 正文组件仍保留 20 个。Markdown 正文构建 13／15 次，外层分块仍构建 260／303 次，可单独试验复用外层组件。
- **Agent 的布局和滚动还有成本。** 宽屏和手机三帧测试泵中位数分别为 68.227 和 67.566 ms，滚动位置通知 12／34 次。12 包对应的 VM 阶段标记累计，宽屏 build／layout／paint 为 120.003／322.452／295.976 ms，手机宽度为 142.496／390.676／276.615 ms。这些为 Debug 测试进程内的组件成本，真机掉帧与呈现时间需另采样。已有收益明确，本轮继续保留缓存快照为候选。[缓存快照对照](performance-audit-20261208-cache-residual.md)

## Android 最小复测方案

在同一手机固定分辨率、刷新率、章节、本地合成图、预取窗口和温度区间。同一 SHA 的 Profile 用于定位，Release 用于呈现验收。每种条件交错取两组，记录实际帧预算、输入到呈现、UI build、Raster 和 SurfaceFlinger FrameTimeline。

1. **Prism 设置入场。** 阅读器停在同一张已解码图片，工具栏可见。玻璃关和超强玻璃各开关设置 10 次，记录齿轮输入到侧栏第一帧和动效结束，核对图片解码或缓存未命中。只对发生超预算的阶段继续分析。
2. **分页和工具栏。** 保持方向、动画时长和缓存预算，工具栏开关各做 20 次相邻页输入，确认实际页码和图片提前量。手机用固定触摸轨迹，TV 用实体遥控方向键复核。现有独立夹具可同时采集 Perfetto 和 Flutter 帧时间。[ADB／Perfetto 采集](../../benchmark/reader/README.md)
3. **Agent 长回复。** 固定本地 SSE 重放和来包间隔，同一份长对话各测贴底、手指按住与上翻停读，采样首字、滚动跟随与 Raster。每组保留原始帧和可见滚动位置。

## 复跑

283 项定向回归通过，最终收藏探针和两个 Agent 布局探针均复验通过。旧手机收藏侧栏用例单独运行，基线与候选均达到 20 秒的进程检查上限，留档作为独立问题。最终复跑的 Agent 组件构建数和保留正文数一致。

Linux 需可加载 `libsqlite3.so`。VM trace 只连本进程的本地 VM Service，采集阶段标记的命令需加 `--enable-vmservice`。

```sh
flutter test --no-pub -j 1 -r expanded benchmark/lists/collection_ui_path_bench.dart
flutter test --enable-vmservice --no-pub -j 1 -r expanded benchmark/agent/agent_long_ui_bench.dart
flutter test --no-pub -j 1 -r expanded \
  test/features/favorites/local_favorites_refresh_test.dart \
  test/features/history/history_repository_test.dart \
  test/features/history/reader_history_progress_test.dart
```

对照时，在当前分支临时反向应用三个生产文件的改动，保留同一夹具。脚本退出时恢复候选。

```sh
(
  set -eu
  set -- lib/features/favorites/local_favorites_page.dart \
    lib/features/history/history_manager.dart lib/features/history/history_repository.dart
  git diff --quiet HEAD -- "$@"
  delta=$(mktemp)
  git diff e307419e8c1923c110037b9d7198c305386ad50a HEAD -- "$@" > "$delta"
  git apply --reverse "$delta"
  restore_filter() {
    git apply "$delta"
    rm "$delta"
  }
  trap restore_filter EXIT
  flutter test --no-pub -j 1 -r expanded benchmark/lists/collection_ui_path_bench.dart
)
```
