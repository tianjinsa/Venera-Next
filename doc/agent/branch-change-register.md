# 二次开发分支功能、修复与合并保留登记表

本文是 `codex/agent-center-tab` 的长期维护契约，用于防止合并上游时丢失已经交付的功能、修复和性能优化。合并成功或文件没有冲突，均不表示这些行为仍然存在。

本文与[迁移与验证记录](migration.md)共同维护：本文记录必须保留的行为、实现入口及回归检查，迁移记录保留适配背景和每轮实际验证结果。[旧 Prime 分支盘点](agent-branch-maintenance.md)仅用于历史追溯，不能作为覆盖 Next 代码的依据。面向源仓库的归因另见[上游 Issue 候选](upstream-issue-candidates.md)。

## 维护基线与状态

- 2026-12-12 [手机主标签与 Agent 切入](migration.md#手机主标签与-agent-切入2026-12-12)。A01 的手机顶栏、顶部安全区和页面在 `lib/components/navigation_bar.dart` 组成同一场景。Dock 和导航栈在过渡外，快速返回复用正在淡出的页面。用 `test/app_shell/mobile_tab_scene_test.dart` 核对首页双向切换的中间帧、滑选、返回与滚动位置。
- A14 在 `agent_page.dart` 按视口构建，旧消息分批向上展开，搜索和上下文保留全量历史。长会话读取、Markdown 和代码高亮使用后台 isolate。切会话失效旧任务，按消息版本复用解析结果。回归见 `agent_history_entry_test.dart`、`agent_markdown_worker_test.dart`、`agent_chat_interaction_test.dart` 和 `benchmark/agent/agent_tab_bench.dart`。

- 2026-12-12 [收藏、阅读器、缩略图与对话位置](migration.md#收藏阅读器缩略图与对话位置2026-12-12)。收藏入口关闭侧栏玻璃，标题与列表统一为表面色。收藏工具栏消费顶部安全区，移动端保留底栏避让。仅复用同一数据库、路径、目录及修订的最近原始列表。回归见 `folder_creation_presentation_test.dart`、`local_favorites_refresh_test.dart`。
- O08 的章节加载使用 `ReaderScaffold` 自身的标题栏，页面等待与失败在视口内处理。保留续读定位、重试与退出守卫，见 `reader_exit_integration_test.dart` 和 `shell_presentation_test.dart`。
- O02/O03 的封面损坏按实际磁盘键和字节清理，临时失效的展示 GET 在共享队列内最多补试一次。打开已存收藏遇到失效地址可共用后台校验。回归见 `cover_validation_test.dart`、`comic_cover_test.dart`、`thumbnail_fade_test.dart` 和 `benchmark/lists/thumbnail_paint_bench.dart`。
- A14 的对话按会话记录当前位置或贴底状态，首次布局完成定位。围栏代码不显示水平滚动条，保留横向滑动与复制。回归见 `agent_chat_interaction_test.dart`、`agent_markdown_scroll_test.dart`、`agent_stream_tail_test.dart`。

- 2026-12-11 CBZ 在后台检查应用缓存内的解包目录，继续共用原有的页序和封面规则。代理查询只读取代理项，历史保留和应用锁控件按各自的值和语言更新。实现见 `cbz.dart`、`file_system_layout.dart`、`proxy.dart` 和 `app_controls.dart`。[测量与复跑](performance-audit-20261211-settings-io.md)。

- 2026-12-11 [目录、Agent 接收与 Cookie 查询对照](performance-audit-20261211.md)。漫画图片页序与首个命名封面的规则由 `comic_file_rules.dart` 和 `file_system_layout.dart` 保留；A03/A06 的工具片段、思考签名、完成项和活动等待归属由协议与控制器回归覆盖。Cookie 仍按原域及路径取值、清理过期行，数据库更换时继续执行原准入检查。

- 2026-12-10 [Agent 工具续读、参数错误与模型回执](migration.md#agent-工具续读参数错误与模型回执2026-12-10)。A06/A10/A16 保留逐源分页、写入确认、局部批次回执和本地完整记录。模型请求保留原生工具配对，网页能按实际收到的偏移续读。回归见 `agent_more_tools_test.dart`、`agent_controller_test.dart`、`agent_web_reader_test.dart` 和 `agent_tool_projection_test.dart`。

- 2026-12-10 [Agent 长对话出字与滚动对照](performance-audit-20261210-agent-stream.md)。A14 按已布局高度平滑跟随，长代码复用已排版的完整行。手动阅读、回到底部、逐行显现、跨段复制和末包收尾有专门回归。

- 分页的远端编码预取只检查当前窗口的有效文件，近邻解码和实际显示保留独立消费者。普通滑动采样只累计坐标，动作执行及目标变更时校验归属；连续按键沿用现有页序与动画。[回归与对照](reader-paging-work-20261209.md)。
- 2026-12-08 [收藏阅读状态筛选性能优化](performance-audit-20261208-collection-ui.md)。本地收藏按漫画与来源批量读取历史完成状态，保留在途进度、筛选次序与网格选择。实现位于 `lib/features/favorites/local_favorites_page.dart` 与 `lib/features/history/history_repository.dart`，回归见 `local_favorites_refresh_test.dart`、`history_repository_test.dart` 和 `reader_history_progress_test.dart`。

- 2026-12-08 [Agent 生产 HTTPS 连接复用](performance-audit-20261208-agent-pool.md)。A03 的正文流保持逐请求取消，按 API、认证、代理、DNS、TLS 和超时配置复用有界客户端。保留禁用重定向和已送达 POST 的单次派发。实现位于 `lib/features/agent/agent_http_adapter.dart` 与 `lib/network/rhttp_stream_request.dart`，真实回归见 `test/agent/agent_tls_pool_test.dart`。

- 2026-12-08 [大缓存重开首图性能优化](performance-audit-20261208-cache-reopen.md)。在后台 isolate 同步取文件大小，沿用目录流、初扫计量、孤儿验证、超限淘汰和前台读写准入。实现位于 `lib/foundation/cache_scan.dart`，缓存重开和队列回归见 `test/foundation/cache_manager_test.dart`。

- 2026-12-08 [Agent 发送前持久化优化](performance-audit-20261208-agent-send.md)。A05／A07 发送时会话元数据、消息和附件一起提交，生成前事务保存空助手检查点。保留保存后发布、失败回滚、排队及离线恢复。实现位于 `lib/features/agent/agent_controller.dart` 与 `agent_store.dart`，回归见 `test/agent/agent_images_resources_test.dart` 与 `agent_message_queue_test.dart`。

- 2026-12-08 [阅读器网络图片末字节至首帧优化](performance-audit-20261208-image-tail.md)。缓存按到期时间和插入次序逐个淘汰文件，以原有十条窗口提交已完成的元数据删除。文件删除失败后可重试，缓存、共享请求和退出准入继续遵循原队列。实现位于 `lib/foundation/cache_manager.dart`，回归见 `test/foundation/cache_manager_test.dart`。

- 2026-12-08 [阅读器单页收藏性能优化](performance-audit-20261208-image-favorites.md)。新增收藏只读取一次当前漫画，直接写入原有紧凑 JSON。保留首项去重、章节页码顺序、自动封面、事务和历史队列。实现位于 `lib/features/history/image_favorite_actions.dart` 与 `image_favorites_repository.dart`，回归覆盖阅读器动作和仓储格式。

- 2026-12-08 [图片流式请求连接复用](performance-audit-20261208-rhttp.md)。常规同源图片 GET 复用原生客户端，各次请求仍独立取消和等待清理。保留动态网络设置、重定向与 HTTP/3 回退。实现位于 `lib/network/rhttp_stream_request.dart` 与 `app_dio.dart`，真实回环回归位于 `test/network/rhttp_image_pool_test.dart`。

- 2026-12-08 [图片缓存启动初扫性能优化](performance-audit-20261208.md)。启动扫描在后台为旧库建立非唯一 `(dir, name)` 索引并复用存在性查询，保留前台读取、清理和退出的队列顺序。实现位于 `lib/foundation/cache_scan.dart`，旧库与查询计划回归在 `test/foundation/cache_manager_test.dart`。

- 2026-12-03 [上游 v1.19.0 选择性同步](upstream-v1.19.0-sync.md)。详情封面、首页历史本地直读、空章节、Android 外部导航和单本裁剪的来源、实现和核对结果集中记录。

- 2026-12-02 [手机聊天来包节奏与末包收尾](migration.md#手机聊天来包节奏与末包收尾2026-12-02)。A14 首包局部即时通知，大包按近期节奏逐行显现；正常完成时把原正文的绘制进度带到完成视图。包含 35 ms 内完成的整页像素回放。
- 2026-12-02 [手机聊天逐行显现与贴底跟随](migration.md#手机聊天逐行显现与贴底跟随2026-12-02)。A14 的长回复按顺序绘制，浮动输入区的实际高度计入末尾留白，按住、拖动或离底阅读时保留用户的滚动控制。

- 2026-12-02 [手机设置与展示角标](migration.md#手机设置与展示角标2026-12-02)。A04、A12 的模型选择和密钥操作位于对应输入框右侧，各占至少 48 × 48 逻辑像素。A15 的展示角标位于按钮右上，数量变化时按钮与「历史对话」保持等宽。

- 2026-12-02 [手机展示入口、附件预览、屏蔽确认和流式字形回归](migration.md#手机展示入口与流式字形2026-12-02)。A07／A14／A15 保留双按钮分组、数量徽标、局部通知、稳定 Markdown 分块、选字与离底滚动。固定分支的源代码比较和设备范围见该记录。

- 2026-12-01 [Android 手机六项回归](migration.md#android-手机六项回归2026-12-01)。阅读器齿轮侧栏仅在移动期间暂停取样，R11 自动保存保持布局，首页布局、搜索浮层、漫画菜单与屏蔽原因封面均有定向回归。

- 2026-11-30 [上游 v1.18.6 选择性同步、分支保留项和验证记录](upstream-v1.18.6-sync.md)。保留 A01–A16、O01–O10、R00–R12、C01–C06 和 M01–M02 的分支约束。

- 工作分支：`codex/agent-center-tab`；`main` 仅用于 fork 同步，开发改动不提交或合入 `main`。
- Next 迁移基线：`5eccbc7fa3361c2385d670ba9c54161bcb3cf95b`。
- Prime 参考：`2e287566c6fad11b0085bbdf4a528e507021ec61`，只迁移行为，沿用 Next 架构、类型化设置、存储与退出队列。
- Agent 初次迁移：`89338dd`；构建维护：`00bdd61`、`49fbc67`、`1262aea`、`001a9cf`、`cefb7a3`、`af00d83`；本轮阅读/收藏/设置修复：`d28e4bd`。
- 2026-11-13 从开发 HEAD `6a1fe07b20882f5d8e39f1144bab736ea0a5d619` 整合源仓库 `CyrilPeng/Venera-Next/main` 的 `482810df369d126e4011be31d64408e33aede76f`，共同祖先为 `5eccbc7`；此前 `218f102` 仅审查，现随本次四个上游提交一并整合。
- 下列 A、O、R、C、M 项均为「保留中」。原编号稳定，不因换文件或上游重构删除记录。上游等价实现可以替代本分支实现，但应登记替代提交和实际验证，状态改为「上游等价覆盖」。
- 路径均相对仓库根目录。表内测试是核对入口，不表示每个测试都只验证该条行为；具体已运行范围见文末。

## Agent 功能（A01–A16）

这些功能来自 `89338dd`，源仓库当前没有 Agent；合并时不能因为上游缺少对应功能而删除入口、配置、工具或测试。

| 编号 | 必须保留的行为 | 实现与回归入口 |
| --- | --- | --- |
| A01 | 手机/宽屏独立 Agent 入口，旧启动索引 0/1/2/3 映射为 0/1/3/4，Agent 惰性初始化。Android/iOS 窄屏浮动底栏松手提交选页，取消保留当前页，Agent 状态仍显示在中央标签 | `lib/app_shell/main_page.dart`、`lib/components/navigation_bar.dart`、`lib/features/agent/agent_integration.dart`，`test/agent/agent_page_test.dart`、`test/components/mobile_ui_test.dart` |
| A02 | 切换页面后继续运行；运行、待确认、未读提示；应用最终退出先停止任务并等待持久化 | `lib/features/agent/agent_session.dart`、`lib/main.dart`；`test/agent/agent_session_test.dart`、`test/app_runtime/application_host_test.dart` |
| A03 | Chat Completions、Responses、Messages；流式/非流式、思考、工具续接、取消 | `lib/features/agent/agent_protocol.dart`、`agent_http_adapter.dart`；`test/agent/agent_protocol_test.dart`、`agent_protocols_test.dart`、`agent_http_adapter_test.dart` |
| A04 | 模型编辑/复制、服务商模型发现、分页搜索、图片能力、请求补丁。手机模型 ID 框可直接选择上游模型，密钥框可切换显示或粘贴 | `lib/features/agent/agent_model_settings.dart`、`agent_model_discovery.dart`；`test/agent/agent_model_editor_test.dart`、`agent_model_discovery_test.dart`、`agent_model_picker_test.dart` |
| A05 | 多轮任务、停止/重试/重新生成/编辑重发；运行中插入与 FIFO 队列各自保留 | `lib/features/agent/agent_controller.dart`、`agent_queue_view.dart`；`test/agent/agent_controller_test.dart`、`agent_message_queue_test.dart`、`agent_chat_interaction_test.dart` |
| A06 | 依据实际用量压缩上下文，保留原历史及成对工具调用/结果 | `lib/features/agent/agent_context.dart`、`agent_wire.dart`；`test/agent/agent_context_controller_test.dart` |
| A07 | 图片/纯文本附件的校验、预览、持久化、清理；Android 原生相册和取消恢复；文件选择令牌正确释放 | `lib/features/agent/agent_images.dart`、`agent_files.dart`、`agent_file_picker.dart`；`test/agent/agent_image_picker_test.dart`、`agent_images_resources_test.dart`、`agent_text_files_test.dart` |
| A08 | `comic_read_cover(covers)` 批量 1–10 张封面、逐项结果、跨协议多图历史，兼容旧单图调用 | `lib/features/agent/agent_tools_cover.dart`；`test/agent/agent_cover_test.dart` |
| A09 | 会话搜索、切换、重命名、多选删除，资源用量与附件清理 | `lib/features/agent/agent_store.dart`；`test/agent/agent_session_test.dart`、`agent_images_history_page_test.dart`、`agent_text_files_page_test.dart` |
| A10 | 漫画管理工具覆盖源、搜索、分类、榜单、评论、收藏、稍后再看、追更、历史、本地、下载、屏蔽、统计和导航；分页和逐项回执 | `lib/features/agent/agent_app_bridge.dart` 及 `agent_tools*.dart`；`test/agent/agent_more_tools_test.dart`、`agent_storage_tools_test.dart` |
| A11 | 源日志、分页代码读取/搜索、精确编辑、限额备份和还原；替换走 Next 事务/回滚，安装更新走来源服务 | `lib/features/agent/agent_tools_code.dart`、`agent_app_bridge.dart`、`agent_source_backups.dart`；`test/agent/agent_more_tools_test.dart` |
| A12 | Bing、Google、Tavily、DeepSeek 独立配置且默认关闭；验证码/限流如实失败；来源去重 | `lib/features/agent/agent_web_search.dart`、`agent_search_browser.dart`；`test/agent/agent_web_search_test.dart`、`agent_web_search_settings_test.dart` |
| A13 | Responses/Messages 的原生联网、思考和引用续接；按协议真实能力提供功能 | `lib/features/agent/agent_protocol.dart`；`test/agent/agent_native_search_test.dart`、`agent_protocols_test.dart` |
| A14 | 长流式内容分块复用、逐行显现、折叠与 Markdown 拖动。围栏代码在开放、关闭和重开历史时使用独立主题、语言高亮与横向滚动。手机列表延伸到输入区后方，留足键盘和控件空间。贴底时平滑跟随，离底时保留位置，减少动态效果时直接更新 | `lib/features/agent/` 对话和输入组件；`test/agent/agent_long_content_test.dart`、`agent_markdown_scroll_test.dart`、`agent_stream_tail_test.dart`、`agent_floating_composer_test.dart` |
| A15 | 手机顶栏展示按钮右上角显示数量，角标与图标共用点击目标。展示懒加载、元数据复用、局部查询、批量通知；完成持久化后才报告写入成功 | `lib/features/agent/agent_app_bridge.dart` 及 Next 数据管理器；`test/agent/agent_showcase_performance_test.dart`、`agent_storage_tools_test.dart` |
| A16 | `read_web(pages)` 批量 1–5 页，提取 Markdown、分页、缓存、取消及响应限额；不执行网页脚本或下载图片 | `lib/features/agent/agent_web_reader.dart`、`agent_web_readability.dart`；`test/agent/agent_web_reader_test.dart`、`agent_web_readability_test.dart` |

表内省略目录的 Agent 实现文件位于 `lib/features/agent/`，Agent 测试位于 `test/agent/`。

Agent 数据边界也属于功能契约：配置、密钥、会话、附件和源备份保存在本机独立 `agent/` 目录，常规备份/WebDAV 不自动包含；进程内后台运行不承诺杀进程后继续。稍后再看复用 Next 收藏夹，离线 `Unknown:<type>` 保留数值身份；批量操作等待 Next 队列，保留收藏层级、原收藏时间、撤销快照及源替换事务。具体适配见[迁移记录](migration.md#对-next-数据服务的适配)。

## 迁移保留的性能与数据约束（O01–O10）

| 编号 | 必须保留的行为 | 实现与回归入口 |
| --- | --- | --- |
| O01 | 历史首批 60 条后台分页，稳定时间/ID/类型游标，整库搜索、跨页选择/删除，过期查询结果丢弃 | `lib/features/history/history_paging.dart`、`history_pager.dart`、`history_page.dart`；`test/prime_migration/history_pagination_test.dart`、`history_pager_test.dart`、`history_page_test.dart` |
| O02 | 封面按卡片尺寸解码；有效封面不补查详情；无效封面去重、限并发及失败冷却；过滤/更新保持图片状态；无关键盘/标签变化复用配置；共享列表保持占位与成图的尺寸，异步冷加载首帧短渐显，内存与磁盘命中直接呈现 | `lib/features/history/history_image_provider.dart`、`lib/components/image.dart`；`test/prime_migration/history_page_test.dart`、`test/network/image_config_ownership_test.dart` |
| O03 | 缩略图最多 6 并发，同 key 合并、失败冷却 30 秒；消费者全部取消时撤销排队；保留流式进度和原生清理；连续磁盘读取有限并行，普通落盘从交付路径移出并设置积压上限 | `lib/network/thumbnail_request_queue.dart`、`lib/network/images.dart`、`lib/foundation/cache_manager.dart`；`test/prime_migration/thumbnail_request_queue_test.dart`、`test/network/shared_image_requests_test.dart`、`test/foundation/cache_manager_test.dart`；[首绘回放](performance-audit-20261211-thumbnail-paint.md) |
| O04 | 作者名称与 author/artist 标签精确匹配。列表用不可变快照检测任意命中，规则原地修改后更新快照。关键词统一按字段、边界和大小写编译，精确标签用索引，文字用 AC 自动机，可按运行时 Unicode 数据折叠大小写 | `lib/features/comic_widgets/comic_blocking.dart`、`lib/foundation/keyword_filter.dart`，`test/prime_migration/comic_blocking_test.dart`、`test/foundation/keyword_rules_test.dart` |
| O05 | 收藏、历史、本地漫画、稍后再看、追更和 Agent 展示不按关键词/作者隐藏；发现/搜索继续过滤；独立扫描收藏用于调规则 | R00、R08、R09；`test/features/comic_widgets/keyword_filter_consumers_test.dart`、`test/agent/agent_showcase_filtering_test.dart` |
| O06 | 无关键盘/阅读设置不重查全列表；收藏默认展示不逐本查历史，已读筛选缓存；查询/搜索/选择所有权及追更 generation 门禁保留 | R01；`lib/foundation/context.dart`、`lib/features/favorites/local_favorites_page.dart`；`test/features/favorites/local_favorites_refresh_test.dart`、`favorite_updates_service_test.dart` |
| O07 | 取可用内存的 1/16，按 32 MiB 分档，上限 192 MiB 并受 TV 上限约束。前台每 30 秒复查，低读数可降档，有额外余量才逐档回升。压力时降至最多 32 MiB 并取消主动预解码及排队订阅，可见图片继续显示。冷却后可用内存达到 640 MiB 时可在低档恢复单张预解码。后台暂停检查。正常预算下分页预解码最多两并发，连续／瀑布流串行，每视图最多准入四个请求，原生收尾后归还名额。保留进入当前页的解码，按方向调整相邻窗口。退出 1 秒后收缩，重入取消旧收缩并继承现有额度 | `lib/features/reader/image_cache_policy.dart`、`image_precache.dart`、`gallery_view.dart`，`test/features/reader/image_cache_policy_test.dart`、`image_precache_test.dart`、`image_precache_pressure_test.dart` |
| O08 | 最后进度、前台时长准确提交；控制器/计时器/监听清理、旧回调门禁和任务所有权有效；返回后由原会话后台收尾 | R05、R12；`lib/features/reader/reading_session.dart`；`test/features/reader/reader_exit_integration_test.dart`、`reading_session_test.dart` |
| O09 | 线条增强及强度、暗色/暖色/红色夜览；黑线不变浅、纸白不提亮；评论可跳过增强而保留夜览；实时调整不重置缩放/进度 | `lib/foundation/reader_preferences.dart`、`lib/features/settings/reader_appearance.dart`；`test/prime_migration/reader_color_effects_test.dart`、`test/features/settings/reader_settings_persistence_test.dart` |
| O10 | 历史后台读取与保存互不阻塞；WAL 快照、恢复前等待读取；主键 `(id, type)` 保留 Next 全部扩展列及每日时长事务；Pica 跨库导入临时 DELETE 后恢复 WAL，失败保留数据 | `lib/features/history/`、Next 导入/恢复队列；`test/prime_migration/history_pagination_test.dart`、`test/features/history/history_repository_test.dart`、`agent_statistics_test.dart` |

省略目录的历史文件位于 `lib/features/history/`；同一测试单元内省略目录的文件沿用该单元第一个测试的目录。

## 本轮用户问题与修复契约（R00–R12）

编号对应用户原始 0–12。它们包含主线已有问题、交互改进以及迁移功能适配，来源不影响本分支的保留要求。性能契约以可测的查询、构建与任务行为表达，不把组件测试写成真机帧率保证。

| 编号 | 必须保留的行为 | 实现与回归入口 |
| --- | --- | --- |
| R00 | 用户已选定内容的列表不做关键词/作者屏蔽；全选、反选、范围选择遵守当前搜索/阅读状态，不被规则变化清空；发现/搜索保持屏蔽 | `lib/features/favorites/local_favorites_page.dart`、`lib/features/comic_widgets/comic_list.dart`、历史/本地/追更/Agent 消费者；`test/features/comic_widgets/keyword_filter_consumers_test.dart`、`test/features/local_comics/local_archive_visibility_test.dart`、`test/agent/agent_showcase_filtering_test.dart` |
| R01 | 收藏「全部」直接复用输入列表，不逐本调用历史；已读筛选按列表及状态缓存并在历史变化后失效，身份使用 `comic.type`；网格缓存身份索引和 Hero ID，无关设置不全量重滤 | `lib/features/favorites/local_favorites_page.dart`、`lib/features/comic_widgets/comic_list.dart`；`test/features/favorites/local_favorites_refresh_test.dart` 的 1200 项、选择与刷新回归 |
| R02 | 收藏点击详情和直接阅读使用列表所在导航上下文，传递正确 Hero ID，保持封面衔接；不因全量列表重算拖慢过场 | `lib/features/favorites/local_favorites_page.dart`；`test/features/favorites/local_favorites_refresh_test.dart` 的详情导航/Hero 回归；实际设备动画仍需复测 |
| R03 | 大收藏进入/退出阅读依赖 R01/R02/R05/R12 的组合约束；不能恢复「等全部保存结束才返回」或无关通知重滤收藏 | 收藏页、`reader_page.dart`、`exit_guard.dart`；`test/features/favorites/local_favorites_refresh_test.dart`、`test/features/reader/reader_exit_integration_test.dart` |
| R04 | 阅读器及阅读加载页从过场第一帧绘制主题表面背景，页面尚未加载完成也不透明露出上一页 | `lib/features/reader/reader_page.dart`、`loading.dart`；`test/features/reader/reader_exit_integration_test.dart`，并手工检查设备入场动画 |
| R05 | 返回时先冻结进度并移交任务，使用正常退场动画返回详情；后台收尾期间保留已挂载的阅读视图与解码画面，动画结束才随路由释放，不因控制器关闭提前清空；根覆盖层右下角显示动态保存图标；失败变红色感叹号且不自动消失，查看详情后才能手动关闭，新错误不随旧错误一起清除；应用最终退出仍等待真实任务完成 | `lib/components/background_save.dart`、`lib/features/reader/exit_guard.dart`、`reader_page.dart`、`images.dart`；`test/components/background_save_test.dart`、`test/features/reader/reader_exit_integration_test.dart` 的三种阅读模式退场/慢保存回归、`platform_effects_test.dart` |
| R06 | 封面进度使用固定 24×24 小图标；当前页左上、总页数右下，各占独立行并按可用空间缩小，多位数及大字号不能重叠或溢出；缺总数居中、完成时显示勾，完整进度通过 Tooltip/无障碍标签保留 | `lib/features/comic_widgets/comic_tile.dart`；`test/features/comic_widgets/reading_progress_test.dart` 的 3/30、162/233、1001/1200 文字矩形与回退/完成回归、`detailed_reading_progress_test.dart` |
| R07 | 有保存的实际章节名时优先显示，包含总数/紧凑模式同样生效；格式为 `实际章节名 - P页数`，可选页总数；旧数据无名称时正常回退，无额外元数据请求 | `lib/features/history/history_model.dart`；`test/features/history/history_progress_description_test.dart`、`test/features/comic_widgets/detailed_reading_progress_test.dart` |
| R08 | 被屏蔽项原因可查看封面；点击封面进入对应漫画详情，传递原 ID、来源、封面和标题，返回后保留原因列表；作者/关键词共用可点击文字原因区域，进入编辑后均可删除，封面点击不触发规则编辑；发现列表和收藏扫描结果行为一致；从原因窗口进入的详情中，标签和作者搜索使用详情所在导航器，推荐/搜索结果卡片继续沿用所在导航器，返回顺序为搜索→详情→原因窗口，不向下层页面暗中推入搜索；异步分批计算，过期弹窗/规则不能覆盖新状态 | `lib/features/comic_widgets/keyword_hidden_notice.dart`、`comic_tile.dart`、`lib/features/settings/keyword_blocking.dart`、`lib/features/settings/author_blocking.dart`；`test/features/settings/keyword_rules_widget_test.dart` 的封面导航/规则编辑分离回归、`keyword_display_persistence_test.dart`、`test/features/comic_details/tag_navigation_test.dart` |
| R09 | 关键词管理独立扫描本地收藏以检查误伤；扫描只读，不隐藏/删除收藏；原页面查询结束后再打开结果，窗口及 generation 门禁有效 | `lib/features/settings/keyword_blocking.dart`、`lib/features/comic_widgets/keyword_hidden_notice.dart`；`test/features/settings/keyword_rules_widget_test.dart` |
| R10 | 线条增强、夜览和调光位于阅读设置前部，并在「调节画面」快捷菜单共同提供；共享组件遵守全局/设备/单漫画作用域；亮度预览只刷新遮罩，结束后由真实宿主显式提供当前作用域的已提交值，独立外壳遵循传入快照；面板已卸载的晚到保存同样更新遮罩，不等待翻页；保存状态不反复改变菜单高度 | `lib/features/settings/reader_appearance.dart`、`lib/features/settings/reader_brightness.dart`、`lib/features/reader/scaffold.dart`、`shell_host.dart`、`settings_effects.dart`；`test/features/settings/reader_settings_persistence_test.dart`、`test/features/reader/brightness_test.dart`、`settings_effects_test.dart`、`shell_presentation_test.dart`、`reader_exit_integration_test.dart` 的快捷/侧栏三种作用域及面板卸载回归 |
| R11 | 主设置和阅读设置的开关、选择器和滑杆在自动保存期间保持原 Element、布局和输入反馈；只按相关字段订阅，作用域变化才重建设置表单；失败提示、重试和窗口退出等待均保留 | `lib/features/settings/setting_components.dart`、`lib/features/settings/setting_field.dart`；`test/features/settings/setting_persistence_test.dart` 的原 Element/文字矩形断言、`reader_settings_persistence_test.dart`、`test/components/settings_save_host_test.dart` |
| R12 | 瀑布流同章节同页滚动不反复通知外壳；图片分块进度按 100 毫秒合并，连续图像使用双线性采样；异步解码改变前方尺寸时在布局内补偿可见锚点，不产生中间跳帧或取消拖动；前章晚到先等待滚动停止，再保留最新可见页及局部偏移，换章/退出取消等待；画廊预取按内容/布局/页码去重并在命令／拖动初期交接，保留 PhotoView、缩放及已有图像生命周期；分页避免整套设置重复解析和隐藏控件重建／动画；连续命令避免重复重启动画，保留空闲动画、合法输入与视觉页刷新；隐藏工具栏的收藏读完成不重建外壳，快捷收藏与失效重绑仍有效，保持实时设置与菜单功能 | `lib/features/reader/continuous_view.dart`、`gallery_view.dart`、`reader_page.dart`、`scaffold.dart`；`test/features/reader/continuous_owner_test.dart`、`waterfall_loading_stability_test.dart`、`comic_image_progress_test.dart`、`waterfall_controller_test.dart`、`gallery_page_continuity_test.dart`、`gallery_rotation_test.dart`、`reader_exit_integration_test.dart`、`page_layout_settings_test.dart`、`shell_presentation_test.dart`；滚动锚点实现在 `continuous_scroll.dart` |

表内省略目录的阅读实现文件位于 `lib/features/reader/`，`comic_tile.dart` 位于 `lib/features/comic_widgets/`。来源及上游归因详见[候选表](upstream-issue-candidates.md)，不得把 R02 的导航调整直接写成已证实的上游 Navigator 缺陷。

## 本分支构建与分发更新（C01–C06）

这些变化同样位于二次开发分支，不能在合并工作流时遗漏。使用说明见[构建文档](../development/build.zh.md)。

| 编号 | 保留行为与来源提交 | 实现与验证入口 |
| --- | --- | --- |
| C01 | 独立 `tests.yml` 固定完整质量门禁，不经过构建、无打包／签名或跳过测试输入；替代旧 `build.yml tests_only`。构建保留默认关闭的 `skip_tests` 与平台开关，所选平台统一等待一次公共质量检查；按平台选择范围，发布调用通过 `quality_checked` 复用通过结果。跳过测试仍保留静态检查、编译、签名及产物校验（原 `00bdd61`，本轮分离入口） | `.github/workflows/tests.yml`、`build.yml`、`analyze.yml`、`main.yml`、`harmonyos-release.yml`、`tool/harmonyos/ci_full_app.py`；`test_workflow_entrypoints.py`、`test_android_signing.py`、`tool/harmonyos/test_full_app.py` |
| C02 | Android 签名从 fork Secrets 写入 runner 临时目录，受限权限且结束清理；按配置的 keystore/alias 取得预期公开证书，所有 APK/发布校验匹配该身份，不硬编码上游证书或信任 APK 自报身份（`00bdd61`、`af00d83`） | `android/app/build.gradle`、`.github/scripts/AndroidSigningIdentity.java`、`android_tv_build.py`、工作流；`test_android_signing.py`、`test_android_signing_identity.py`、`test_android_tv_build.py` |
| C03 | Android 选择后固定构建手机/TV 全部 8 个 APK 和两份清单；两种 flavor 顺序复用编译；单 ABI 拆包不与 Flutter/NDK 过滤互斥，PR ARM64 冒烟使用正确拆包参数（`49fbc67`、`1262aea`、`001a9cf`） | `.github/scripts/build_android.py`、`android_tv_build.py`、`android/app/build.gradle`；`test_android_tv_build.py`、`test_ci_optimization.py` |
| C04 | PR 按变更范围选择重型检查和平台冒烟；同平台旧构建取消、跨平台保留，所选平台组合透传独立质量并发键；独立全量测试与构建不互相取消。各 runner 按 CPU／内存配置测试及编译并发，关键步骤记录资源和耗时；资源脚本变更触发全部范围。Rust 使用已有工具链与真实编译缓存，分离恢复/保存，失败缓存显式保存，磁盘仅低空间时清理（`49fbc67`、`001a9cf`、`cefb7a3`） | `.github/scripts/ci_scope.py`、`ci_resources.py`、`prepare_rust_toolchain.py`、`prepare_android_space.py`、`.github/actions/ci-resources/`、`rust-cache/`、`rust-cache-save/`；`test_ci_resources.py`、`test_workflow_entrypoints.py`、`test_ci_optimization.py`、`test_desktop_ci.py` |
| C05 | Windows 保留中间文件、流式 ZIP/正确 Inno Setup 启动器及缓存；macOS/iOS 共用准备、按需 Rust targets/CocoaPods 缓存（`001a9cf`、`cefb7a3`） | `windows/build.py`、`windows/build.iss`、`windows/build_arm64.iss`、`.github/scripts/prepare_apple_build.py`、工作流；`test_windows_build.py`、`test_windows_installer.py`、`test_desktop_ci.py`、`test_apple_rustup_wrapper.py` |
| C06 | Linux x64/ARM64 共用矩阵、C/C++ 缓存、依赖检测及可复用打包/冒烟容器；Arch 预编译打包不额外安装编译器/GTK/WebKit；兼容的快速压缩，上传避免重复压缩（`001a9cf`） | `.github/scripts/prepare_linux_build.py`、`build_linux_packages.py`、`build_arch_package.py`、相关 Dockerfile、`debian/build.py`；`test_linux_packages.py`、`test_arch_package.py`、`test_debian_package.py`、`test_desktop_ci.py` |

表内省略目录的构建脚本位于 `.github/scripts/`，测试位于 `.github/scripts/tests/`，工作流位于 `.github/workflows/`。不因优化 runner 用时移除完整发布所需的全部平台、双 flavor、签名及产物门禁。

## 分支维护与启动入口（M01–M02）

| 编号 | 必须保留的维护行为 | 入口与验证 |
| --- | --- | --- |
| M01 | 根 `AGENTS.md` 和 `agent.md` 直接引用两份仓库 Skill。日常修改核对相关条目并登记实测结果，整合上游时核对完整登记表。 | `.agents/skills/venera-agent-branch-maintenance/SKILL.md`，核对元数据、相对链接、保留项编号与根入口。 |
| M02 | 启动或恢复时核验 `/workspace/Venera-Next` 与 `codex/agent-center-tab`。分支错误时仅在工作树干净时切换，保留已有改动。首次编辑、提交及推送前复核。复用工具链，按任务指定身份或项目默认身份署名，按需运行定向测试或派发 Actions。 | `.agents/skills/venera-cloud-startup/SKILL.md`，核对分支、工作树、身份和验证范围。外部云环境设置单独管理。 |

## 上游合并时的明确冲突点

审查 `218f102` 时发现以下上游新行为，后续整合应同时保留，不使用「本分支已改过」作为丢弃理由：

| 区域 | 上游新增行为 | 本分支同时需要保留 |
| --- | --- | --- |
| `lib/features/comic_widgets/comic_tile.dart` | 进度约束在封面范围内；大字号/窄宽下标题和描述适配 | R06 的小图标、R07 实际章节名和 Tooltip/无障碍信息；不要用整文件选择覆盖任一方 |
| `lib/components/select.dart` | Flexible/LimitedBox 约束及手机/桌面触控尺寸适配 | R11 的原控件及占位宽度、异步保存错误/重试；上游布局更新应接入现有保存包装 |
| 详情动作、阅读底栏、文件交互 | HarmonyOS 能力入口禁用/提示与平台能力门禁 | Agent/收藏/阅读器新增入口继续遵守相同平台能力；不要重新放开未支持的平台操作 |
| 收藏/历史/阅读状态 | 上游后续可能重构存储或完善总数、章节、阅读时长 | O10 的复合主键和全部 Next 字段、A10 的事务/撤销、R05 的后台任务生命周期 |

以上交集已在 2026-11-13 的上游整合中逐段处理；历史审查结论不代表未经测试的设备效果。

## 每次合并与功能变更的执行顺序

1. 确认工作分支和工作树状态，记录当前开发 HEAD、上次整合的上游提交及本次目标提交。只 fetch/审查上游不会改变本表的整合状态。
2. 阅读本文与迁移记录，按 A01–A16、O01–O10、R00–R12、C01–C06、M01–M02 逐项判断本次差异是否影响行为。保留 Next 原有的新功能、数据列及平台门禁。
3. 逐段处理冲突。不要用整文件 `ours/theirs`、删除测试或恢复旧 Prime 文件来消除冲突。文件搬迁时同步实现与测试入口。
4. 上游已经等价修复时可以合并实现，但先运行相关契约测试，再登记「上游等价覆盖：提交 + 行为 + 测试结果」。不静默删除本地修复或其记录。
5. 执行 `CONTRIBUTING.md` 要求及受影响的定向检查。完整测试输出写日志，直接等待进程结束后一次性查看摘要，不轮询 6000 多项的过程日志或进程状态。记录通过/跳过/失败/中止及未做的平台验证，不能将「全量 + 修后定向通过」改写成「最终全量全绿」。
6. 同步本文、迁移记录及 `CHANGELOG.md`，再提交推送开发分支。常规维护不修改应用身份、版本或历史 Release，不把改动合入 `main`。

新增条目记录：稳定编号、用户可见行为/数据约束、来源与提交、实现位置、回归入口、冲突注意点、实际验证范围。删除功能需明确记录产品决定和替代行为；不能仅因上游没有该功能而删除。

## 最近验证与维护记录

### 2026-12-12 连续搜索追加

- `ComicList` 开启批量收藏入口时，网格使用父组件同一次构建的可见列表，原始列表继续提供屏蔽数量与原因。规则更改、原地删除、换查询和重复漫画 Hero 由 `comic_list_test.dart` 覆盖。[搜索、收藏与 Agent 的复测数据](performance-audit-20261212.md)。

### 2026-12-12 网络封面校验

- O03。适配上游 [#213](https://github.com/CyrilPeng/Venera-Next/pull/213)（`5e7d006`），保留 #220 的源回调。列表沿用原缩放和首帧路径，校验与显示共用缩略图队列。详情、查看器及保存使用已验证的版本。入口为 `components/comic_cover.dart`、`foundation/comic_cover.dart`、`network/images.dart` 和 `app_runtime/comic_covers.dart`。合并时保留历史、收藏条件更新及退出等待。[验证与取舍](migration.md#网络漫画封面校验2026-12-12)。

### 2026-12-12 收藏侧栏搜索定位

- O06／R02。手机侧栏在 `favorite_folder_browser.dart` 内用输入框作为搜索滚动锚点，父目录下拉、分组和固定行内容保持不变。详见 [定位与定向回归](migration.md#收藏侧栏搜索定位2026-12-12)。

### 2026-12-11 上游 v1.20.0 同步

- 起点 `f70895c`，上一正式版 `ec80d2c`，目标 `84bd9928`。18 个提交及旧依赖的取舍、功能契约和验证见[逐项同步记录](upstream-v1.20.0-sync.md)。
- 搜索批量收藏仍应用分支屏蔽范围。菜单锁、连续续读和加载退出沿用原读者任务所有权。发现新入口保留 Prism 搜索转场、收藏侧栏及 Agent 导航。缩略图恢复继续使用共享请求、缓存首绘及手动刷新验证。

### 2026-12-10 Android／iOS 弹窗走查

- A14／R11／R12。复用锁定 Prism 的表面和路由动效，将共用确认、业务表单、侧栏、标签建议、长按及异常提示接入手机样式。保留原业务路由结果、输入所有权和阅读器退场；阅读侧栏使用实色。Flutter 定向验证通过 923 项，补验通过 80 项。[入口、平台例外和验收](../development/mobile_popups_20261210.zh.md)。
- 2026-12-11。共享 `ComicTile` 将手指长按起点传给 Prism Overlay，沿用同一菜单所有权和安全区约束。收藏的选择动作可从普通模式菜单进入，已有选择模式时保留区间选择。[回归入口](../development/mobile_popups_20261210.zh.md#漫画项触点定位2026-12-11)。

### 2026-12-02 Agent UI 架构登记

- A14／M02。将消息操作按钮和确认弹窗登记到相邻 Agent UI 文件所在的架构分类。复现构建 #48 的未分类错误，补登记后架构检查、结构导入检查和 49 项架构脚本测试通过。[验证记录](migration.md#agent-ui-架构登记2026-12-02)

### 2026-12-01 Agent 手机对话与存储

- A05／A09／A14。保留补充输入、按原顺序重试工具、整段历史搜索与占用、可取消且可重开的检查点、长按复制和离底阅读位置。分组与 Markdown 扫描范围、手机弹窗与折叠回执、回归入口和设备边界见[本轮迁移记录](migration.md#agent-手机对话与存储2026-12-01)。

### 2026-12-01 作者屏蔽规则编辑

- O04／R08。屏蔽原因和作者设置共用关键词规则编辑表单、根导航及保存状态。作者仍按原匹配规则存入独立作者列表，保存后原因列表重新计算。关键词和作者回归、封面尺寸和点击以及验证边界见[迁移记录](migration.md#作者屏蔽规则编辑2026-12-01)。

### 2026-12-09 单条收藏元数据刷新

- O06／R01。收藏事务提交后才发布已存元数据，活动目录原位刷新匹配条目。全部收藏保留原首副本；待完成的加载及批量通知继续使用原代次保护。目录和滚动验证入口为 `test/features/favorites/local_favorites_refresh_test.dart`。[A/B 和回归](performance-audit-20261209-favorite-metadata.md)

### 2026-12-09 大缓存重开路径归属

- 初始化在工作 isolate 中对至多 20,000 条缓存记录批量读取归属，超限或不适用时复用预编译查询。保留旧库升级、逐文件长度统计、清理前归属复核、容量淘汰及读写退出队列。`test/foundation/cache_manager_test.dart` 验证扫描与清理之间新归属、同键操作等行为。[首字节及内存对照](performance-audit-20261209-cache-snapshot.md)

### 2026-12-01 首页、收藏和设置性能

- O06／O10。首页历史摘要区分历史数据与收藏状态通知。收藏批操作进入弹窗时委托原窗口和数据库所有者捕获快照。设置队列复用 JSON 编解码结果。数据持久化、列表查询与选择、Agent 和阅读器的验证入口见[全项目性能记录](performance-audit-20261201.md)。

### 2026-11-29 阅读器浮层与设置首帧

- O09／R11／R12。手机 Gallery 移动时，阅读工具栏用 Prism 色调填充，停稳后恢复对应玻璃档位。齿轮侧栏遮罩后的阅读工具栏沿用画面面板的低成本材质策略，侧栏独立绘制。真实阅读器夹具验证连续选页、按住齿轮时的命令交接和退场后恢复。
- 阅读器侧栏与完整设置在首个就绪帧显示阅读设置项。亮度和颜色参数共用松手提交的画面调整机制，覆盖实时预览、取消、作用域、待写入期间卸载及键盘和无障碍步进。退役的动效包装和逐次写入路径单独清理。[测量、回归与设备验收范围](migration.md#阅读器浮层与设置首帧2026-11-29)。

### 2026-11-28 翻页时的设置读取

- R12 的手势目标校验、调光遮罩和底栏调光按钮通过 `ReaderPreferenceStore` 实时读取相关字段，沿用全局、设备、单本漫画的覆盖顺序与旧版长按设置。真实阅读器回归在两种工具栏状态下同时检查选页序列、滑块、控件重建及完整设置快照的读取上限。[实现与测量](migration.md#翻页时的设置读取2026-11-28)

### 2026-11-28 阅读器工具栏可见时的翻页性能

- R12 的收藏状态完成通知在可见时由底栏接收，状态失效仍由外壳重新绑定，即使工具栏关闭也保留快捷收藏。手机 Prism 滑块两侧的按钮保留 widget 和绘制记录，按键使用当前进度请求，旧内容身份的回调失效。页码、滑块、调光与玻璃采样仍使用现有更新机制。
- `reader_exit_integration_test.dart` 的真实阅读器夹具用同一横向 Gallery 分别在工具栏打开及关闭时驱动手势和音量重复输入，核对页码、滑块、画廊实例与两侧按钮的构建、绘制范围。[前后计数、验证和设备待验](migration.md#阅读器工具栏可见时的翻页性能2026-11-28)。

### 2026-11-28 手机搜索与收藏性能

- `lib/features/search/search_shortcuts.dart` 按视口和预布局范围构建快捷行。保留作者与标签分组、顺序、来源查找和行操作。导航栏把键盘边距传给停靠栏和视口，当前标签页与搜索转场仍由原状态持有。回归入口为 `search_shortcuts_test.dart`、`mobile_navigation_overlay_test.dart`、`mobile_search_focus_test.dart`。
- O06、R01、R02 的收藏快照与懒网格继续保留。局部搜索复用单次查询的词项和简繁变体，继续在当前文件夹查找。键盘调节视口高度时复用手机收藏网格。漫画行菜单延后到用户打开时生成。回归入口为 `local_favorites_refresh_test.dart` 和 `comic_list_test.dart`。
- R10 的画面弹层沿用 Prism。首开、重复打开、换书退场和墨水屏的既有回归在 Linux 下验证玻璃作用域和画廊重绘隔离。支持折射的渲染器仍检查实际采样记录。[基线、计数与真机待验](migration.md#手机搜索与收藏性能2026-11-28)。

### 2026-11-26 手机搜索液体铺展

- `lib/components/mobile_search_route.dart` 的共用转场从实测控件轮廓铺开，逐渐圆化到触点或输入光标。返回先淡出内容，再按缓起、加速、缓收的节奏贴回入口。详情作者、分类和标签沿用所在导航器与漫画源指定的目标。回归覆盖首页、顶栏、真实详情页和入口失效时的淡出。[基线与验证记录](migration.md#手机搜索液体铺展2026-11-26)。

### 2026-11-24 手机交互：第七轮

- 收藏左侧面板里，父目录点击和同行箭头下拉各自独立。子目录保持现有排序和可用状态，当前项打钩；搜索仍直接命中子目录与路径，关闭下拉不清除输入或关闭侧栏。宽屏和收藏编辑器不变。
- 手机暗色设置行与内容卡把触发位置的实际底色交给锁定 Prism 打开和收起的同一套变形过程。保留完整展开材质、玻璃档位、手势和减少动态效果。[65 项定向验证与复现范围](../development/mobile_ui_round7_20261124.zh.md)。

### 2026-11-24 手机交互：第六轮

- 收藏左侧面板的实际宽度为安全区 50%→75%；普通行用动态圆角轮廓裁剪固定、物理左对齐的内容，名称先可见、数量在右，长标题保留无障碍名字。标题、分组菜单和搜索框按实际宽度布局，列表滚动逻辑不变。可从系统／路由返回区内侧右滑开启，也保留目录标题原入口。
- 全局搜索展开改为 500 ms、非线性圆形扩张，系统减少动态效果、路由返回时长与键盘焦点门禁不变。[变更、55 项定向验证与截图夹具](../development/mobile_ui_round6_20261124.zh.md)。

### 2026-11-24 手机交互：第五轮

- 收藏左弹层保持卡片实际尺寸，拖动只改变裁剪窗口及露出位置；数量与名称在同一行、物理左／右，标题与操作始终在收起时可见。实际触点／光标圆形生长、最近与外层路由焦点检查，以及收藏搜索展开结束才请求输入。原查询、来源和选中文件夹不变。
- 读图过程中打开「调节画面」减少额外等待和背景采样，不用改变原阅读图像、控制器、面板档位或拖动提交策略来掩盖首开卡顿。[实际路径、99 项定向回归与设备边界](../development/mobile_ui_round5_20261124.zh.md)。

### 2026-11-24 手机交互：第四轮

- 40% 宽的左向目录面板同时保留垂直边距，用同一拖动调整宽高；窄态名称优先，展开、选择、滚动与 IME 保留。搜索改为真实触点原位不透明生长，完整覆盖后淡入页面，来源指定的普通／专用查询保持原值，第二次编辑结果不强行变成新页面。
- 放置新控件的实际入口包括搜索输入页的来源、多项参数、建议、快捷和历史，以及从屏蔽原因打开的关键词表单、阅读器调节画面。阅读滑轨预览不重建漫画或写临时值，松手按原作用域提交，取消和拖动面板不提交。[实现、90 项定向回归与设备边界](../development/mobile_ui_round4_20261124.zh.md)。

### 2026-11-23 手机交互：第三轮

- 手机设置与业务选择/诊断面板分流；共享控制件不引入 Agent → Settings 依赖。快捷上限是**每组两项而非总数两项**。来源作者查找保留来源目标及可见导航器；收藏搜索不换整个滚动树，目录名从物理左边打开浮层。保留既有持久化、焦点、懒加载、章节原序及原生阅读路径。
- [来源、实现、83 项有界验证和仍需设备验证的范围](../development/mobile_ui_round3_20261123.zh.md)。基线 `387b892`，产品 `cc1be15`，含最终无障碍回归的源码 `984ca59`；全量未运行。

### 2026-11-23 手机交互：第二轮

- 本轮基线 `36e67fe`、产品 `b9f41bb`、测试源码 `cae2296`。保留设置值/页面退出所属者、O/R 分页与大收藏约束；新组合仅改变手机展示。需保留：末端选择器、快捷最多两项和独立更多、阅读器无整片底色、固定半屏/随拖宽度、双入口与详情搜索、列表在位搜索、避让 Dock 和惰性卡片。见[实现、源码对照与回归入口](../development/mobile_ui_round2_20261123.zh.md)。

### 2026-11-23 Android/iOS 手机交互整改

- 基线 `d75a8d8`、产品 `7d813c1`。保留 O/R 阅读与存储约束、Agent 历史和模型动作；手机底栏与末项、即时菜单、设置、列表与阅读控件的合并保留项见[整改和验收清单](../development/mobile_ui_remediation_20261123.zh.md)。非手机样式保留，依赖 pin 不动。
- 检查委托到控件原件，32 项隔离组件测试通过；这不是完整 App 或真机测试。新 UI 文件归入架构清单，所需锁定包未全部获得；[迁移记录](migration.md#手机交互整改2026-11-23)。

### 2026-11-23 Android 插件编译 SDK

- C03。手机和 TV 共用的 Android 根工程把应用编译 SDK 作为插件库的下限。AGP 创建任务前对齐编译 SDK，各插件和手机／TV 变体继续执行 Release AAR 元数据检查。[迁移与验证记录](migration.md#android-插件编译-sdk2026-11-23)

### 2026-11-23 原生剪贴板编译 SDK

- C03。Android 根工程在 AGP 完成 DSL 配置时为两个原生剪贴板模块对齐应用的编译 SDK，覆盖手机和 TV Release 共用的 AAR 元数据检查。[迁移与验证记录](migration.md#原生剪贴板编译-sdk2026-11-23)

### 2026-11-23 Prism 翻译与分页测试

- Prism 的九个控件文案加入简繁字典，继续由 `translations_test.dart` 检查字典覆盖。R12 的 `gallery_precache_test.dart` 在下一页仍加载的情况下验证 PhotoView 与控制器的复用，并分别等待翻页和解码完成。[迁移与验证记录](migration.md#prism-翻译与分页测试2026-11-23)

### 2026-11-23 Android 与 SAF 构建兼容

- C01、C03。Flutter 3.47.9 的 Android 构建使用 Kotlin 2.3.21、AGP 8.13.2 和 Gradle 8.14。隔离 SAF 探针沿用应用的 Gradle 和插件版本，应用、SAF 插件与探针统一通过 `compilerOptions` 设定 JVM 17。手机／TV 的签名、ABI 拆包和 SAF 混淆产物校验继续使用原入口。[迁移与验证记录](migration.md#android-与-saf-构建兼容2026-11-23)

### 2026-11-23 Android/iOS 窄屏界面

- A01、A02、A14。共用顶栏的快捷动作组成可回弹的胶囊，更多菜单独立锚定，漫画详情复制菜单逐层返回。Agent 模型面板支持滑动收起，现有输入避让和会话动作沿用原入口。
- 「设置 → 外观」保存关闭、标准、极致三档。三个档位保留按压、底栏拖动和菜单动画。渲染器缺少 shader 支持时启用 Prism 的磨砂回退。手势、持久化、依赖版本及验证环境见[迁移记录](migration.md#androidios-窄屏界面2026-11-23)。

### 2026-11-18 分页动画与双页收藏回归

- R12 的 `page_navigation_test.dart` 验证动画中重复请求跳到目标页、下一段动画可以完成、旧动画晚到时页码与动画状态正确。`reader_exit_integration_test.dart` 打开工具栏验证双页选择提示、按原图页码查询及末页已收藏状态。验证结果见[迁移记录](migration.md#分页动画与双页收藏回归2026-11-18)。

### 2026-11-18 压力冷却跨前后台衔接

- O07 冷却计时基于最后一次压力信号，回前台查询后逐档恢复。分别在后台 20 和 40 秒的两项回归中，查询在剩余 10 秒或回前台时恢复。后台采样仍暂停。
- 同一批已知大小的图片访问按 64、128、192、256、384 MiB 等预算复算，较大的档位没有降低这批向前访问的模拟 miss。保留 1/16 和 192 MiB 上限，证据范围见[容量复算](../experiments/reader_trial_ab_20261118.zh.md#缓存容量复算与压力恢复)。

### 2026-11-18 低预算图片预解码

- O07 的 32 MiB 档位用前台新读数判定轻量预解码。640 MiB 门槛由现有 1/16 和 128 MiB 余量计算。压力通知仍立即降级并中止投机解码，30 秒冷却结束且复查达标即可在当前档位恢复。
- 低预算分页仅准备方向上的下一张，动画途中优先即将显示的图。连续／瀑布流等可见图片就绪后准备下一张。单任务准入含原生清理，远页预下载在正常预算下启用。179 项定向回归通过，Android 首显等待与内存峰值待测。

### 2026-11-18 分页跳页进度去重

- R12 的已有真机 Trace 中，两轮各 77 次选页均触发 152 次进度更新，其中 75 次是逻辑页已更新后的同页回报。Gallery 现判断视口回报是否需要发布新逻辑页，仍处理实际选页、预加载与墨水屏刷新。
- 六组 LTR、RTL、纵向及单／双页测试在修复前各次交接产生两次进度回调，修复后为一次。分页相关定向测试通过。细节见[慢帧追查](../experiments/reader_trial_ab_20261118.zh.md#跳页进度去重)。

### 2026-11-18 合并已复测的 #178 分页试用

- 按用户授权，将 `cc52be63` 合入 `codex/agent-center-tab` 的 `2be0cceb`。O07 的缓存压力恢复与帧后预加载合并生效。R12 的动画交接、同章节状态通知和收藏快照随试用分支进入开发分支。
- 合并后 182 项定向测试通过，覆盖预加载、缓存压力、分页连续性、输入、收藏状态与帧诊断。真机记录来自合并前试用构建，连翻 UI 长尾继续追踪。见[复测](../experiments/reader_trial_ab_20261118.zh.md)。

### 2026-11-18 #178 分页试用分支真机复测

- 用户在 120 Hz Android Release 试用版确认手动、音量连翻观感正常。四份原始诊断复算中，Next 手动 UI / Raster P95 为 1.120 / 1.871 ms。连翻保留 settle 的 VSync P95 为 8.378 ms，显示等待 P95 为 0.040 ms。
- 连翻仍有 UI P95 5.338 ms，对应 Prime 1.018 ms。其中两个可对齐慢帧在选页和跳页后。采样窗口、缺失阶段与完整性见[实测记录](../experiments/reader_trial_ab_20261118.zh.md)。

### 2026-11-18 关键词列表检测与原因定位

- O04 的列表规则用精确键索引、AC 自动机和 Unicode 合并正则检测。R08、R09 的原因窗口分批扫描，可见行按需定位一条命中。独立词搜索越过被拒绝的 UTF-16 代理对后继续匹配。
- Windows 定向测试通过 106 项。两轮 Dart AOT 基准中，1200 部漫画、每部 20 个标签、128 条规则的整批匹配中位数由 359–396 ms 降至约 32 ms。详见[可复跑基准](../experiments/keyword_filter_performance.zh.md)和[迁移记录](migration.md#关键词列表检测与原因定位2026-11-18)。

### 2026-11-18 Unicode 折叠与忽略大小写匹配

- O04 的忽略大小写文字检测改用相同的 AC 自动机。按运行时选择 Unicode 15.1 或 16.0 的简单折叠表，探测到其他版本时使用转义后的合并正则。独立词边界、标签精确索引和原因高亮遵循现有规则。
- Windows 的独立 Dart 和 Flutter 测试引擎各核对 4,643,628 对码点，实际匹配器与各自正则一致。213 项仓库定向测试与 1 项独立引擎核对通过。Windows AOT 复用快照的整批筛选中位数 30.023→21.257 ms。[对照及生成入口](../experiments/keyword_filter_performance.zh.md#unicode-折叠对照)

### 2026-11-18 阅读图片缓存压力恢复

- 在 `codex/agent-center-tab` 的 `97217db9` 基线上继续使用 O07 的可用内存读取、压力通知和缓存上限。前台低频复查，按 32 MiB 档位调整。收到压力后先冷却，再以新读数判定恢复，增长阈值另留 128 MiB 可用内存。
- Windows、Flutter 3.41.4 下，缓存预算、压力取消、预加载及画廊 54 项定向测试通过。设备上的预算变化和内存占用尚待 Android 测量。详见[迁移记录](migration.md#阅读图片缓存压力恢复2026-11-18)。

### 2026-11-15：Android Release 开发插件注册修复

- 用户回传 `d0db79cc` 的 Android 构建失败：`GeneratedPluginRegistrant.java` 引用了 `integration_test`，但 Release Java classpath 没有该开发插件。
- C03：Flutter 3.41.4 在 `--no-pub` 下也跳过按 Release 模式重新生成平台注册文件；前置普通 `pub get` 则包含开发插件，Gradle 的 Release 排除规则造成两者不一致。移除手机／TV Release 命令中的 `--no-pub`，使用 Flutter 自身的模式过滤；保留前置 `--enforce-lockfile`、顺序构建、原生缓存、签名及全部 APK 校验。不修改 SDK、生成文件或正式包依赖。
- 现有构建命令回归同时检查两种 flavor 允许重新生成注册文件。仅执行相应 Python 脚本测试，不在云端编译应用；推送后继续使用 `skip_tests=true` 的 Android Actions，不轮询。

### 2026-11-15：#178 对照 Prime 减少分页渲染开销

- Next 基线 `16f54ee4`，只读对照 Prime `2e287566` 与其 PhotoView 固定 `a1255d1b`。旧 Gallery 本身也是 PageView；保留两边相同的翻页时长／曲线及 Next 的图像／手势清理，不凭容器名更换架构。
- R12 布局热点改为类型化单字段实时读取，隐藏亮度面板／标题／动作按有效输入复用，隐藏控件停 tick；主题、语言、可访问性、ImageWork 和动作状态变化继续生效。18 次已缓存翻页在 192／32 MiB 同组对照中，整套设置解析 468→90、Widget build 13,392→3,354；这是宿主 Debug 工作量，不能称作 Android 帧率提升。
- O07 的预算、压力、分页两并发／四准入、窗口交接、显示结果复用及退出清理全部保留。诊断新增预算决策原因与查询／压力证据、拖动／回弹 vsync 间隔和连续慢样本；原 schema 2 与全局慢帧口径不变。
- 新增 Prime 同尺寸 32 张 2048×3072 图的设备脚本，正常阶段尊重真实预算、压力阶段使用系统通知；记录 RSS／缓存／活动加载，覆盖双向、取消／换向、空闲和多次重入。依赖为同一固定 Flutter SDK 的官方 `integration_test`，不升级生产依赖。
- 实际命令、最终验证及待确认的 GPU／呈现节奏问题见 [Prime 对照记录](../experiments/reader_paging_prime_178.zh.md)。最终定向回归 498 通过／23 跳过；按用户最新要求 Android Actions 设置 `skip_tests=true`，不再本地应用编译或追加验证，派发后不轮询；云端不声称手机已经达到旧 Prime 流畅度。

### 2026-11-15：#178 分页预加载、局部缩放通知与帧时间线

- 基线 `a11a583`；只对照上游 `v1.18.4-rc.2+251`（标签解引用 `c0c45979`）的早启动／复用行为，不整文件覆盖、不整合版本或扩大缓存。
- O07 保留预算及压力、任务错误所有权，分页在依赖就绪、命令发出和拖动初期更新窗口，保护当前／目标已启动解码，最多两个含清理中的任务、四个准入请求；多图窗口持续补位，反向与 RTL 使用逻辑页坐标。连续／瀑布流仍使用一个名额。
- 分页选择通过活动页通知重置缩放，不再 `setState` 重建整个画廊。诊断 schema 2 追加真实帧阶段时间、预加载排队／完成和相对翻页事件，沿用超预算口径和隐私限制。
- 基线同组 9 项回归全部复现失败，修复后对应检查通过；完整命令、验证计数、构建 SHA／结果及真机待测范围见 [#178 记录](../experiments/reader_paged_preload_178.zh.md)与[迁移记录](migration.md#178-分页预加载续修2026-11-15)。不将组件测试或合成 50 ms 排队实验当作 Android 显示等待／帧率结果。
- 产品提交 `32144e72` 已推送，最终定向 443 通过／23 跳过、静态分析通过；[Android 构建](https://github.com/tianjinsa/Venera-Next/actions/runs/43691908256) 首次确认同 SHA、运行中。按用户本轮新指示停止主动轮询，等待其完成通知与手机反馈，不把启动成功当成构建通过。

### 2026-11-13：按 runner 资源配置并发与测量

- 用户明确恢复工作流资源优化；保留原测试耗时分析基线，夹具／文件拆分继续暂缓。新增无依赖资源脚本及 composite action，质量、构建、PR 平台和 HarmonyOS 入口共享 CPU／内存预算；Linux 支持亲和性及标准 cgroup 限额，macOS／Windows 读取系统内存。
- Flutter 全量／TV 与 PR Windows 定向测试显式并发；消除原生编译固定两任务限制，共用 Cargo、CMake、CTest、Swift、Gradle 预算。Android flavors、Apple 平台及 Rustup 安装仍顺序／互斥；HarmonyOS 本地无预算时保留原默认值，冻结旧源码不修改。
- 关键步骤记录墙钟耗时与退出码，POSIX 附已退出子进程 CPU 及最大单进程 RSS，明确不当作进程树总内存或满载保证。命令失败保留非零退出码；现有 Gradle 参数通过安全多行格式保留，不输出参数内容。
- 本轮定向脚本回归与实际 Actions 验证见[迁移记录](migration.md#工作流计算资源调整2026-11-13)；全量仍仅在 Actions，按用户约定派发后至少 20 分钟再查询，不频繁轮询。
- 定向回归共 212 项通过；资源源码 `b6a41d62` 的[独立全量批次](https://github.com/tianjinsa/Venera-Next/actions/runs/43411014938) 已确认准确 SHA，初始 `in_progress`，不记为通过。其后只补文档，不为记录本身重跑全量。

### 2026-11-13：独立全量测试入口与构建依赖优化

- 新增 `tests.yml`，Actions 显示为「全量测试」，仅手动派发、无输入，直接以 `platforms=all / skip_tests=false` 运行现有 `analyze.yml`；手动事件不按最后一次文档提交缩减检查，不包含构建／签名／发布任务。
- 删除构建入口 `tests_only`，保留原平台选项和 `skip_tests=false` 默认。所选平台统一等待一次公共质量检查：失败不继续打包，已验证的发布调用保留跳过重复检查的路径；按平台族控制无关检查，不同平台组合独立质量并发键，原有签名、清单和平台特有测试保持。
- 根规则、两份 Skill、中英文构建指南同步新入口。新工作流契约 7 项与既有构建／签名／发布兼容 63 项定向回归通过；使用校验过 SHA-256 的官方 `actionlint 1.7.7` 验证定义及发布调用，无问题。版本、结构／架构和差异检查通过，未构建平台范围见迁移记录。不因入口重构重跑已通过的阅读器全量。
- 阅读器最终源码 `a5222bcab780c58e4ea3097c1f0c8a3a51eb4b80` 的 [Actions 43401061170](https://github.com/tianjinsa/Venera-Next/actions/runs/43401061170) 最终 success；所有质量任务通过，安装包任务按原测试专用模式跳过。后续仅文档与工作流改动不冒充该 SHA 的新全量结果。

### 2026-11-13：图片完成卡顿反馈稿与 CI 等待

- 新增 [U12](../feedback/U12-reader-image-completion-stutter.md)，按上游阅读性能模板与用户第一人称直接说明问题、影响和模式差异；不展开 Prime 修复历史，简述同步字节工作并链接当前仓库 `a5222bca`。实际构建／来源、阅读环境和手机诊断未提供的部分保留待填项，不编造原版或真机验收。
- 当前 12 份缺陷／组件稿、6 份建议，共 18 份；索引、候选和未来单一 PR 映射同步，U11 仍撤出。未创建外部 Issue 或 PR。
- 按用户要求停止每分钟的本地 CI watcher，远端全量继续验证 `a5222bca`；先等运行满 20 分钟再查看，未完至少间隔 10 分钟，两份 Skill 同步。本轮只修改文档并核对模板、链接、计数和差异，不重启测试或构建。

### 2026-11-13：阅读首帧预热与内存压力调度

- 开发基点 `8bb1b343`，实际分支 `codex/agent-center-tab`。核对 Prime `2f55f730` / `3bd8de94` 与历史设备记录，确认 O07 缓存机制已迁入；原记录没有证明低内存是唯一根因，不能将旧设备结果当作 Next 当前验收。
- 连续／瀑布流继续预下载远端字节，并仅在可见图片就绪、未建议延迟加载时预解码下一张，本地图片同样覆盖；预热与显示共用 provider 构造、尺寸预算和缓存键。高速滚动不新增投机解码，换页／换所有者／退出撤下旧订阅。
- 画廊与连续视图共用有界串行预解码，最多四个请求；读取、codec 和首帧的实际收尾完成后才启动下一项，排队项在准入前不解析图片。内存压力或较小缓存预算通过只读许可通知及时取消预加载，保留其他可见消费者及 Next 的任务／错误所有权。
- 首帧就绪通过独立通知进入已有帧后视口更新门禁；缓存尺寸未变化时也继续预热，后续动图帧不重复触发。回归入口为 `comic_image_progress_test.dart` 的同尺寸重载与重复帧。
- 下载完成阶段另有确定的同步分配：普通 `List<int>` 累积图片字节，并在缓存写入准入时再次复制为整型列表。改为 `BytesBuilder` 与 `Uint8List` 独立快照，保留排队后调用方修改输入的隔离、分块进度及源回调／清理协议；回归入口为 `cache_manager_test.dart`、`images_test.dart`、`image_config_ownership_test.dart`。
- 用户进一步澄清非全量测试可以在云环境运行，只有全量放在 Actions；两份 Skill、根约定及中英文构建指南同步。已通过本地调度／首帧／压力回归 28 项、缓冲／缓存／网络所有权回归 83 项；全量仍以准确 SHA 的 Actions 为准。不将宿主测试时长称为设备帧率／GPU 完成证据，实际链接和结论见迁移记录。
- 连续／瀑布流、画廊、裁剪和退出兼容另 234 项通过、23 项按原条件跳过。新增 `tool/reader_byte_buffer_probe.dart` 及[同步字节准备对照](../experiments/webdav_reader_performance.zh.md#2026-11-13-agent-分支续修)，只验证该阶段的字节与宿主耗时，不代表 Android 帧率／峰值内存或全部卡顿已消除。

### 2026-11-13：按模板归并正文并补齐原版现象

- 用户最新确认：上游清单内保留的缺陷都在最新原版 1.18.4-rc.1 存在，覆盖早期只记录 U06/U07 原版确认的旧范围；公开稿移除二次开发版本及尚未原版复测的表述。此前已撤出的原 U11 仍只作分支回归记录。
- 17 份稿件按对应上游 YAML 的字段名称与顺序排列；缺陷的问题说明、现象与影响并入“实际行为”，建议的当前不便并入“需求场景”，去掉额外自建小节。设备型号继续为 `【设备型号】`。
- U01 补齐进入大收藏夹、从其漫画详情返回、点搜索唤起输入法三个卡顿场景。MediaQuery 全量订阅与整表重复计算作为排查线索，不声称已记录键盘动画每一帧都重建整页。
- 维护索引、候选与交接同步；仅文档修改，核对模板字段/顺序/选择项、原版表述、占位符、分类、链接与差异，不启动本地测试或新 CI。

### 2026-11-13：撤回原 U11 的上游缺陷归类

- 按用户明确更正，标签导航问题只确认发生在 agent 新增的关键词屏蔽原因封面详情入口，责任涉及上游代码、新功能代码或适配关系，尚未确定。双导航器夹具不能代替原版已有入口的证据。
- 原 U11 稿移为[分支回归记录](keyword-reason-detail-navigation.md)，从上游 Issue 清单与独立缺陷 PR 范围移出；当前公开稿为 11 份缺陷/组件稿与 6 份建议，共 17 份。E04 保留为新功能建议，导航适配按该功能的正确性需求评估。
- R08 的分支修复、功能与回归继续保留；索引、候选、交接及更新日志同步。本次仅文档变更，核对分类、计数、相对链接和差异，不启动测试或新 CI。

### 2026-11-13：反馈稿改为本人视角并补全现象与影响

- 当时按用户更正重写 18 份公开稿（其中原 U11 后续已撤出）：第一人称并补充问题/实际现象/影响。该轮增加的额外小节已在最新模板修订中撤掉，字段顺序以模板为准。
- 当时全稿使用 `【设备型号】` 并保留 Android 15、骁龙 7gen2+、12 GB 环境。该轮未知二次开发构建占位符已在用户确认全部保留缺陷均存在于原版后删除；U11 后续撤出上游范围。
- 同步反馈索引、候选索引及 PR 交接写法，避免下次又写回第三人称排查记录。本次只修改文档，做模板字段、占位符、链接和差异的轻量静态核对，不启动本地或重复 CI 测试。


### 2026-11-13：反馈交接与 Actions 默认测试

- 用户要求默认在 GitHub Actions 测试；更新两份 Skill、根入口及构建文档。`build.yml tests_only=true` 复用完整质量门禁并强制不跳测试，全部安装包 job 关闭，普通构建默认行为保留。
- 本地全量在环境恢复后已无 runner、无完成摘要：日志最后为 2271 通过、52 跳过，另有源事务崩溃恢复 `settingsPartial` 用例 30 秒超时。不记为通过，不武断判断 OOM；不再启动 Cloud 测试，后续以准确 SHA 的 Actions 为准。
- 当时新增 18 份独立反馈及[集中 PR 交接](../feedback/README.md)，保留 U01–U05，拆分 U05a/b，补 U06–U11 和 E01–E06；原 U11 后续已移至分支回归记录，当前上游清单为 17 份。用户原版确认的编号 2/4 对应 U06/U07，环境为 1.18.4-rc.1、Android 15、骁龙 7gen2+、12 GB，机型由用户手填。
- 文档静态核对覆盖上游模板必填标题、18 稿计数、相对链接和 tests_only 的各安装包门禁。没有创建外部 Issue/PR；未来从上游另建一条分支集中一个 PR，不能整合整个 Agent 分支。


### 2026-11-13：阅读加载跳动及原因详情标签导航

- 来源：用户反馈及 Prime `2e28756` 的 `lib/pages/reader/comic_image.dart` / `images.dart` 行为。补入遗漏的 100 毫秒进度合并和连续阅读双线性采样；保留 Next 的图像任务、取消、白边裁剪、TV 预算与既有缓存政策，不用 Prime 整文件覆盖。
- R12 新复现：上方占位图从 300 高变为 200 高时，下方正在阅读的图片上移 100 像素。滚动代理仅记录当前已解码阅读页的几何，初次加载的占位项不覆盖历史/显式跳页目标，在 Flutter 尺寸协调阶段补偿实际尺寸差，保留拖动/惯性活动并在首个绘制帧生效；支持横向和反向，明确翻页/换章时失效旧锚点。
- R12 前章预取修复：请求开始时的页码会过期，原实现还丢弃局部偏移。现在待滚动结束后插入，基于插入时的可见项及 leading edge 恢复；取消/旧 generation 不插入。
- R08 导航修复：agent 新增原因封面入口的详情在根导航器，而 `ComicPageActions.onTapTag` 硬编码主导航器；改用当前详情上下文，标签/作者的查询、来源与选项保持；普通卡片也使用所在页面上下文，支持从搜索结果/推荐继续进入详情，普通列表详情兼容。这说明新增入口下的失配机制，不确定上游与新增功能的责任归属。
- 新增回归入口：`comic_image_progress_test.dart`、`waterfall_loading_stability_test.dart`、`test/features/comic_details/tag_navigation_test.dart`。真实验证及未验证范围见迁移记录本轮章节。

### 2026-11-13：整合上游 `482810d`

- 仅在 `codex/agent-center-tab` 合并上游四个提交，未修改 fork 的 `main`。保留上游 `1.18.4-rc.1+250` 版本推进、菜单锁、白边裁剪、收藏多选快捷操作、鸿蒙能力门禁及发布恢复流程；未创建版本或发布产物。
- A01–A16：Agent 入口、协议、工具、存储及所有回归文件保留，上游未触及这些实现。O01–O10：历史分页/复合主键/队列、封面调度、作者过滤、缓存与颜色设置保留。R00–R12：收藏不做关键词过滤、缓存筛选与当前导航器、24×24 两行页码、异步保存/退场/调光均保留；封面状态同时遵守上游的封面区域约束和窄宽/大字号布局，收藏多选合入上游键盘及宽屏快捷操作。
- C01–C06：保留单任务 Android 全 8 包、fork 签名、skip_tests、范围检查与各平台缓存；发布校验仍在创建草稿前执行。M01–M02：维护和启动 Skill、固定分支/身份/验证记录规则保留。
- 合并冲突逐段处理：翻译和变更记录保留两方新增项；收藏测试同时保留计数历史夹具与上游根导航器；发布测试按当前单任务产物及上游草稿流程校验。实际检查结果随本次修复最终验证更新至迁移记录。


### 2026-11-10：测试耗时分析留档

- 保存[测试耗时分析与接续记录](../development/test_performance_analysis_20261110.zh.md)和配套统计快照，以 `dee61e8` 为源码基线，记录默认 2 进程、文件内串行、编译队列、599 个测试文件、真实资源夹具、覆盖率与范围分类等证据。
- 区分已确认事实、待测量占比及待审查候选，保留全量中止与分批验证边界；未认定大量测试无用，未执行性能优化或调整 CI。
- 用户决定当前暂缓解决；根 `agent.md` 增加接续入口，后续复用既有分析，不自动重新跑基准。本轮仅保存文档和统计摘要，未运行 Flutter、Python 测试或新的性能基准。

### 2026-11-10：全量检测等待修复与封面页码布局

- 基点 `7ba5a0e`，工作分支 `codex/agent-center-tab`。定向提取 CI run `42800686662` 的失败标记及堆栈，发现 14 项布局检测、6 项调光保存、3 项外壳显式亮度失败，以及后续两项各 10 分钟超时；没有逐行阅读全部日志。
- 阅读测试夹具在删除临时库、恢复设置前排空真实数据准入队列，避免已接受写入保留旧测试的 fake async Zone；新增延迟写入回归。异步门禁以有界真实时间等待，兼容覆盖率和繁忙文件系统。保留原始会话归属及最终退出等待断言。
- 全量覆盖率轮次另发现双监听图片测试的单帧等待竞争，`test/features/reader/display_image_provider_test.dart` 改为等待真实原生帧交付，继续验证两个消费者和退出准备/恢复，不修改图片提供器的产品逻辑。
- 修复 R06 页码重叠，R10 保留实时调光并恢复独立外壳输入契约。参考 Prime `codex/agent-center-tab` 的角标布局意图，仅改相关 Next 实现。
- 验证：首轮定向 33 项通过；全量覆盖率到 35 分钟预算中止，5984 项通过、155 项跳过，另有上述图片等待失败；修正后的失败项与剩余文件补跑 348 项通过，TV 89 项通过。严格分析、格式、结构/架构/版本、依赖与工具自检、Python 293 项（跳过 7 项）及差异检查通过。未做原生构建和真机验收，不记为最终单轮全量全绿。
- 最终验证结果与范围见[迁移记录](migration.md#全量检测等待与封面页码布局修复2026-11-10)。

### 2026-11-10：修复提交 `d28e4bd`

- 全量 Flutter 测试运行一次，约 12 分 29 秒：6251 通过、155 跳过、13 失败；其中 10 项是旧本地漫画屏蔽预期，2 项是新增后台退出的重复错误上报，1 项为测试着色器资源错误。
- 修正后仅重跑受影响的本地归档可见性、平台效果、阅读退出和后台保存四组：193 通过、23 跳过、无失败；着色器测试独立复跑通过。没有再声称完成第二次全量测试。
- 1200 项收藏/筛选/选择/导航、关键词/作者原因及删除、只读扫描、设置 Element/文字矩形回归通过；TV 门禁 89 项通过。
- Python 仓库脚本共运行 293 项，7 项跳过，其余通过；严格分析、格式、结构/架构、版本、锁定依赖来源/许可证检查通过。
- 标准 Flutter 渲染、真实字体的竖屏/横屏大字号画面菜单和保存/错误图标截图检查通过；未进行 Android/Apple/Windows/HarmonyOS 原生构建或真机帧率测量。
- 详细命令、初次迁移验证及限制保留于[迁移记录](migration.md#迁移回归修复核对2026-11-10北京时间)。

### 2026-11-10：建立长期登记表

- 登记全部 8 个开发提交的 Agent、性能/数据、阅读交互修复及构建更新，增加根 `agent.md` 的阅读和同步约束。
- 审查源仓库 `218f102`，登记尚未整合的冲突点及 Issue 候选；未合并上游，未向源仓库提交 Issue。
- 本次仅修改维护文档：Python 仓库脚本 293 项、7 项跳过，其余通过；结构/架构/版本、文档路径与编号完整性及 `git diff --check` 通过，未重跑全量 Flutter。上游核对的 5 项小范围探针及其证据边界见迁移记录和 Issue 候选。

### 2026-11-10：阅读退场、封面导航、调光与 Skill 入口

- 扩展 R05/R08/R10，保留退场的原阅读视图，原因封面独立进入详情，调光在预览和当前作用域保存值间正确衔接。
- 新增 M01–M02，将维护/启动流程保存为可发现 Skill，由根规则直接引用；仅这两个 Skill 目录加入版本控制，其余本地 Agent 目录仍忽略。
- 新增 12 项定向回归通过；严格 Flutter 分析、Python 293 项（跳过 7 项）、结构/架构/版本及 Skill 检查通过。用户因额度不足要求跳过测试，已停止未完成的全量测试并继续提交推送；不记为全量通过，不再启动测试。
- 详细验证范围及中止原因见[迁移记录](migration.md#阅读退场原因封面导航与调光续修2026-11-10)。

### 2026-11-16：#178 ADB 真机对照准备

- 用户要求独立性能分支，本轮在 `codex/reader-page-turn-adb-perf`，起点 `97217db9f0c40549b15acef528abc339eb1998d4`；Prime 只读参考远端 SHA `2e287566c6fad11b0085bbdf4a528e507021ec61`，不使用其当前其他分支工作树冒充基线。
- `benchmark/reader/` 提供准确 Git 导出、独立测试包、512 张固定本地大图、原通道实体音量输入、低开销观察器、ADB/Perfetto 和 Profile VM 导出。原始 Trace、APK、设备记录默认忽略。O07/O08/R12 行为尚未改变。
- 测量脚本四项语义回归通过，Next 导出入口 Dart 分析通过。Release APK 正在准备，尚未获得严格 A/B 数据，未判定根因、未宣称真机改善。

### 2026-11-16：#178 快速离散音量键实机基线

- 两版独立 Release 测试包已安装并确认 512 页、120 Hz、192 MiB；Android 的 8 秒 duration 输入均只有两个事件，实体长按校准按用户要求稍后进行。固定间隔的单次 DOWN/UP 序列单独标记，不冒充实体长按。
- 100 次快速离散音量键全部进入 Dart。Prime 前进 50 页、动画/跳页 50/50、CPU 3338 ms；Next 前进 34 页、动画/跳页 100/0、CPU 5909 ms。UI P95 分别 3.726/3.943 ms；单轮不作为最终验收。支持下一轮只改动画交接的实验，尚未修改产品代码。
- 保存有效 Next Profile CPU/Timeline 和两版 Release Perfetto；当前 FrameTimeline 无测试应用 Surface，电源轨为空，不能声称已测出实际呈现掉帧率或 GPU 功耗。切后台返回后 Next 的 32 MiB 轮次单独保留，后续对照统一新进程与预算核验，不夹带修改缓存策略。
- 工具补齐显式设置初始化、宿主生成无损本地夹具、独立 Gradle 配置和准确 APK/源码散列。4 项测量口径测试、3 个 Dart 工具入口定向分析通过；完整报告在 benchmark/reader/report.md。未运行本地全量测试。

### 2026-11-16：#178 动画交接单变量实验

- R12：`ReaderController.toPage` 在已有 pending 动画时走原跳页路径，空闲保留普通动画，不丢按键、不改变频率；旧 generation 完成不能清除新目标。Gallery 根据前一视觉页判断 EInk 刷新，兼容逻辑页先提交的跳页交接。
- 真机固定 120 Hz／192 MiB、100 次约 53 ms 间隔的离散 DOWN/UP：Next 前进 34→50 页，CPU 5909→4710 ms；Prime 50 页、3338 ms。Next UI P95 3.943→4.050 ms 未改善，仍非最终验收；实体长按按用户安排稍后校准。反向与完整限制见 `benchmark/reader/report.md`，原始 Trace 仅本地保存。
- 控制器／音量／真实 Gallery 定向 53 项通过，额外手势／预取／压力 35 项通过，相关 Dart 分析通过。退出集成 184 通过／8 失败，未修改的起点源码独立导出也同名 184／8，记录 Windows 夹具／时序基线失败，不宣称全通过。未运行全量 Actions，未推送。
- 用户澄清连续触摸为上一段松手动画结束前再次拖动，后续采样以原始 DOWN 到达前的 PageController 滚动状态核验覆盖；不把短输入间隔、FrameTiming 或 cache 调用数直接写成掉帧／解码结论。O07/O08 缓存预算与退出所有权未修改。

### 2026-11-16：#178 隐藏工具栏通知真机实验

- R12：保留当前页收藏状态读取供快捷收藏，菜单隐藏时不因读完成重建外壳；失效通知仍重新绑定，菜单可见时结果、错误／重试和收藏状态仍正常更新，不改变 ImageWork 或存储队列。
- 实际 FrameTiming 与 Perfetto 证明固定连续拖动的 UI 尾部主要在 Running；Widget Timeline 关联到选页及收藏异步完成后的两次外壳重建。单变量通知修复的两轮 Release UI P95 为 1.224／1.142 ms，对照复测 2.929 ms；≥2 ms 帧由约每页两次变为一次。保留实际选页数和 PSS 波动，不宣称整体 CPU 稳定增益；120 Hz／192 MiB 不变。
- 新 `shell_favorite_notifications_test.dart` 在旧版重现、修复后通过，覆盖隐藏控件连续性、关闭菜单的快捷收藏、外部失效重查、可见菜单结果；连同外壳／收藏控制器／手势共 25 项通过，相关分析通过。此前退出集成同名 8 项 Windows 基线失败仍未算作通过。
- 缓存音量键 UI P95 仍约 3.84 ms、CPU 基本不变，下一轮单独检查按键导航的视口／外壳通知；实体长按校准仍待用户方便。数据、原始文件边界与注入器一次被终止的无效轮次见 `benchmark/reader/report.md`。未推送或运行全量 Actions。

### 2026-11-16：#178 实体校准与视口通知合并

- R12：实体音量减键已记录完整 repeatCount、同一 downTime、271 次原生／Dart 事件，持续约 19.78 Hz；自动回放前 8 秒的 152 次事件，两版均验证原生序列一致。保留实际持键时长与原生／通道延迟的区别，不将界面提示的 8 秒当作实测。
- ReaderState 保留即时视口所有权，帧后只发布最终所有者变化；同一视口回调换绑不再额外通知。Profile 原记录 100 次按键有 200 次绑定交接、250 次 shellUpdate，Perfetto 主要为 UI Running。
- 两轮 120 Hz／192 MiB Release 校准回放选页均 77 次，UI 总时间与 ≥2 ms 帧减少，缓存按键 CPU time 2344→2046／2028 ms。UI P95 没有改善，不能宣称长尾或长按验收达成；下一轮继续限定导航更新范围。PSS 波动、预算拦截的 Profile 和完整指标见 benchmark/reader/report.md。
- 自动模式／Gallery／连续视图定向 59 项及相关 Dart 分析通过，覆盖首挂载、同帧交接、替换、晚到卸载和 dispose。缓存预算、内存压力、存储队列与退出所有权未修改。未推送，未运行全量 Actions。


### 2026-11-17：#178 同章节导航更新范围

- R12：ReaderController 分离同章节页／动画通知，ReaderState 保留 targetValidity、唤醒与布局取消检查，仅更新 Gallery 外壳；连续视图、章节、设置和布局变化仍完整更新。真实阅读器六种方向／单双页测试确认保留内容子树，打开工具栏后页码新鲜，模式切换替换视口。
- 120 Hz、同五张 120 MiB 驻留／192 MiB 上限、零读取解码的两轮对照：Next UI P95 4.991/4.614→4.560/4.008 ms；Prime 4.325/4.003 ms。CPU time 2339/2153→2367/2108 ms，未发现稳定整体 CPU 增益。保留最小修改；r1 仍有 10.447 ms 尖峰，不能声称长尾和实体长按验收完成。
- 控制器／自动模式 61 项、真实阅读器定向 8 项及相关 Dart 分析通过。历史同名八项 Windows 退出集成基线失败未重新算作通过。方向、章节、压力预算和存储队列未删减。
- 记录实际温度、频率及预算校验失败轮次；不同日期／频率的长按不作数值收益对照。Prime 渲染路径、官方新测试与 RC.3 的区别见 benchmark/reader/prime-render-flow.md，统计见 results/navigation-scope.json。未推送或启动全量 Actions。


### 2026-11-17：#178 章节图片收藏状态缓存

- R12／图片收藏：ImageFavoriteManager 只保留最近使用章节的页码集合，以 history、连接 generation、漫画、来源和 eid 为键；缓存命中仍进入原队列并检查 captured access。SQLite 同步行变更钩子只失效、不查询或通知，其他管理器在同连接的收藏写入也能失效。整库／外部导入沿用 notifyChanges，重开连接和 dispose 清除／释放观察。
- 读取失败不缓存 false，回滚后重新查询，提交成功但图片文件清理失败仍失效。未知状态保持不可触发收藏及无 false toggled 语义；仅移除查询加载动画，真实收藏保存仍显示忙碌反馈。
- 49 项原有收藏准入／管理器／控制器／外壳与按钮用例通过；新增 9 项真实 SQLite 用例在修正夹具 App 路径初始化后复测通过，覆盖 SQL 复用、章节／来源隔离、其他管理器和排队写入、回滚、清理失败、外部通知、连接替换、错误重试和 dispose 后排队读取。相关 Dart 分析通过。
- Release 1,000 条固定生成收藏、100 次按键／50 次选页、五张 120 MiB 驻留、零图片读解码、120 Hz／192 MiB：SQL／整部漫画解析 50→0，状态请求仍 50；修改前 CPU time 2174/2214/2169 ms、后 2081/2067 ms，UI P95 前 4.067/3.872/4.003 ms、后 3.836/3.797 ms。频率均约 2.16–2.23 GHz，温度／PSS／RSS 及原始统计见 benchmark/reader/results/favorite-status-cache.json。未将这项小幅收益认定为全部长按卡顿根因。
- 原始 CPU、Timeline、Perfetto 和 APK 只保留本地；未推送、未启动全量 Actions、未改图片缓存预算或内存压力恢复策略。

### 2026-11-17：#178 手势实时设置读取合并

- R12：`ReaderState.createGestureRequest.targetCurrent` 每次有效性检查仅解析一次实时设置、读取一次布局，原结构、内容、章节、所有权、设置及路由准入不变；不跨调用缓存，不使正在排队的手势忽略设置变化。
- 同向 20 次拖动的 Release 前—后—后—前四轮：20 DOWN、18 次滚动中重按、160→179、192 MiB、相同驻留和 19 次图片读取／未命中。相邻 UI P95 1.092→.963、1.191→1.087 ms；进程 CPU 2590→2595、2992→2890 ms，未发现同幅稳定总 CPU 增益，PSS 区间重叠。保留实际频率与温度差异，不靠提高频率、降低输入或加缓存换取结果。
- 同参数 Profile 的 ReaderSettings.resolve 包含样本 19→9（总样本 1113／1232），GC 主事件均 3 次；仅为调用路径证据。真实 Reader 四项设置无 build 变更／恢复及页变更用例 1 项，相关手势 30 项和定向分析通过。统计与限制见 `benchmark/reader/results/gesture-settings*.json`、report.md。
- 动画、PhotoView reset、预加载调度及压力预算未修改；未推送或启动全量 Actions。


### 2026-11-17：#178 单向验收与预加载候选复测

- 仍在用户指定的独立性能分支，Prime 稳定工作树只读。归档 12 个严格 120 Hz／192 MiB 单方向长按与触摸窗口、同观察器原始 Next 对照、最终实体事件和不同触摸节奏；实体主观体验由用户延后，不记为已验收。最终67严格预算仅一对正向有效，剩余预算不足计划不冒充完成。
- O07／R12 预加载做两次单变量实验：A 仅合并帧后，B 在 A 上仅由接受选页更新窗口。单独 128 MiB 组只降低测试上限，完整 24 MiB 解码不变，不改变生产策略。A 未减少窗口工作；B 在16个重复窗口中减半重排，图片就绪检查通过，但正向两轮 CPU 增约5–7%，反向不稳定，因此撤回全部候选产品／测试修改，保留公开补丁和数值证据。
- 候选各25项 Gallery、33项输入／连续性／旋转／压力回归及定向分析通过，不能替代性能要求。先前8项 Windows退出夹具基线失败仍未算通过；未启动全量Actions或在本阶段推送。报告、脚本与结果见 benchmark/reader/report.md 第七／八轮；大型 Trace、截图、安装包与用户诊断仍仅本地。


### 2026-11-17：用户指定预加载 B 独立试用

- 用户已知候选未获默认采纳，仍明确要求推送供完整构建体验；在测量提交9c1e9d59上另建codex/reader-precache-selection-test，恢复与封存B完全相同的Gallery产品和回归变更，不向agent-center-tab或main合并候选。
- O07／R12试用差异：命令／滚动只记录方向，只有接受选页及生命周期变化更新邻页窗口，并合并至帧后；内存压力即时取消、dispose与内容替换、原队列／并发、完整按键与200ms动画保留。58项定向回归和相关Dart分析复测通过。
- 公开保留正向CPU增约5–7%的限制；正式包仍是用户原67be06fc，主观缓存场景接近Prime不归因新预加载。后补真实漫画settle中位8.353ms、仍有25ms长尾；标为测试漫画的新文件与前轮缓存导出字节相同，不计新轮次。推送与CI应绑定本试用提交，结果以实际run为准。


### 2026-11-17：预加载首显与帧请求诊断

- R12／O07：用户四轮日志复核为旧首显 pending 0/49、新策略 50/55，预加载领先量约101→41ms；产帧改善与图片等待必须分别验收。脱敏数字和散列在 benchmark/reader/results/precache-lead-user.json，原始内容只保留本地。
- 增加可选的采集相对页坐标导航诊断接口、独立包真实纹理解码夹具与纯帧请求观察器；不强制额外产帧，不修改生产缓存或采样容量。两项 Python 配对语义验证通过；Gallery 候选和诊断合计77项定向回归、相关Dart分析通过，候选真机结论另记。
- 沿用用户指定的 codex/reader-precache-selection-test 独立试用分支，不合入通常开发分支；后续预加载修复和最终测量分阶段提交。流程和边界见 benchmark/reader/precache-lead.md。

### 2026-11-18：提前排队与 VSync 订阅定位

- R12／O07 的 `gallery_view.dart` 在命令或拖动初期登记目标后，统一由帧后回调执行邻页窗口，保留 pendingPage 优先、同帧合并、共享任务、压力即时取消和退出清理。诊断关闭时直接返回原动画 Future。
- `gallery_precache_test.dart` 补验 LTR、RTL 和纵向在接受选页前就启动下一张，以及下一次命令交接共享读图。77 项定向回归、21 项基准脚本测试和定向 Dart 分析通过。
- 原图第 1–50 页首次显示就绪由 40/49 到两轮 49/49，动画内产帧 P95 约 8.37 ms。原图仅三轮有效，资源结果保留限制。旧 Trace 的 18 次长间隔可定位到原生订阅晚于中间一次 VSync 分发。详见 [首显与对照](../../benchmark/reader/precache-lead.md)和 [VSync 分析](../../benchmark/reader/vsync-dispatch.md)。

### 阅读设置与标签建议（2026-11-29）

- R12／O07：齿轮在已登记的交互暂停下打开原 SideBarRoute。当前模式按字段解析，图片视图限本次同步构建复用设置。通过齿轮首个可见帧、返回重开、调光与事务设置测试维持这些约束。
- 全局搜索与结果页共用 `appendTagSuggestions`。空尾词跳过词典，特殊候选、词典次序、标签数量及简繁切换由 `tag_suggestions_test.dart` 对照。[测量条件和结果](migration.md#2026-11-29-阅读设置入场与标签建议)

- 手机「屏蔽原因」在 Prism 的附件高度约束内使用 0.68 的封面宽高比，封面和规则各自处理点击。手机首页「稍后再看」整卡共用一处圆角按压反馈，子项保留独立操作。见 `keyword_rules_widget_test.dart` 和 `read_later_test.dart`。
