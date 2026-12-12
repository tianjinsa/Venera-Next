# Agent 发送前持久化、TLS 与 HTTPS 连接池

[归档于 2026-12-08](README.md) · [迁移索引](../../migration.md) · [现行登记表](../../branch-change-register.md) · A03 A05 A07

## Agent 发送前持久化优化（2026-12-08）

- 常规发送在网络请求准备前由四次 SQLite 提交减为两次。两轮控制器发送至气泡发布中位数从 2.60–2.82 ms 降至 1.70–1.90 ms，发布至请求准备从 2.45–2.66 ms 降至 1.65–1.93 ms。
- 89 项 Agent 回归通过，4 项基准按旧、优、优、旧均通过。控件测试的点击至气泡时间随轮次波动，手机实显和网络收益仍需真机验证。[基准与复跑](../../performance-audit-20261208-agent-send.md)。

## Agent 同源续轮 TLS 评估（2026-12-08）

- 真实 TLS 1.3、HTTP/1.1、本地签发 CA 与固定额外数据 RTT。在额外 40 ms 的两轮测试中，12 次请求的连接数由 12 降至 1，续轮首字由约 96–98 ms 降至 51–52 ms。本次提交包含回环基准和接入验证建议。第五轮综合定向验证通过 157 项回归及 4 项缓存基准，3 项按环境条件跳过。[数据、复测和优先级](../../performance-audit-20261208-agent-tls.md)。

## Agent 生产 HTTPS 连接复用（2026-12-08）

- 基线 `203ef4e66ce585bfedfe56639436e1bf94660da9`。真实 TLS 回环在额外 40 ms 数据 RTT 下，12 次续轮的连接数从 12 降至 1，两组首字为 97.853 → 51.815 ms、98.448 → 49.836 ms。
- 覆盖已收 POST 后断线、同源并发取消、配置隔离、容量及六轮相关路径的定向回归。305 项回归通过，8 项按已有平台或原生库条件跳过。18 项独立基准通过。[生产 A/B 和复测](../../performance-audit-20261208-agent-pool.md)。

## 旧登记补充

- 2026-12-08 [Agent 生产 HTTPS 连接复用](../../performance-audit-20261208-agent-pool.md)。A03 的正文流保持逐请求取消，按 API、认证、代理、DNS、TLS 和超时配置复用有界客户端。保留禁用重定向和已送达 POST 的单次派发。实现位于 `lib/features/agent/agent_http_adapter.dart` 与 `lib/network/rhttp_stream_request.dart`，真实回归见 `test/agent/agent_tls_pool_test.dart`。

- 2026-12-08 [Agent 发送前持久化优化](../../performance-audit-20261208-agent-send.md)。A05／A07 发送时会话元数据、消息和附件一起提交，生成前事务保存空助手检查点。保留保存后发布、失败回滚、排队及离线恢复。实现位于 `lib/features/agent/agent_controller.dart` 与 `agent_store.dart`，回归见 `test/agent/agent_images_resources_test.dart` 与 `agent_message_queue_test.dart`。
