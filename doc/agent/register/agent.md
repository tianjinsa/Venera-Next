# Agent 功能（A01–A16）

[登记表索引](../branch-change-register.md) · [迁移与验证](../migration.md)

这些功能来自 `89338dd`，源仓库当前没有 Agent；合并时不能因为上游缺少对应功能而删除入口、配置、工具或测试。

| 编号 | 必须保留的行为 | 实现与回归入口 |
| --- | --- | --- |
| A01 | 手机/宽屏独立 Agent 入口，旧启动索引 0/1/2/3 映射为 0/1/3/4，Agent 惰性初始化。Android/iOS 窄屏浮动底栏松手提交选页，取消时保留当前页。按住期间该位置的标签或图标变更时取消这次选择。Agent 角标跟随按标题分配宽度后的实际图标，点击角标仍由底栏选页。手机顶栏、正文与安全区整体过渡，快速折返复用离场页。切入已有消息的 Agent 页时加载动画位置固定，首屏历史定位完成再显示。空会话直接显示。TV 主界面从内容左缘进入侧栏，按右恢复内容焦点，窄屏跳过屏外收藏夹。侧栏宽度变化时复用内层导航器，跨过布局分界才切换上下栏。底部标签快速折返时从当前高亮宽度继续。 | `lib/app_shell/main_page.dart`、`lib/components/navigation_bar.dart`、`lib/components/mobile_dock_inset.dart`、`lib/features/agent/agent_integration.dart`，`test/agent/agent_page_test.dart`、`test/components/mobile_ui_test.dart`、`test/app_shell/mobile_tab_scene_test.dart`、`benchmark/agent/agent_tab_bench.dart`、`lib/features/favorites/favorites_page.dart`、`test/components/navigation_bar_insets_test.dart`、`test/features/discovery/discovery_pages_test.dart`、`test/components/navigation_bar_lifecycle_test.dart` |
| A02 | 切换页面后继续运行；运行、待确认、未读提示；应用最终退出先停止任务并等待持久化 | `lib/features/agent/agent_session.dart`、`lib/main.dart`；`test/agent/agent_session_test.dart`、`test/app_runtime/application_host_test.dart` |
| A03 | Chat Completions、Responses、Messages；流式/非流式、思考、工具续接、取消。复用连接时保留逐请求取消、代理设置和认证边界。 | `lib/features/agent/agent_protocol.dart`、`agent_http_adapter.dart`；`test/agent/agent_protocol_test.dart`、`agent_protocols_test.dart`、`agent_http_adapter_test.dart`、`agent_tls_pool_test.dart` |
| A04 | 模型编辑/复制、服务商模型发现、分页搜索、图片能力、请求补丁。手机模型 ID 框可直接选择上游模型，密钥框可切换显示或粘贴 | `lib/features/agent/agent_model_settings.dart`、`agent_model_discovery.dart`；`test/agent/agent_model_editor_test.dart`、`agent_model_discovery_test.dart`、`agent_model_picker_test.dart` |
| A05 | 多轮任务、停止/重试/重新生成/编辑重发；运行中插入与 FIFO 队列各自保留 | `lib/features/agent/agent_controller.dart`、`agent_queue_view.dart`；`test/agent/agent_controller_test.dart`、`agent_message_queue_test.dart`、`agent_chat_interaction_test.dart` |
| A06 | 依据实际用量压缩上下文，保留原历史及成对工具调用/结果 | `lib/features/agent/agent_context.dart`、`agent_wire.dart`；`test/agent/agent_context_controller_test.dart` |
| A07 | 图片/纯文本附件的校验、预览、持久化、清理；Android 原生相册和取消恢复；文件选择令牌正确释放 | `lib/features/agent/agent_images.dart`、`agent_files.dart`、`agent_file_picker.dart`；`test/agent/agent_image_picker_test.dart`、`agent_images_resources_test.dart`、`agent_text_files_test.dart` |
| A08 | `comic_read_cover(covers)` 批量 1–10 张封面、逐项结果、跨协议多图历史，兼容旧单图调用 | `lib/features/agent/agent_tools_cover.dart`；`test/agent/agent_cover_test.dart` |
| A09 | 会话搜索、切换、重命名、多选删除，资源用量与附件清理。各长度会话均在后台读取，连续选择只提交最后一个有效结果。主动切换首次可见即贴底，手机当前会话叠加左上角勾标和底色，标题位置、宽度不变，管理模式沿用多选标记。搜索只通知历史面板，不触发消息跟随滚动或重建聊天和展示区。重新打开面板保留查询。全量历史达到 128 段或估算存储达到 2 MiB 后，输入检索使用只读后台连接，连续输入只发布最新结果。等待期间保留列表并停用旧结果操作，失败可重试。所选大小随勾选增减，换结果后重新核对，宽屏侧栏操作允许换行。 | `lib/features/agent/agent_history_view.dart`、`lib/features/agent/agent_store.dart`；`test/agent/agent_session_test.dart`、`agent_images_history_page_test.dart`、`agent_text_files_page_test.dart`、`agent_history_entry_test.dart`、`test/agent/agent_mobile_surfaces_test.dart`、`lib/features/agent/agent_controller.dart`、`lib/features/agent/agent_page.dart`、`test/agent/agent_page_test.dart`、`test/agent/agent_history_search_test.dart` |
| A10 | 漫画管理工具覆盖源、搜索、分类、榜单、评论、收藏、稍后再看、追更、历史、本地、下载、屏蔽、统计和导航；分页和逐项回执 | `lib/features/agent/agent_app_bridge.dart` 及 `agent_tools*.dart`；`test/agent/agent_more_tools_test.dart`、`agent_storage_tools_test.dart` |
| A11 | 源日志、分页代码读取/搜索、精确编辑、限额备份和还原；替换走 Next 事务/回滚，安装更新走来源服务 | `lib/features/agent/agent_tools_code.dart`、`agent_app_bridge.dart`、`agent_source_backups.dart`；`test/agent/agent_more_tools_test.dart` |
| A12 | Bing、Google、Tavily、DeepSeek 独立配置且默认关闭；验证码/限流如实失败；来源去重 | `lib/features/agent/agent_web_search.dart`、`agent_search_browser.dart`；`test/agent/agent_web_search_test.dart`、`agent_web_search_settings_test.dart` |
| A13 | Responses/Messages 的原生联网、思考和引用续接；按协议真实能力提供功能 | `lib/features/agent/agent_protocol.dart`；`test/agent/agent_native_search_test.dart`、`agent_protocols_test.dart` |
| A14 | 长流式内容分块复用、逐行显现、折叠与 Markdown 拖动。围栏代码在开放、关闭和重开历史时使用独立主题、语言高亮与横向滚动。手机列表延伸到输入区后方，键盘或输入区高度单独变化时更新底部留白，复用历史与当前消息列表。上下文行与编辑控件共用的圆角外框跟随浮动底栏的左右边距与最大宽度。贴底时平滑跟随，离底时保留位置，减少动态效果时直接更新。后台解析和高亮按版本复用。首次贴底，离开后恢复锚点，向上补历史和向下翻回均保留在读内容的屏幕位置，展开或横滑代码仍可复制全文。切入时从底部分帧提交历史行、段落和缓存结果，首屏不显示排版中间帧。翻阅时从靠近当前内容的一端分帧排版，手势和惯性滚动保持连续。代码折叠仅预览末四行，按钮在底部。 | `lib/features/agent/agent_page.dart`、`agent_turn_list.dart`、`agent_markdown.dart`、`agent_floating_composer.dart`。`test/agent/agent_long_content_test.dart`、`agent_markdown_scroll_test.dart`、`agent_stream_tail_test.dart`、`agent_floating_composer_test.dart`、`agent_chat_interaction_test.dart`、`agent_history_scroll_test.dart`、`agent_markdown_worker_test.dart`、`agent_message_view.dart`、`agent_code_block.dart` |
| A15 | 手机顶栏展示按钮右上角显示数量，角标与图标共用点击目标。展示懒加载、元数据复用、局部查询、批量通知；完成持久化后才报告写入成功 | `lib/features/agent/agent_app_bridge.dart` 及 Next 数据管理器；`test/agent/agent_showcase_performance_test.dart`、`agent_storage_tools_test.dart` |
| A16 | `read_web(pages)` 批量 1–5 页，提取 Markdown、分页、缓存、取消及响应限额；不执行网页脚本或下载图片 | `lib/features/agent/agent_web_reader.dart`、`agent_web_readability.dart`；`test/agent/agent_web_reader_test.dart`、`agent_web_readability_test.dart` |

表内省略目录的 Agent 实现文件位于 `lib/features/agent/`，Agent 测试位于 `test/agent/`。

配置、密钥、会话、附件和源备份保存在本机独立 `agent/` 目录，常规备份/WebDAV 不自动包含；进程内后台运行不承诺杀进程后继续。稍后再看复用 Next 收藏夹，离线 `Unknown:<type>` 保留数值身份；批量操作等待 Next 队列，保留收藏层级、原收藏时间、撤销快照及源替换事务。具体适配见[迁移记录](../history/2026-11/10-foundation.md#对-next-数据服务的适配)。
