# Agent HTTPS 正文连接复用（2026-12-08）

基于 `203ef4e66ce585bfedfe56639436e1bf94660da9`。`AgentClient.complete` 通过真实 `AgentHttpAdapter` 发送请求体流并解析 SSE。适配器在每次请求重新解析网络配置，具备稳定配置的 HTTPS 流式 POST 可复用该适配器拥有的原生客户端。其余请求继续使用独立客户端。

池最多保留 8 个条目，同条目最多接纳 4 个并行的复用请求。空闲条目按最近使用次序淘汰。全部条目被占用或当前条目达到并发上限时，本次请求使用一次性客户端。缓存键包含 API 端点、模型配置、请求头指纹，以及实际代理、DNS、TLS、超时、HTTP 版本和重定向策略。正文长度变化时继续用同一条连接。认证仍逐请求传递，注册客户端不存储 Cookie。

每次发送使用独立的上传流和原生取消令牌。锁定的 reqwest 只会克隆可重放的正文，Agent 上传保持为不可克隆的流。生产适配器沿用禁用重定向的设置，对已送达服务端的 POST 不做重试或协议回退。原生完成前保留相应客户端，取消、淘汰或关闭分别处理所属任务。

## 生产路径对照

Linux x86_64、Flutter 3.47.9。回环服务器验证夹具 CA，协商 TLS 1.3 和 HTTP/1.1。固定 RTT 档在透明转发层为两个方向各加 20 ms，TCP 建连仍发生在回环。使用真实 JSON 请求和实际 SSE 解析，正文按续轮变为 32,591–32,602 字节。每档重复两组 12 次，前两次用于预热。数据从准备本轮请求计时，各阶段独立取毫秒中位数。

| 额外 RTT | 组 | 连接数 | 对端请求头 | 对端完整正文 | 首字 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 0 ms | 1 | 12 → 1 | 11.440 → 4.701 | 15.539 → 7.556 | 18.375 → 11.308 |
| 0 ms | 2 | 12 → 1 | 8.631 → 3.993 | 10.513 → 6.444 | 13.534 → 9.123 |
| 40 ms | 1 | 12 → 1 | 71.684 → 25.230 | 73.692 → 27.762 | 97.853 → 51.815 |
| 40 ms | 2 | 12 → 1 | 71.449 → 25.012 | 73.448 → 26.862 | 98.448 → 49.836 |

在 40 ms 档，首次连接的首字仍约 96–99 ms。稳定收益来自续轮。夹具包含服务器接收和 SSE 传输，实际模型推理和手机网络切换还需设备端验证。

## 回归与复跑

实测服务端已完整收到 POST 后主动断线，失败请求只送达一次，用户显式发起下一轮后成功。覆盖同源两条实际 SSE 请求中的单路取消、API 端点与认证隔离、热连接时代理/DNS/SNI/证书验证变化、空闲淘汰，以及已有的图片传输和 Agent 协议回归。

Linux 需可用的 `openssl` CLI 和锁定 Rust 构建的 `librhttp.so`。回环夹具会生成并清理临时 CA。

```sh
flutter test --no-pub -j 1 -r expanded \
  benchmark/agent/agent_tls_reuse_bench.dart \
  test/agent/agent_tls_pool_test.dart \
  test/agent/agent_http_adapter_test.dart
```

要在相同夹具重新测量旧版，备份当前适配器，用累计归档中的 `repro/agent-adapter-one-shot.dart` 临时替换。该基线文件来自 `203ef4e`，只增加了测试用的证书设置入口。测试结束时恢复工作树里的实现。

```sh
(
  set -eu
  adapter=lib/features/agent/agent_http_adapter.dart
  git diff --quiet HEAD -- "$adapter"
  backup=$(mktemp)
  cp "$adapter" "$backup"
  restore_adapter() {
    cp "$backup" "$adapter"
    rm "$backup"
  }
  trap restore_adapter EXIT
  cp "$VENERA_REPRO_DIR/agent-adapter-one-shot.dart" "$adapter"
  flutter test --no-pub -j 1 -r expanded benchmark/agent/agent_tls_reuse_bench.dart
)
```
