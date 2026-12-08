# 图片流式请求连接复用（2026-12-08）

基线为首轮提交 `64dddd7a1f9bf090edc8182391c438ff504bc89e`，工作分支为 `codex/agent-center-tab`。

## 路径与改动

缩略图和阅读图片未命中磁盘缓存后会走 `AppDio.forImages`。每张图片独立创建和关闭 Dio。原 `rhttp_stream_request.dart` 每次只传 settings，Rust 为每个请求重新创建 reqwest 客户端及连接池。

常规 HTTP(S) 图片 GET 现在按同源与该次实际生效的设置复用已注册的原生 client。注册在并发首批请求间共享。池保留最近使用的 8 个条目，淘汰后等活动请求完成原生收尾才释放。各请求仍使用自己的取消令牌、响应流及 Dio 所有者。代理、DNS、TLS、超时、重定向等参与复用判断，特殊配置与 HTTP/3 重试沿用单次客户端。

## 同源回环对照

Linux x86_64，Flutter 3.47.9、Dart 3.13.7，Rust 1.92.0 编译锁定的 Rhttp（reqwest 0.12.28）。本地 HTTP/1.1 服务器提供 24 个不同 URL 的小 PNG，打开 keep-alive。每个模式在并发数 1 和 4 下预热一次、计五批，交替运行顺序，每批使用新的回环 origin。TCP 数取服务端看到的不同对端端口，TTFB 从请求开始取到第一个非空响应体块。注册对照在计时前创建原生 client，应用入口包含逐图创建 Dio、首个 client 的注册和实际原生流。

原产品下的低层对照确定了原生复用的收益。

| 并发 | 一次性调用 → 已注册客户端 TCP 数 | TTFB P50（ms） | 整批 P50（ms） |
| ---: | ---: | ---: | ---: |
| 1 | 24 → 1 | 2.944 → 1.945 | 90.300 → 67.578 |
| 4 | 24 → 4 | 7.376 → 5.398 | 61.895 → 45.944 |

应用入口的第一次基线与最终源码对照如下。每个连接数在各自五批中一致。

| 并发 | TCP 数 | TTFB P50（ms） | TTFB P95（ms） | 24 张整批 P50（ms） |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 24 → 1 | 5.415 → 3.748 | 7.893 → 5.161 | 145.623 → 101.046 |
| 4 | 24 → 4 | 13.271 → 12.372 | 16.899 → 15.895 | 94.822 → 86.280 |

交替复跑也得到相同的连接数变化。另一轮串行 TTFB P50 为 5.867 → 3.929 ms，并发 4 为 14.174 → 11.052 ms。并发 4 的 P95 在旧版两轮为 16.899、24.831 ms，优化版两轮为 20.340、15.895 ms，主机调度下的长尾仍有波动。真实 HTTPS 源、移动链路、Android 手机和 TV 真机仍需测量。

## 回归与复跑

备齐仓库锁定的 Flutter 依赖和 Linux SQLite 动态库后，以下命令编译本地测量所需的 Rhttp 并运行基准和新增回归。路径相对仓库根目录。

```sh
export RUSTFLAGS='--cfg reqwest_unstable'
cargo build --locked --manifest-path packages/rhttp/rust/Cargo.toml --lib
export LD_LIBRARY_PATH="$PWD/packages/rhttp/rust/target/debug${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
flutter test --no-pub -j 1 -r expanded \
  benchmark/network/rhttp_image_pool_bench.dart \
  test/network/rhttp_image_pool_test.dart
```

使用同一基准重跑旧应用入口时，可在单一 checkout 中临时换回基线的两份网络源文件。命令先核对工作树，退出时恢复两份文件。

```sh
(
  set -eu
  app=lib/network/app_dio.dart
  stream=lib/network/rhttp_stream_request.dart
  git diff --quiet HEAD -- "$app" "$stream"
  backup=$(mktemp -d)
  cp "$app" "$stream" "$backup/"
  restore_sources() {
    cp "$backup/app_dio.dart" "$backup/rhttp_stream_request.dart" lib/network/
    rm "$backup/app_dio.dart" "$backup/rhttp_stream_request.dart"
    rmdir "$backup"
  }
  trap restore_sources EXIT
  base=64dddd7a1f9bf090edc8182391c438ff504bc89e
  git show "$base:$app" > "$app"
  git show "$base:$stream" > "$stream"
  flutter test --no-pub -j 1 -r expanded benchmark/network/rhttp_image_pool_bench.dart
)
```

优化版定向执行基准、新增原生连接回归、`app_dio_lifecycle_test.dart`、`image_http3_fallback_test.dart`、`image_http_lifecycle_test.dart`、`image_config_ownership_test.dart`、`rhttp_redirect_test.dart` 和 `rhttp_stream_callback_test.dart`，97 项通过，其中 2 项为基准，21 项因已有 Windows 或 QuickJS 条件跳过。新增回归覆盖连接与请求头、代理/DNS/TLS 动态切换、无效代理的异常、重定向、独立取消及淘汰期间的活动请求。旧版与优化版的取消对照均可出现 FRB 向已关闭的 Dart 端口投递的提示，回归仍正常结束。严格定向 Dart 分析、格式、导入边界与差异检查通过。

锁定 Rhttp 的四项 Rust 库测试通过，其中三项覆盖取消和回调收尾。
