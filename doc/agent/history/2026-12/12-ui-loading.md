# 确认按钮、Agent 首帧与后台读取

[月目录](README.md) · [登记表](../../branch-change-register.md) · R13 A01 A09 A14 O01 O11

从远端 `codex/agent-center-tab` 的 `81c3eb5907c4b9d9034319c078b3f04ad983c270` 快进后开发。以下均为 Cloud Linux、Flutter 3.47.9 调试组件测试与回放。

## 复现和处理

- `c5909055` 核对了删除本地收藏夹截图。内层 Wrap 按顶部对齐，48 高的文字按钮与 32 高的胶囊按钮中心差 8 个逻辑像素。修复前删除弹窗和两种通用弹窗测试均测出 8。改为按行居中，并让手机内容弹窗操作区使用可用宽度。复测覆盖提交中指示器、280 宽与两倍字体换行。评分弹窗在 260 宽、2.5 倍字体时右侧和底部各溢出 20，改为仅缩放星级，按钮按内容增高。
- `817c7664` 原切入路径先后在整页和工具栏下方绘制进度条，320 × 740 回放中进度条在过渡结束时下移 28.5。短会话从头布局，历史弹层选择则从末尾开始。现在共用末尾定位，保留离底阅读锚点。切入时先在原加载层下排版，等待已挂载的历史行和 Markdown 段落完成，预取和持续输出不阻塞显示。延迟解析 16 帧，再跟踪 40 帧，核对进度条矩形和首次可见后的末段坐标。实际导航重进检查 24 帧，历史弹层用两个各 120 条的会话往返，每次检查 25 个可见帧。
- `5f55b2d4` Prism 卡片只有选中语义时默认不改底色。手机卡片内加主题色，左上角叠放不接收手势的勾标，多选时关闭。320 宽、两倍字体下核对同一标题前后矩形和最大宽度完全一致，标记不与标题相交。
- `f8a64c30` 统计页原先每次构建同步查询三次。改用历史读取队列和后台只读连接，在同一事务读取总时长和精简排名。连续通知合并，失败可重试，滚动中刷新仍有进度。长副标题原先与时长共用两行省略，窄屏时长改为单列。使用一万条记录，按序号生成 100 至 1000000 毫秒的时长，五次独立计时取中位数。旧路径仅排序及解码全记录为 77.40 毫秒，另有求和与计数。新路径从调用到收到完整后台结果为 25.98 毫秒，首次 86.56 毫秒。两版均返回一万项和 5000500000 毫秒。后台耗时包含等待，不能换算为界面帧率。
- `f71bcb84` 3000 条带相对脚本地址的合法目录共 236671 个字符，原同步解析五次中位数 25.47 毫秒。下载与保存校验对达到 32768 个 UTF-16 码元的目录使用后台解析。浏览页按需构建行，加载期间搜索第 3000 项，返回后验证结果与清空搜索。统计页和源目录均检查了等待期间进度条重绘及用户操作。

## 验证范围

在仓库根目录用 `flutter test --no-pub -r expanded` 分组执行。以下文件名省略 `_test.dart`。调试期间修正统计测试空列表类型，并等待滚动完成后再检查时长，以下为最终结果。

- 并发 3，弹窗与收藏 161 项通过。components 下 mobile_action_layout、app_dialog、async_confirm_dialog、async_confirm_dialog_ownership、input_dialog_ownership、loading_dialog_lifecycle，comic_details 下 dialog_route_ownership、reaction_lifecycle，favorites 下 favorite_confirmation_ownership、create_favorite_folder_dialog。
- 并发 3，Agent 与导航 106 项通过。agent 下 agent_mobile_surfaces、agent_markdown_worker、agent_glass_dialogs、agent_history_entry、agent_session、agent_page、agent_images_history_page、agent_text_files_page、agent_markdown_scroll、agent_long_content、agent_stream_tail、agent_chat_interaction、agent_floating_composer，另含 mobile_tab_scene、mobile_ui。
- 并发 2，历史 67 项通过。reading_stats_layout、history_manager、history_repository、history_pagination、history_page、history_pager。
- 并发 3，漫画源 116 项通过，source_update_shutdown 的 Windows 专用测试跳过 1 项。source_catalog、source_repositories、comic_source_page、source_failure、source_inspection_widget、source_import、source_update_ownership、source_update_shutdown。
- 并发 1，`benchmark/agent/agent_tab_bench.dart` 通过。390 × 844、关闭玻璃，空、8 对、80 对问答各切入四次，有历史时加载条每次连续 14 帧可见。首次切入 8 对和 80 对时最慢 pump 分别为 171.81 和 116.26 毫秒。仍有调试长帧，未采集设备帧时。
- 严格 Flutter 分析、19 个 Dart 文件格式、结构边界、架构依赖、版本同步、Git 依赖和差异空白检查通过。未运行 Flutter 全量、Android 手机或 TV 真机测试。
- `python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py'` 首轮两项 Debian 架构子测试因默认 umask 0077 创建 0700 控制目录失败。仅在测试子进程设置 `umask 022`，复跑 366 项，359 通过、7 跳过。
