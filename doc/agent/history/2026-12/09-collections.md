# 收藏筛选和单条元数据刷新

[归档于 2026-12-09](README.md) · [迁移索引](../../migration.md) · [现行登记表](../../branch-change-register.md) · O06 R01

## 收藏阅读状态筛选优化（2026-12-08）

- 基线 `e307419e8c1923c110037b9d7198c305386ad50a`。完成状态由逐本历史解析改为按来源键查询同一 SQLite 快照，在途进度继续优先。
- 真实 5,000 条收藏的已完成页打开为 257.708 → 171.484 ms、250.878 → 127.556 ms，一条进度更新为 202.523 → 68.851 ms、194.978 → 63.498 ms。
- 283 项定向回归通过。旧手机收藏侧栏用例在基线和候选中均超时。[A/B、其他候选和 Android 采样方案](../../performance-audit-20261208-collection-ui.md)。

## 单条收藏元数据刷新（2026-12-09）

- 基于 `fe68bac`，默认 5,000 条收藏在两组真实页面测试中改标题 165.383 → 78.407 ms、164.984 → 76.117 ms，每次复用其他 4,999 个条目。刷新及排序所有权沿用原代次规则，过渡中再次更新也能取到最终持久化内容。[A/B、测试命令和设备边界](../../performance-audit-20261209-favorite-metadata.md)

## 旧登记补充

- 2026-12-08 [收藏阅读状态筛选性能优化](../../performance-audit-20261208-collection-ui.md)。本地收藏按漫画与来源批量读取历史完成状态，保留在途进度、筛选次序与网格选择。实现位于 `lib/features/favorites/local_favorites_page.dart` 与 `lib/features/history/history_repository.dart`，回归见 `local_favorites_refresh_test.dart`、`history_repository_test.dart` 和 `reader_history_progress_test.dart`。

### 2026-12-09 单条收藏元数据刷新

- O06／R01。收藏事务提交后才发布已存元数据，活动目录原位刷新匹配条目。全部收藏保留原首副本；待完成的加载及批量通知继续使用原代次保护。目录和滚动验证入口为 `test/features/favorites/local_favorites_refresh_test.dart`。[A/B 和回归](../../performance-audit-20261209-favorite-metadata.md)
