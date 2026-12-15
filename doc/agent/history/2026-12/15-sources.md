# 漫画源首次调用、封面重复刷新和 Agent 输入区对齐

[月目录](README.md) · O02 O03 O12 A01 A14

`codex/agent-center-tab` 从干净的 `db4fa864` 快进到 `d166664137546262a20fca993c06af6a277af0b8`。本轮提交为 `c8971126`（JS 与请求诊断）、`261dea94`（源运行与封面刷新）、`832f0518`（Agent 外框）。

## 首次读取为什么会过早

启动与重载先登记全部脚本，再独立调度初始化。用受控测试源在 `init` 里等待手动释放的 Promise，读取属性时统计次数。修复前，初始化尚未开始就读了一次属性，访问未建立的线路数组时抛出 TypeError。初始化已正常返回却没有建立数组的对照源也能产生相同堆栈。仅凭堆栈无法确定设备上发生的是抢先读取、停用了刷新，还是源内部刷新失败。

- 每个脚本实例在登记前建立自己的等待条件。详情、章节、搜索、图片配置和异步操作只等当前实例，在线收藏在此之后才检查登录状态。启动仍可立即返回，慢源不影响其他源。下载恢复只还原暂停任务，续传读取经过同一入口。
- 重载后的同名源有独立状态。安装和更新等事务提交后才放行，回滚或关闭时取消尚未派发的读取。已派发的调用继续等待实际结果并清理引用。
- 用测试 Zone 单独推进 15 秒截止时间。启动等待超时后，原 Promise 仍受数据操作队列管理。迟到的成功使新调用恢复，迟到的异常替换后续读取看到的超时原因。安装超时仍等实际 Promise 结束再回滚。没有为具体源补默认值或更改任何源脚本。

## 封面和诊断

- 同书请求的等待方曾在取址失败时立刻再取一次。修复后一次源读取由多个调用方共享，只有旧候选地址失效且尚未取址时才保留手动重新取址机会。等待慢源的两张封面让出两个名额，已就绪源的第三张封面可先处理。缓存版本、成功后回写和失败冷却继续有效。
- 正常取消按类型分类，保留超时、实际 JS 异常和资源释放失败。相同文字的普通异常继续记录。原始错误与堆栈随结果传递，已记录的失败在封面层不重复上报。别名解析中的引用释放失败不会触发图片恢复回调。
- 锁定的 flutter_qjs 只转发首次拒绝的理由，没有 Promise 标识和后续已处理通知。在一次同步调用内临时保留脱离原生引用的诊断，按返回 Future 的错误类型和完整文本移除至多一条匹配。该次调用未返回的独立拒绝仍会报告，挂起的返回值也不会无限推迟报告。此判断只覆盖桥接调用边界，不能识别任意脚本内部的全部 Promise 关系。

## 输入区

Prism 只公开底栏的纵向预留。把当前版本的横向布局规则放进 `MobileDockInset`，用五项 `FloatingNavigationBar` 的真实渲染矩形核对整个输入区。原侧距 8，胶囊侧距 21，较宽窗口还会居中并限制宽度。普通和玻璃两种样式都检查了 320、393、500 逻辑像素宽度、两倍文字、空会话、已有消息以及键盘弹出后的附件选择、输入、发送与停止。独立页面没有底栏约束时保持原布局。

## 验证范围

Linux，Flutter 3.47.9、Dart 3.13.7，使用项目锁定的 QuickJS、Rhttp 与 SQLite 原生库。以下四组依次运行，69 个文件共通过 986 项。10 项受 Windows 平台条件限制。未在本地运行全量、打包、访问真实漫画站或进行 Android 真机对照。

| 组别 | 文件 | 通过 | 跳过 |
| --- | ---: | ---: | ---: |
| 漫画源、数据操作、下载与阅读 | 23 | 486 | 0 |
| JS 引擎和引用生命周期 | 11 | 91 | 1 |
| 封面、网络、图片、历史与详情 | 27 | 314 | 9 |
| Agent 与移动导航 | 8 | 95 | 0 |

```bash
flutter test --no-pub --reporter expanded --concurrency=3 \
  test/features/comic_source/source_{action_completion,archive_completion,capabilities,comic_completion,comments_completion,data_admission,failure,image_config,installation,instance_identity,lifecycle,mutation_recovery,parser,setting_callback_ownership,thumbnail_completion}_test.dart \
  test/foundation/{app_data_operations,res_failure}_test.dart \
  test/features/reader/chapter_loader_test.dart \
  test/features/local_comics/download_{queue,task,retry,task_store,shutdown}_test.dart
flutter test --no-pub --reporter expanded --concurrency=3 \
  test/foundation/js_{callback_completion,cookie_admission,engine_lifecycle,engine,immediate_callback,native_contract,owned_result,read_completion,reference_bytes,release_failure,result_descendants}_test.dart
flutter test --no-pub --reporter expanded --concurrency=3 \
  test/foundation/{comic_cover,base_image_provider,base_image_provider_shutdown,cached_image_provider,image_provider_release,read_image_provider}_test.dart \
  test/network/{app_dio,app_dio_lifecycle,request_scope,cover_validation,image_config_ownership,image_loading_config,image_request_shutdown,image_http_lifecycle,image_stream,shared_image_requests,shared_request_stream}_test.dart \
  test/app_runtime/comic_covers_test.dart \
  test/components/comic_cover_test.dart \
  test/prime_migration/{thumbnail_request_queue,history_page}_test.dart \
  test/features/comic_details/{comic_details_page,comments_lifecycle,reaction_lifecycle,thumbnail_image,thumbnail_pages,archive_download}_test.dart
flutter test --no-pub --reporter expanded --concurrency=3 \
  test/agent/agent_{floating_composer,chat_interaction,page,stream_tail}_test.dart \
  test/components/{mobile_ui,navigation_bar_insets,navigation_bar_lifecycle}_test.dart \
  test/app_shell/mobile_tab_scene_test.dart
```

`flutter analyze --no-pub --fatal-infos --fatal-warnings`、本次变更的 Dart 格式、`dart tool/check_git_dependencies.dart`、`git diff --check`、`check_structure_imports.py`、`check_architecture_dependencies.py` 和 `release_version.py --check` 均通过。 在 `umask 022` 下运行 `python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py'`，359 项通过、7 项跳过。
