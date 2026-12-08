# Agent 同源续轮 TLS 连接复用评估（2026-12-08）

基于 `046b4981202f0dc040eb16c549b22fbc11794086`。当前 `AgentHttpAdapter` 将有效设置传给一次性 Rhttp 请求。此基准比较该传输方式与同设置下已注册的 Rhttp 客户端，使用真实 Agent 请求体构建与 SSE 解析、32,585 字节的固定 POST 负载。每组发送 12 次，请求逐次完成，每次使用独立的取消令牌。两种模式交替测量两轮。

本地服务验证真实 TLS 1.3 和 HTTP/1.1，请求端仅信任夹具生成的 CA。固定延迟由双向透明 TCP 转发向 TLS 字节各加 20 ms。这里计为额外 40 ms 的数据往返，内核 TCP 建连仍在回环。服务器无模型推理。统计从发起 Rhttp 请求到服务端收到请求头、完整 POST 正文和首个 SSE 文本，去掉前两轮请求后取中位数。在 Linux x86_64 和 Flutter 3.47.9 测量。

| 额外 RTT | 轮次 | 12 次连接数 | 服务端收头 | 服务端收完整正文 | 客户端首字 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 0 ms | 1 | 12 → 1 | 8.406 → 2.532 ms | 11.024 → 4.356 ms | 13.956 → 5.993 ms |
| 0 ms | 2 | 12 → 1 | 6.343 → 2.342 ms | 8.127 → 4.253 ms | 10.033 → 6.377 ms |
| 40 ms | 1 | 12 → 1 | 70.022 → 24.077 ms | 72.093 → 26.548 ms | 95.835 → 52.134 ms |
| 40 ms | 2 | 12 → 1 | 71.447 → 24.304 ms | 73.625 → 27.313 ms | 97.773 → 50.645 ms |

加设 40 ms 时，首轮首字仍约 93–98 ms，收益出现在同源续轮。候选值得进入生产接入验证。本提交只有测量夹具和记录。需要验证主模型请求完成、收到终止事件后停止读取、取消后再发、连接失效、动态代理/DNS/TLS 配置，以及移除连接池条目时正确释放。以每个请求独立取消为回归门禁，并验证不可用连接下 POST 的重试行为，防止重复发送。

第六轮的常用入口已经接到真实生产适配器。复跑本页原始传输夹具时从本轮提交取出对应源码。[生产适配器对照](performance-audit-20261208-agent-pool.md)

```sh
RUSTFLAGS='--cfg reqwest_unstable' cargo build --locked --lib \
  --manifest-path packages/rhttp/rust/Cargo.toml
(
  set -eu
  probe=$(mktemp benchmark/agent/agent_tls_transport_XXXXXX.dart)
  trap 'rm "$probe"' EXIT
  git show 203ef4e:benchmark/agent/agent_tls_reuse_bench.dart > "$probe"
  flutter test --no-pub -j 1 -r expanded "$probe"
)
```

Linux 需可用的 `openssl` CLI 与可加载的 `librhttp.so`。夹具在临时目录签发证书并在结束后清理。

## 后续优先级

1. 接入 Agent 同源续轮复用，先完成取消和断线复测，再在真实 TLS、代理和设备网络切换下复测。
2. 拆开大缓存扫描余下的路径处理和 SQLite 查找成本，试验是否可减少逐文件查询。依据现有淘汰规则评估前台读取的可行容量上界。[缓存重开对照](performance-audit-20261208-cache-reopen.md)
3. 阅读器翻页工具栏、玻璃特效下的设置入场、Agent 流式文字与自动滚动先在 Android 手机和 TV 采集输入至呈现时间、UI 与 Raster 帧及预取状态。先定位掉帧阶段，再调整相应动画。
