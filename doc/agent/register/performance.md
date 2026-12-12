# 迁移保留的性能与数据约束（O01–O10）

[登记表索引](../branch-change-register.md) · [迁移与验证](../migration.md)

| 编号 | 必须保留的行为 | 实现与回归入口 |
| --- | --- | --- |
| O01 | 历史首批 60 条后台分页，稳定时间/ID/类型游标，整库搜索、跨页选择/删除，过期查询结果丢弃 | `lib/features/history/history_paging.dart`、`history_pager.dart`、`history_page.dart`；`test/prime_migration/history_pagination_test.dart`、`history_pager_test.dart`、`history_page_test.dart` |
| O02 | 封面按卡片尺寸解码；有效封面不补查详情；无效封面去重、限并发及失败冷却；过滤/更新保持图片状态；无关键盘/标签变化复用配置；共享列表保持占位与成图的尺寸，异步冷加载首帧短渐显，内存与磁盘命中直接呈现 | `lib/features/history/history_image_provider.dart`、`lib/components/image.dart`；`test/prime_migration/history_page_test.dart`、`test/network/image_config_ownership_test.dart` |
| O03 | 缩略图最多 6 并发，同 key 合并、失败冷却 30 秒；消费者全部取消时撤销排队；保留流式进度和原生清理；连续磁盘读取有限并行，普通落盘从交付路径移出并设置积压上限。坏图按实际键和字节清理，临时失效在共享任务内有限重试，网络封面可见后校验。 | `lib/network/thumbnail_request_queue.dart`、`lib/network/images.dart`、`lib/foundation/cache_manager.dart`；`test/prime_migration/thumbnail_request_queue_test.dart`、`test/network/shared_image_requests_test.dart`、`test/foundation/cache_manager_test.dart`；`test/components/comic_cover_test.dart`、[首绘回放](../performance-audit-20261211-thumbnail-paint.md) |
| O04 | 作者名称与 author/artist 标签精确匹配。列表用不可变快照检测任意命中，规则原地修改后更新快照。关键词统一按字段、边界和大小写编译，精确标签用索引，文字用 AC 自动机，可按运行时 Unicode 数据折叠大小写 | `lib/features/comic_widgets/comic_blocking.dart`、`lib/foundation/keyword_filter.dart`，`test/prime_migration/comic_blocking_test.dart`、`test/foundation/keyword_rules_test.dart` |
| O05 | 收藏、历史、本地漫画、稍后再看、追更和 Agent 展示不按关键词/作者隐藏；发现/搜索继续过滤；独立扫描收藏用于调规则 | R00、R08、R09；`test/features/comic_widgets/keyword_filter_consumers_test.dart`、`test/agent/agent_showcase_filtering_test.dart` |
| O06 | 无关键盘/阅读设置不重查全列表；收藏默认展示不逐本查历史，已读筛选缓存；查询/搜索/选择所有权及追更 generation 门禁保留。不重复消费顶部安全区，侧栏搜索定位输入框，目录缓存按修订失效。 | R01；`lib/foundation/context.dart`、`lib/features/favorites/local_favorites_page.dart`；`test/features/favorites/local_favorites_refresh_test.dart`、`favorite_updates_service_test.dart`、`favorite_folder_browser_test.dart` |
| O07 | 取可用内存的 1/16，按 32 MiB 分档，上限 192 MiB 并受 TV 上限约束。前台每 30 秒复查，低读数可降档，有额外余量才逐档回升。压力时降至最多 32 MiB 并取消主动预解码及排队订阅，可见图片继续显示。冷却后可用内存达到 640 MiB 时可在低档恢复单张预解码。后台暂停检查。正常预算下分页预解码最多两并发，连续／瀑布流串行，每视图最多准入四个请求，原生收尾后归还名额。保留进入当前页的解码，按方向调整相邻窗口。退出 1 秒后收缩，重入取消旧收缩并继承现有额度 | `lib/features/reader/image_cache_policy.dart`、`image_precache.dart`、`gallery_view.dart`，`test/features/reader/image_cache_policy_test.dart`、`image_precache_test.dart`、`image_precache_pressure_test.dart` |
| O08 | 最后进度、前台时长准确提交；控制器/计时器/监听清理、旧回调门禁和任务所有权有效；返回后由原会话后台收尾。章节等待、单页失败与重试留在阅读器内，保留续读定位和退出守卫。 | R05、R12；`lib/features/reader/reading_session.dart`；`test/features/reader/reader_exit_integration_test.dart`、`reading_session_test.dart`、`test/features/reader/shell_presentation_test.dart` |
| O09 | 线条增强及强度、暗色/暖色/红色夜览；黑线不变浅、纸白不提亮；评论可跳过增强而保留夜览；实时调整不重置缩放/进度 | `lib/foundation/reader_preferences.dart`、`lib/features/settings/reader_appearance.dart`；`test/prime_migration/reader_color_effects_test.dart`、`test/features/settings/reader_settings_persistence_test.dart` |
| O10 | 历史后台读取与保存互不阻塞；WAL 快照、恢复前等待读取；主键 `(id, type)` 保留 Next 全部扩展列及每日时长事务；Pica 跨库导入临时 DELETE 后恢复 WAL，失败保留数据 | `lib/features/history/`、Next 导入/恢复队列；`test/prime_migration/history_pagination_test.dart`、`test/features/history/history_repository_test.dart`、`agent_statistics_test.dart` |

省略目录的历史文件位于 `lib/features/history/`；同一测试单元内省略目录的文件沿用该单元第一个测试的目录。
