# 缓存重开路径快照（2026-12-09）

基线为 `fe68bac1a0482dd7e0e1079fb7405c07b749eb06`。Linux x86_64、Flutter 3.47.9、Dart 3.13.7、SQLite 3.46.1 的同一工作盘。10,000 个文件分布在 100 个目录，SQLite 已建有目录与文件名索引。每次新建 CacheManager，由实际 `ImageDownloader.loadThumbnail` 读取到首批缓存字节。每组各预热一次、采样五次；两轮交换 A/B 顺序。超过限额的 30,000 文件另做一组。

| 文件数、轮次 | 后台初扫 ms | 前台排队 ms | 首个缓存字节 ms | 采样 RSS 增量 KiB |
| --- | ---: | ---: | ---: | ---: |
| 10,000、第 1 轮 | 151.36 → 108.05 | 150.63 → 106.51 | 155.40 → 110.93 | 108 → 2,072 |
| 10,000、第 2 轮 | 161.18 → 99.89 | 160.06 → 99.10 | 166.59 → 103.63 | 116 → 2,076 |
| 30,000、回退 | 460.21 → 461.92 | 459.41 → 461.12 | 464.72 → 469.38 | 316 → 268 |

每列为五次采样所得中位数。RSS 以每次起点为基准，在前台定时器每 4 ms 读取进程驻留大小，取观测最大值，包含工作 isolate 与其他进程内活动；可能漏掉短于采样间隔的峰值。两轮 10,000 文件的额外 RSS 增量约 1.9 MiB。完成扫描后的实际命中查询与首字节仍约 3–5 ms。

扫描任务用最多 20,000 条记录构造临时路径集合，依然逐文件取长度、遍历目录，一个真实文件按路径计量一次。超限或索引使用非二进制字符串排序时用既有逐文件预编译索引。扫描期间发现另一 SQLite 连接已经提交则用原查询路径重扫。前台读写仍经过同一队列，清理前再次核对孤儿路径归属；同键替换、缺失和过期记录、容量淘汰、关闭收尾由原流程处理。回归新增扫描结束到清理之间出现有效归属的场景。

结果适用于当前 Linux 文件系统和进程内首字节终点；Android 手机和 TV 的文件系统耗时、上屏时间与内存需要设备实测。

## 复跑

使用同一工作盘下的 `TMPDIR`，Linux 需可加载 `libsqlite3.so`。在已提交且扫描生产文件干净的工作树，用同一新版夹具对照。

```sh
(
  set -eu
  run() {
    flutter test --no-pub -j 1 -r expanded \
      --dart-define=VENERA_CACHE_REOPEN_ONLY=true \
      --dart-define=VENERA_CACHE_FILE_COUNT="$1" benchmark/cache/cache_startup_bench.dart
  }
  file=lib/foundation/cache_scan.dart
  git diff --quiet HEAD -- "$file"
  delta=$(mktemp)
  git diff fe68bac1a0482dd7e0e1079fb7405c07b749eb06 HEAD -- "$file" > "$delta"
  run 10000
  run 30000
  git apply --reverse "$delta"
  trap 'git apply "$delta"; rm "$delta"' EXIT
  run 10000
  run 30000
)
flutter test --no-pub -j 1 -r expanded \
  test/foundation/cache_manager_test.dart \
  test/foundation/cache_manager_lifecycle_test.dart \
  test/app_runtime/image_loading_shutdown_test.dart \
  test/network/shared_image_requests_test.dart
```
