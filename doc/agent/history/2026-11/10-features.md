# 首次迁移的功能核对快照

[归档于 2026-11-10](README.md) · [迁移索引](../../migration.md) · [现行登记表](../../branch-change-register.md) · Agent 性能 数据

## 功能核对

| 编号 | 保留行为 | Next 中的实现与验证入口 |
| --- | --- | --- |
| A01 | 手机、宽屏独立 Agent 入口；旧启动索引 0/1/2/3 映射为 0/1/3/4；惰性初始化 | `app_shell/main_page.dart`、`components/navigation_bar.dart`、`features/agent/agent_integration.dart`；`test/agent/agent_page_test.dart` |
| A02 | 切换页面继续运行，展示运行、待确认和未读状态；最终退出停止任务、等待配置写入再关闭存储 | `agent_session.dart`、`main.dart` 注入 `ApplicationHost.closeAgent`；`agent_session_test.dart`、`test/app_runtime/application_host_test.dart` |
| A03 | Chat Completions、OpenAI Responses、Anthropic Messages；流式、非流式、思考深度、工具续接、取消 | `agent_protocol.dart`、`agent_http_adapter.dart`；`agent_protocol*_test.dart`、`agent_http_adapter_test.dart` |
| A04 | 模型配置、复制、服务商模型发现、分页搜索、图片能力和请求补丁 | `agent_model_*.dart`；对应模型编辑、发现、选择、页头回归 |
| A05 | 多轮任务、停止重试、重新生成、编辑重发；运行中插入与 FIFO 消息队列分别保留 | `agent_controller.dart`、`agent_queue_view.dart`；控制器、队列和对话交互回归 |
| A06 | 根据真实用量压缩上下文，保留原历史与成对工具调用/结果 | `agent_context.dart`、`agent_wire.dart`；`agent_context_controller_test.dart` |
| A07 | 图片/纯文本附件，校验、预览、持久化和清理；Android 原生相册及取消恢复 | `agent_images.dart`、`agent_files.dart`、`agent_file_picker.dart`；`IO.withFileSelection` 使用 Next 的令牌计数；原生 `AgentImagePicker.kt` 迁入 Next 包名 |
| A08 | `comic_read_cover(covers)` 批量读取 1–10 张封面，逐项回执和跨协议多图历史；旧单图调用兼容 | `agent_tools_cover.dart`；`agent_cover_test.dart` |
| A09 | 会话搜索、切换、重命名、多选删除、资源占用与附件清理 | `agent_store.dart` 及会话/资源页面；对应存储、图片和文本回归 |
| A10 | 源、搜索、分类、榜单、评论、收藏、稍后再看、追更、历史、本地、下载、屏蔽、统计、导航工具；分页与逐项回执 | `agent_tools*.dart`、`agent_app_bridge.dart`；`agent_more_tools_test.dart`、`agent_storage_tools_test.dart` |
| A11 | 源日志、分页代码读取/搜索、精确编辑、备份限额及还原 | 源替换使用 Next `ComicSourceManager.replaceScript` 的事务和回滚，安装/更新使用 Next 来源服务；对应源工具回归 |
| A12 | Bing、Google、Tavily、DeepSeek 独立配置，默认关闭，验证码/限流如实失败，来源去重 | `agent_web_search.dart`、`agent_search_browser.dart`；搜索和设置回归 |
| A13 | Responses/Messages 原生联网、思考与引用续接；不为 Chat Completions 虚构原生搜索 | 协议和原生搜索回归 |
| A14 | 长流式内容懒渲染、折叠、Markdown 拖动、输入区避让键盘、用户离开底部后不强制跟随 | 对话、长内容、滚动、输入区和设置布局回归 |
| A15 | 展示懒加载、元数据复用、局部查询、批量通知；等持久化完成才报告写入成功 | `BatchedNotifications`、Next 管理器异步 API；展示性能和存储工具回归 |
| A16 | `read_web(pages)` 批量 1–5 页、Markdown 正文提取、分页、缓存、取消、响应限额；不下载图片或执行网页脚本 | `agent_web_reader.dart`、`agent_web_readability.dart`；网页读取和正文识别回归 |
| O01 | 历史首批 60 条后台读取，稳定时间/ID/类型游标、整库搜索、跨页选择与删除、过期结果丢弃 | `features/history/history_paging.dart`、`history_pager.dart`、`history_page.dart`；`test/prime_migration/history_*test.dart` |
| O02 | 历史封面按卡片尺寸解码；有效封面不请求详情；无效封面去重、限并发和失败冷却；过滤/更新保留图片状态；标签和键盘变化复用已解析配置，真实配置改变及热重载仍可重新解析 | `history_image_provider.dart`、`components/image.dart`、漫画列表身份键及缩略图 `ResizeImagePolicy.fit`；历史页和图像生命周期回归 |
| O03 | 封面最多 6 个并发，同 key 合并、30 秒失败冷却；所有消费者取消时撤销排队 | `network/thumbnail_request_queue.dart` 在 Next `SharedImageRequests` 内调度，保留流式进度和原生请求清理；队列与网络回归 |
| O04 | 作者名称及 author/artist 标签精确匹配。漫画列表用不可变快照检测任意规则命中，兼容规则原地修改。关键词和大小写选项由共享编译计划处理 | `features/comic_widgets/comic_blocking.dart`、`foundation/keyword_filter.dart`，作者、关键词和原因回归 |
| O05 | 历史、本地漫画、本地/网络收藏、稍后再看、追更、Agent 展示不做关键词/作者过滤；普通发现/搜索保留过滤 | 网格和两种分页列表共享过滤开关；收藏选择逻辑也绕过屏蔽；关键词管理可独立扫描本地收藏并编辑、删除命中规则 |
| O06 | 键盘及无关阅读设置不触发整份列表重查；收藏默认展示不查历史，已读筛选缓存结果；查询所有权、搜索与选择保留；晚到追更结果不能恢复已关闭状态 | `foundation/context.dart` 使用 `MediaQuery` 分项订阅；沿用 Next 收藏查询与追更 generation 门禁 |
| O07 | 取可用内存的 1/16，按 32 MiB 分档并限 32–192 MiB，受 TV 上限约束。前台定期复查。压力时最多 32 MiB 并暂停预解码，冷却后按新读数和余量逐档恢复。退出 1 秒后收缩，重入取消旧收缩 | `features/reader/image_cache_policy.dart`、预加载与阅读页面。缓存策略及阅读生命周期回归 |
| O08 | 最后进度、前台阅读时长、控制器/计时器/监听清理、旧异步回调门禁；返回后由原会话继续后台收尾 | 沿用 Next 的 `ReadingSessionTracker`、进度队列、`ImageWork` 与各视口所有权；根覆盖层显示保存/持久错误图标；画廊按命令／拖动提前合并预取，保留当前页加载并局部重置缩放，瀑布流仅在位置变化时通知外壳 |
| O09 | 线条增强及强度，暗色/暖色/红色夜览；黑线不变浅、纸白不提亮；调节画面菜单与阅读设置集中呈现，实时调整不重建阅读子树，评论可跳过增强但保留夜览 | 类型化 `ReaderPreferences`、`reader_appearance.dart`；真实像素颜色回归、单漫画/设备优先级和控制器保护 |
| O10 | 历史后台读不阻塞进度保存；WAL 快照、恢复前等待读取；锁/权限错误保留数据 | 历史连接选择 WAL，读取受 Next `AppDataOperations` 保护；修复旧单 ID 主键，保留 Next 的章节名称、总页数与阅读时长列；继续使用 Next SQLite 快照；Pica 跨库导入在独占门禁下临时切回 DELETE，成功或失败后恢复 WAL，保留原子事务检查 |

表内 Agent 文件路径均相对 `lib/features/agent/`，未注明的 Agent 测试相对 `test/agent/`。
