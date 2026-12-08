# 大缓存重开首图性能优化（2026-12-08）

第五轮基线为 `046b4981202f0dc040eb16c549b22fbc11794086`。初扫在后台 isolate 枚举目录，逐文件查索引、统计大小并标记无主文件。原来的 `await file.length()` 会为每个文件发起一次异步 I/O。现用同一后台 isolate 的 `file.lengthSync()` 读取大小，目录流、索引、孤儿复核、期满和容量淘汰沿用同一条序列。

## 真实首图 A/B

Linux x86_64，Flutter 3.47.9、Dart 3.13.7、SQLite 3.46.1。采样盘为云端 overlay。每次启动新建 CacheManager，索引和缓存文件已存在。10,000 个小文件分布在 100 个目录。使用正常缩略图入口 `ImageDownloader.loadThumbnail` 等待首个缓存字节。每组预热一次并采五次，顺序为旧、优、优、旧。表中时间为毫秒中位数。

| 轮次 | 前台库打开与初始化 | 后台初扫及清理 | 前台缓存队列 | 命中查询到首字节 | 启动初扫到首字节 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 0.28 → 0.24 | 460.75 → 127.04 | 460.22 → 126.38 | 3.22 → 3.38 | 465.27 → 131.25 |
| 2 | 0.30 → 0.27 | 398.54 → 137.64 | 398.00 → 137.03 | 2.71 → 3.31 | 401.31 → 141.27 |

队列时间从前台实际调用 `readCache` 到发出缓存键查询。独立后台拆测用同一个已建索引的库，保留目录流与查询，分别比较两种取长度方式。SQLite 时间包含由路径提取查询参数和执行预编译查询，目录时间包含流事件交付。各列独立取中位数。

| 轮次 | 后台 SQLite 打开 | 目录遍历 | 文件元数据 | 路径及 SQLite 查询 | 工作 isolate 总耗时 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 0.45 → 0.45 | 19.59 → 14.86 | 317.14 → 31.37 | 129.54 → 89.98 | 487.54 → 143.41 |
| 2 | 0.43 → 0.39 | 15.43 → 12.38 | 270.68 → 27.69 | 110.48 → 82.72 | 402.98 → 124.83 |

## 前台优先的边界

已验证的命中在取得队列后只需约 3 ms。若直接从启动清理前返回，存在且未到期的最旧文件仍可能随后因超限被淘汰。提前续期还会改变淘汰次序。回归把该键的前台读取排在同一轮扫描之后，再排入另一键的替换和读取，验证先得到被淘汰键的空结果，随后读到新内容并核对余量。

本轮缩短扫描并保留读写队列。覆盖旧库、非唯一目录索引、孤儿删除、缺失记录、容量计量、同键替换、退出和图片请求生命周期。后续可在残余 77–90 ms 的路径和 SQLite 工作上做单独对照。优先读取需要一个可验证的容量上界，并覆盖缓存变更、清理和进程恢复。手机和 TV 的真实文件系统成本及图片首次上屏仍需实机验证。

## 复跑

Linux 需要可加载的 `libsqlite3.so`。需要跑包含真实流式请求的回归时，将锁定 Rust 构建的 `librhttp.so` 纳入 `LD_LIBRARY_PATH`。保持 `TMPDIR` 在同一工作盘，避免将夹具放入内存盘。

```sh
flutter test --no-pub -j 1 -r expanded benchmark/cache/cache_startup_bench.dart \
  --plain-name 'indexed cache reopen breakdown and first image'
flutter test --no-pub -j 1 -r expanded \
  test/foundation/cache_manager_test.dart \
  test/foundation/cache_manager_lifecycle_test.dart \
  test/app_runtime/bootstrap_core_integration_test.dart \
  test/network/shared_image_requests_test.dart
```

在当前分支对照基线时，仅在干净的 `lib/foundation/cache_scan.dart` 上临时反向应用生产差异。脚本退出时恢复候选，基准代码两边通用。

```sh
(
  set -eu
  file=lib/foundation/cache_scan.dart
  git diff --quiet HEAD -- "$file"
  base=046b4981202f0dc040eb16c549b22fbc11794086
  delta=$(mktemp)
  git diff "$base" HEAD -- "$file" > "$delta"
  git apply --reverse "$delta"
  restore_scan() {
    git apply "$delta"
    rm "$delta"
  }
  trap restore_scan EXIT
  flutter test --no-pub -j 1 -r expanded benchmark/cache/cache_startup_bench.dart \
    --plain-name 'indexed cache reopen breakdown and first image'
)
```
