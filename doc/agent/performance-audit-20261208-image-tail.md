# 阅读器网络图片的末字节至首帧优化（2026-12-08）

第四轮基线为 `cbcfa60205141bd032d0da7bbbff3fcf30aa56f4`，工作分支为 `codex/agent-center-tab`。

## 生效路径

`ImageDownloader.loadComicImage` 等待写缓存后发出成图事件。`readImageStream` 收到完整图片后释放订阅，最后一个订阅者等待底层请求清理，随后解码首帧。缓存达到上限时，单张成图可能需要淘汰两百多张小图，每条删除原来单独提交 SQLite。

缓存继续按到期时间从旧到新处理，每轮最多十条，同到期时间沿用行的插入次序。文件删除仍逐个完成，每批已确认缺失或已成功删除的文件只提交一次元数据。删除中途遇到错误时，已完成的前缀仍入库，失败项和后续项保留供重试。异常退出可能在库中留下短批次的缺文件记录，读缓存时按现有文件检查识别为未命中。清理在原队列中结束以后才发布成图，退出依旧等待已接纳的写入和原生请求释放。复用现有表，无需迁移。

## 两轮对照

Linux x86_64、Flutter 3.47.9、Dart 3.13.7、SQLite 3.46.1，使用真实 Rhttp、回环 PNG、Flutter 首帧解码和 overlay 工作盘。预先填入分布在 100 个目录中的 5,000 张 2 KiB 缓存图。回环使用约 443 kB 的 384×384 图。缓存上限分别为 64 MiB 和 10 MiB。连续读取两张邻页作为预取，与前台读图共用缓存队列。每档每轮预热一次并测五次，执行顺序为旧、优、优、旧。调度行为另由阅读器预取回归覆盖。

下表是最后一个网络进度事件到首个解码帧的中位数，单位为毫秒。连续预取的排队位置随回环交付次序变化，两轮都保留。

| 缓存压力 | 连续预取 | 第 1 轮 | 第 2 轮 |
| --- | --- | ---: | ---: |
| 常规 | 无 | 8.681 → 6.809 | 6.226 → 6.009 |
| 常规 | 有 | 8.725 → 9.009 | 12.373 → 9.305 |
| 快满 | 无 | 316.921 → 90.419 | 316.904 → 87.936 |
| 快满 | 有 | 600.209 → 92.925 | 282.145 → 85.679 |

| 快满场景 | 轮次 | 缓存排队 | 执行写缓存 | 其中淘汰 | 最后字节至成图事件 | 末订阅释放 | 解码 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 无连续预取 | 1 | 0.324 → 1.303 | 313.010 → 86.316 | 310.253 → 82.751 | 314.025 → 88.162 | 0.488 → 0.410 | 1.678 → 1.605 |
| 无连续预取 | 2 | 0.301 → 1.240 | 313.348 → 85.291 | 310.807 → 82.058 | 314.676 → 86.062 | 0.499 → 0.428 | 1.738 → 1.567 |
| 连续预取 | 1 | 288.037 → 0.278 | 311.695 → 89.045 | 305.490 → 83.281 | 597.783 → 90.999 | 0.655 → 0.423 | 1.841 → 2.154 |
| 连续预取 | 2 | 0.675 → 0.266 | 277.132 → 80.285 | 272.905 → 76.485 | 278.330 → 80.998 | 0.407 → 0.409 | 2.753 → 2.113 |

每张前台图淘汰约 216–217 条旧记录，SQLite 删除语句从每条一次减为 22 次。最旧行排序耗时约 5–8 ms。独立的直接 Rhttp 读流探针从末字节到适配器完全空闲在快满各组约 0.41–0.47 ms。阅读器的末订阅释放列包含原生 drain；直接探针用于观察脱离缓存后的原生开销。各列分别取中位数。实际显示、栅格帧和手机、TV 存储长尾需在 Android 设备上复测。

## 回归与复跑

105 项定向回归通过，7 项按 Windows 平台或 QuickJS 原生库条件跳过。覆盖同到期记录的最旧优先、批间容量停止、文件删除失败后重试、缓存退出、同 key 订阅和取消、重复预取及压力处理。

用锁定 Flutter 和 Rust 配置准备 Linux 的测试依赖。将生成的 `librhttp.so` 目录和系统 `libsqlite3.so` 目录纳入 `LD_LIBRARY_PATH`，在有索引的真实缓存同类工作盘上设置 `TMPDIR`。云端通过系统 `libsqlite3.so.0` 别名提供 SQLite。

```sh
flutter pub get --enforce-lockfile
RUSTFLAGS='--cfg reqwest_unstable' cargo build --locked --lib \
  --manifest-path packages/rhttp/rust/Cargo.toml
flutter test --no-pub -j 1 -r expanded \
  benchmark/reader/network_image_tail_bench.dart \
  test/foundation/cache_manager_test.dart \
  test/foundation/cache_manager_lifecycle_test.dart \
  test/network/shared_image_requests_test.dart \
  test/network/image_http_lifecycle_test.dart \
  test/features/reader/image_precache_pressure_test.dart
```

在当前分支以同一夹具复跑旧版时，临时还原基线产品源码。下面脚本在干净的目标文件上执行并在退出时恢复改动。

```sh
(
  set -eu
  file=lib/foundation/cache_manager.dart
  git diff --quiet HEAD -- "$file"
  base=cbcfa60205141bd032d0da7bbbff3fcf30aa56f4
  delta=$(mktemp)
  git diff "$base" HEAD -- "$file" > "$delta"
  git apply --reverse "$delta"
  restore_source() {
    git apply "$delta"
    rm "$delta"
  }
  trap restore_source EXIT
  flutter test --no-pub -j 1 -r expanded benchmark/reader/network_image_tail_bench.dart
)
```
