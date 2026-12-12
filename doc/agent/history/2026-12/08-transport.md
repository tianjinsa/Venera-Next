# 图片请求、单页收藏与阅读器首帧

[归档于 2026-12-08](README.md) · [迁移索引](../../migration.md) · [现行登记表](../../branch-change-register.md) · O03 O08

## 图片流式请求连接复用（2026-12-08）

- 基线 `64dddd7a1f9bf090edc8182391c438ff504bc89e`。缩略图和阅读图片使用同源与有效设置匹配的已注册 Rhttp 客户端。保留逐图 Dio 的取消、原生收尾、代理/DNS/TLS、重定向与 HTTP/3 回退；连接池最多保留 8 个可复用条目。
- Linux x86_64 的 24 张同源 HTTP/1.1 回环夹具，实际入口串行连接数从 24 降到 1，TTFB P50 从 5.415 降至 3.748 ms，并发 4 的连接数从 24 降到 4，TTFB P50 从 13.271 降至 12.372 ms。
- 95 项定向 Flutter 回归、2 项性能基准及 4 项 Rust 库测试通过，21 项按已有条件跳过。严格定向分析和导入检查通过。手机和 TV 的 HTTPS 源、链路变化与帧呈现仍需真机验证。[基准与复跑](../../performance-audit-20261208-rhttp.md)。

## 阅读器单页收藏性能优化（2026-12-08）

- 基线 `3e0753697e022659d32f7fbdc13937da1a910f63`。在历史队列中读取一次已有漫画，直接生成紧凑章节 JSON，保留去重首项、排序、自动封面及批量和删除事务。
- Linux x86_64 两轮 5,000 个已有收藏页的主 isolate 同步中位数为 169.702 → 10.986 ms、177.893 → 7.599 ms，控制器成功反馈为 170.038 → 11.484 ms、178.208 → 7.978 ms。100 页结果随轮次波动。
- 98 项回归、3 项性能基准和严格定向分析通过。手机存储长尾及 Toast 呈现帧仍需真机复测。[基准与复跑](../../performance-audit-20261208-image-favorites.md)。

## 阅读器网络图片末字节至首帧优化（2026-12-08）

- 快满时将实际完成的淘汰记录按现有窗口提交，保留容量停止点、失败后重试、成图与原生收尾顺序。两轮末字节到首帧，无预取为 316.921 → 90.419 ms、316.904 → 87.936 ms，有连续预取为 600.209 → 92.925 ms、282.145 → 85.679 ms。
- 105 项相关回归通过，7 项按已有平台或原生库条件跳过。4 项基准按旧、优、优、旧均通过。Android 手机及 TV 的上屏和栅格帧需真机复测。[基准与复跑](../../performance-audit-20261208-image-tail.md)。

## 旧登记补充

- 2026-12-08 [阅读器网络图片末字节至首帧优化](../../performance-audit-20261208-image-tail.md)。缓存按到期时间和插入次序逐个淘汰文件，以原有十条窗口提交已完成的元数据删除。文件删除失败后可重试，缓存、共享请求和退出准入继续遵循原队列。实现位于 `lib/foundation/cache_manager.dart`，回归见 `test/foundation/cache_manager_test.dart`。

- 2026-12-08 [阅读器单页收藏性能优化](../../performance-audit-20261208-image-favorites.md)。新增收藏只读取一次当前漫画，直接写入原有紧凑 JSON。保留首项去重、章节页码顺序、自动封面、事务和历史队列。实现位于 `lib/features/history/image_favorite_actions.dart` 与 `image_favorites_repository.dart`，回归覆盖阅读器动作和仓储格式。

- 2026-12-08 [图片流式请求连接复用](../../performance-audit-20261208-rhttp.md)。常规同源图片 GET 复用原生客户端，各次请求仍独立取消和等待清理。保留动态网络设置、重定向与 HTTP/3 回退。实现位于 `lib/network/rhttp_stream_request.dart` 与 `app_dio.dart`，真实回环回归位于 `test/network/rhttp_image_pool_test.dart`。
