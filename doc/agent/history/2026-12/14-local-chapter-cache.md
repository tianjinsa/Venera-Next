# 本地章节页序与磁盘缓存超限时的读图耗时

[月目录](README.md) · O03 O08 R12

`codex/agent-center-tab` 起点 `4d4ffff344d55b9cd43cb2649cd506cc4c310216`。本地章节 `f46ded786b25919d46b00b010b6521ff3c558d58`，共享缓存 `cd7c592f224b2fe3470c4322c2bd6225d3f1c183`。Cloud Linux x86_64，Flutter 3.47.9、Dart 3.13.7，系统 SQLite 3.46.1，overlay 工作盘。以下均为 Flutter 调试测试，时间单位为毫秒。

## 本地章节

`LocalManager.getImages` 由阅读器、图片收藏、旧进度迁移和导出共用。原先每次比较都取两次路径末段并重新解析名称。现在和本地封面查找共用 `sortedComicImageEntries`，只为当前目录的有效页构造排序键。代价是临时保存目录项和键，含大量无关文件的目录可能占用更多峰值内存。没有常驻索引。封面、隐藏文件、伪装成图片的子目录仍排除，保留原路径和缺页索引。

真实临时目录与数据库，按种子 412 打乱创建顺序。计时从调用到返回页列表，含查库、枚举、过滤、排序和路径拼接，排除造数、断言、解码和显示。每轮逐项核对页序。原、改、改、原四个进程，每档预热 2 次再测 11 次，每版合并 22 次取中位数。1 ms 定时器记录每次调用内最长回调间隔，含末段，只反映事件循环可用性。

| 页数 | 数字文件名 | 卷号和页码混合 | 混合名最长回调间隔中位数 |
| --- | ---: | ---: | ---: |
| 20 | 5.00 → 2.95 | 4.72 → 2.95 | 2.86 → 2.17 |
| 100 | 6.92 → 3.53 | 11.20 → 3.90 | 7.73 → 2.56 |
| 500 | 24.72 → 6.25 | 54.45 → 7.41 | 45.98 → 4.09 |
| 2,000 | 103.42 → 15.20 | 248.31 → 27.28 | 224.40 → 15.76 |

## 共享缓存

`lib/network/images.dart` 在发布漫画图前等待写缓存。超限时，`CacheManager._checkCache` 先选 10 条，仍超限才改为每批最多 64 条。只选键和路径，用一次 stat 获取文件类型和大小。保持串行删除、到期时间和插入次序、达标即停、出错只提交已完成部分。没改变读写队列、退出等待、缓存上限或表结构。若进程在删除途中被强杀，当前批次最多 64 条记录可能暂时指向缺失文件，后续读取仍按未命中处理。两个改动均可单独回退，无需迁移。

沿用[网络读图夹具](../../performance-audit-20261208-image-tail.md)。5,000 张 2 KiB 文件，回环 Rhttp 下载约 443 kB PNG，预取组连续读两张邻页。每进程各档预热 1 次后取 5 次中位数，原、改、改、原执行两组，再取 4 个进程中位数的中位数。计时从最后一个网络进度事件到首帧解码完成，不含上屏。压力档每图淘汰 216–217 条，删除语句由 22 次减至 5 次。仅合并文件属性查询的试跑在预取组未见稳定改善，下面比较完整改动。

| 容量上限 | 预取 | 原版四轮 | 改版四轮 | 汇总 | 其中淘汰耗时 |
| --- | --- | --- | --- | ---: | ---: |
| 64 MiB | 无 | 11.0 / 10.2 / 14.2 / 15.3 | 10.0 / 11.2 / 14.9 / 8.9 | 12.65 → 10.61 | 0 → 0 |
| 64 MiB | 有 | 17.9 / 16.8 / 16.6 / 24.1 | 19.4 / 16.6 / 13.4 / 17.0 | 17.32 → 16.79 | 0 → 0 |
| 10 MiB | 无 | 278.5 / 218.7 / 210.5 / 223.4 | 177.7 / 126.4 / 120.1 / 119.0 | 221.02 → 123.25 | 205.39 → 112.36 |
| 10 MiB | 有 | 216.7 / 196.1 / 355.4 / 197.4 | 186.0 / 115.5 / 113.2 / 180.2 | 207.05 → 147.87 | 179.49 → 89.44 |

无压力组不经过改动路径，不据此推断提速。预取时请求到达顺序使排队时间波动，收益结论限于一次要清理很多小文件的场景。

## 同版开关栏核对

两项改动合并后复用 [#79 同章对照](14-reader-paint.md#同章对照)的手机分页夹具和操作。临时探针在 `reader_exit_integration_test.dart` 的夹具上计时，使用 12 张预热的 600 × 900 PNG，390 × 800、DPR 2。每进程循环移位交错滑动和命令、关栏和开栏，去掉首轮，各留 8 轮。三个进程共 24 对，每轮 10 次输入，滑动落在第 9 页，命令落在第 11 页。合并步骤取分位数，每步从输入前计至 pump 返回，另累计每次输入至分页位置首次变化的处理耗时，排除另给真实 IO 的等待。每列均为关栏 → 开栏。

| 操作 | 每组步数 | P95 | P99 | 超 8.33 ms | 超 16.67 ms | 首次位移处理耗时 P50 / P95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 滑动 | 6,192 | 4.72 → 4.88 | 9.42 → 9.00 | 78 → 79 | 14 → 12 | 3.15 / 10.18 → 3.18 / 9.24 |
| 命令 | 4,800 | 8.17 → 6.87 | 14.42 → 13.85 | 232 → 178 | 24 → 32 | 10.86 / 23.20 → 10.38 / 26.85 |

按同轮相减，滑动整段额外耗时中位数 +2.24，命令 −9.21。命令开栏超过 16.67 ms 的步骤更多，首移 P95 也更高。没有据此修改工具栏。步骤含模拟时钟，不能当作掉帧或触控到上屏延迟。未连 Android 真机。复核时在同一台 120 Hz 手机同包同章交错开关栏，分别测冷大图和已预热图片，固定每组 10 次相同输入并核对落页，比较 FrameTimeline 展示间隔、错过截止时间的帧数及输入到首个展示变化的 P95。

## 复跑与回归

用锁定依赖及 Linux SQLite、QuickJS、Rhttp、zip_flutter 和 venera_native 测试库。基准单独运行，保留同一夹具，仅对比对应产品文件在起点和改版的内容。临时开关栏探针未纳入产品。

```sh
flutter test --no-pub --concurrency=1 -r expanded benchmark/comic_storage/local_chapter_bench.dart
flutter test --no-pub --concurrency=1 -r expanded benchmark/reader/network_image_tail_bench.dart
flutter test --no-pub --concurrency=3 -r expanded \
 test/features/comic_storage test/features/local_comics \
 test/features/history/image_favorites_provider_test.dart \
 test/features/reader/{gallery_input,gallery_page_continuity,gallery_precache,reader_menu_lock_position,progress_accessibility,progress_navigation,chapter_loader,chapter_image_loader,chapter_request,image_cache_policy,image_precache,image_precache_pressure,image_downloads,reader_images,reader_exit_integration,reading_session}_test.dart \
 test/foundation/{cache_manager,cache_manager_lifecycle}_test.dart \
 test/app_runtime/{cache_settings,comic_covers}_test.dart \
 test/network/{cache,cache_revalidation,cover_validation,image_http_lifecycle,image_config_ownership,image_request_shutdown,image_stream,images,images_lifecycle,shared_image_requests,shared_request_stream}_test.dart \
 test/prime_migration/thumbnail_request_queue_test.dart
```

- Flutter 88 个定向文件，1,309 项通过，31 项 Windows 专用用例跳过。含自然排序与缺页、跨 10 + 64 + 1 个文件停止、重复路径、第二批删除失败重试、共享图片、章节取消、退出和快速翻页。首次严格分析提示测试字符串有两处多余括号，调整断言写法后重跑 5 个相关文件，84 项通过，8 项 Windows 专用用例跳过，未重复计入。
- Python 脚本测试 359 项通过，7 项缺少 PowerShell 跳过。5 个 Dart 文件格式、Git 依赖、版本、结构与架构检查、code_audit 和 Flutter 严格分析、Git 空白检查通过。未在 Cloud 跑 Flutter 全量或本地打包。
