# 图片缓存启动初扫性能优化（2026-12-08）

基线为 `83c95b17b139c419670726b49ffb735683120a02`，工作分支为 `codex/agent-center-tab`。先核对了[上一轮全项目排查](performance-audit-20261201.md)和[分支登记](branch-change-register.md)。阅读器工具栏翻页、齿轮滑入期间的玻璃采样、Agent 首段显现与跟随滚动、大收藏和设置快照都已有定向优化。

## 首图生效路径

`bootstrap_core.dart` 启动 `CacheManager.start()` 后继续启动界面。第一个可见缩略图经 `ImageDownloader.loadThumbnail` 调用 `CacheManager.readCache`，在同一队列等待初扫、孤立文件清理和过期处理。读取命中后直接发出字节，未命中才继续解析图片配置及请求网络。

原库仅按 `key` 建索引，而初扫逐个文件按 `dir` 和 `name` 查询归属。初扫现在在自己的 isolate 上为旧库幂等建立非唯一复合索引，复用一条存在性查询。初扫保留逐文件计量和归属规则，管理器继续在删除孤立文件前复查归属。旧库可以保留多个指向同一文件的键。标记过期、缺文件记录处理、容量检查、续期和队列交接沿用原有入口。

## 可重复对照

同一台 x86_64 Linux 云电脑使用 Flutter 3.47.9、Dart 3.13.7 和仓库锁定依赖。基准在临时目录写入 1,000、5,000 和 10,000 个小文件，分布在 100 个目录。每档预热一次，然后测五次首次打开和同库重开，取中位数。计时从 `CacheManager.start()` 起，到初扫完成和实际 `ImageDownloader` 发出第一份缓存图片字节。单独重复执行建索引语句计量首次迁移成本。

```sh
flutter test --no-pub -j 1 -r expanded benchmark/cache/cache_startup_bench.dart
flutter test --no-pub -j 1 -r expanded \
  test/foundation/cache_manager_test.dart \
  test/foundation/cache_manager_lifecycle_test.dart \
  test/prime_migration/thumbnail_request_queue_test.dart
```

相同基准文件在修改前运行得到基线。基准不访问真实源站，磁盘和文件系统元数据已预热。耗时覆盖实际目录遍历与缓存队列，手机存储冷读、图片解码、首帧呈现和 UI／Raster 帧预算仍需真机验证。

Flutter 基准使用宿主机 SQLite 3.46.1。下表单位为毫秒，箭头左侧为原分支，右侧为索引版。建索引一列单独计量迁移语句。

| 文件数 | 旧库首次启动初扫 | 旧库首次启动至首字节 | 同库重开至首字节 | 建索引 |
| ---: | ---: | ---: | ---: | ---: |
| 1,000 | 145.24 → 80.75 | 146.38 → 81.86 | 144.70 → 87.56 | 0.39 |
| 5,000 | 1,404.64 → 331.65 | 1,405.71 → 332.70 | 1,372.24 → 318.23 | 2.01 |
| 10,000 | 4,848.60 → 710.92 | 4,849.68 → 712.13 | 5,045.00 → 652.35 | 3.59 |

旧源码的三档基准均完成，新增迁移回归在 `EXPLAIN QUERY PLAN` 返回 `SCAN cache` 处按预期失败。修改后 24 项通过，其中 3 项为基准、21 项为缓存和封面队列回归。严格定向静态分析、Dart 格式和导入边界检查通过。迁移回归覆盖旧库、多键同路径、孤立文件和过期清理、缺文件记录、同库重开及启动时排队的首个读取。

原源码对照可在提交后的同一 checkout 用以下命令重跑。脚本先确认扫描文件的工作树内容与 HEAD 一致，退出时恢复该文件。

```sh
(
  set -eu
  scanner=lib/foundation/cache_scan.dart
  git diff --quiet HEAD -- "$scanner"
  backup=$(mktemp)
  cp "$scanner" "$backup"
  restore_scanner() {
    cp "$backup" "$scanner"
    rm "$backup"
  }
  trap restore_scanner EXIT
  git show "83c95b17b139c419670726b49ffb735683120a02:$scanner" > "$scanner"
  flutter test --no-pub -j 1 -r expanded benchmark/cache/cache_startup_bench.dart
)
```

本次备用云电脑已有 `libsqlite3.so.0`，通过任务目录中的 `libsqlite3.so` 别名和 `LD_LIBRARY_PATH` 运行。常规 Linux 开发机可用系统 `libsqlite3-dev` 提供的加载名。

Linux x86_64 上另用 Python 3.12.16、SQLite 3.53.1 做了三次独立对照。它用真实临时文件和单线程队列串起 SQL 初扫与首读，提供机制对照。

| 文件数 | 原首读 | 首次建索引后首读 | 有索引重开首读 | 建索引 |
| ---: | ---: | ---: | ---: | ---: |
| 1,000 | 45.84 ms | 8.35 ms | 8.34 ms | 0.53 ms |
| 5,000 | 1,099.59 ms | 44.40 ms | 40.75 ms | 2.46 ms |
| 10,000 | 3,578.29 ms | 78.91 ms | 74.30 ms | 4.73 ms |

## 下一轮候选

1. **大缓存初扫剩余时间。** 1 万条已经建索引的缓存重开，首字节仍约 652 ms。先用 Android 手机上的同一缓存快照拆出目录枚举、文件元数据读取、清理与真正首图上屏。若仍主要卡在初扫，再验证有界文件 I/O 或是否可安全提前处理前台读取，覆盖过期、清理、重写和退出顺序。
2. **Agent 连续发送到首段字节。** `AgentHttpAdapter.fetch` 每次调用一次性的原生请求入口。Rust 在没有客户端引用时创建新客户端。用可控 HTTP／TLS 对照首轮和同源续轮的 TCP 连接数、请求发出和首条 SSE 时间，覆盖 DNS、代理切换和取消后再决定是否复用连接。
3. **Agent 点击发送到气泡出现。** `AgentController.send` 同步写会话和带附件消息，随后组装上下文并保存助手占位。用长会话、普通消息和带附件消息分别记录点击至气泡帧、SQLite 写入、历史组装和传输开始，先确定实际占用再考虑合并事务。
4. **阅读器打开设置时的 UI 与 Raster 帧。** 旧回归已确认齿轮滑入暂停玻璃采样。用固定 120 Hz Android 设备按同一本书、同玻璃档位分别采首开和重开，记录触点到首帧、UI／Raster P95 与错过 VSync 的帧，优先排查仍出现的长帧。
5. **冷缓存缩略图首批显示。** 现有测试已确认同 key 合并、限并发与取消行为。初扫成本下降后，用固定延迟与分块的本地图片服务器拆出排队、响应头、首批字节、解码和首次上屏，再判断瓶颈在网络还是栅格路径。
