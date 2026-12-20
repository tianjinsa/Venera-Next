# 阅读器图片收藏用例等待预读收尾

2026-12-20 · [O08](../../register/performance.md) · 起点 `f94c204c`，测试修复与本记录同一提交。Linux x86_64，Flutter 3.47.9，Dart 3.13.7。

## 复现

`favorite request rejects a replaced database and frozen reader` 单跑 8 次均通过。覆盖率模式下，在临时副本跟踪注册表的任务，第 2 次卡在 `await closing`。替换数据库、取消旧请求及冻结断言均已完成。单次 `pump` 后，阅读会话和 `GalleryModeState.cache` 发起的 `ReaderImagePrecache` 任务仍未关闭。优化前的 `00297529` 用相同方式做 30 次对照，其中 1 次出现相同等待，经过 250 毫秒真实时间仍未关闭，继续推进测试帧后完成。

再用文件内已有的 `_LocalReadGate` 控制第二张图，在开始关闭后 150 毫秒放行。原测试放行后仍挂起，外部诊断进程到时中止。修复后读取完成且注册表如期关闭。测试改用已有的 `_pumpUntil` 推进帧并给真实 I/O 执行机会，继续等待原关闭 Future。所有同步冻结断言、旧请求失效断言和产品实现保持不变。

## 验证

- `flutter test --no-pub --coverage test/features/reader/reader_exit_integration_test.dart` 按名称筛选通过，临时副本连续 30 次通过。整文件 218 项通过，23 项仅在 Windows 上运行。
- `flutter test --no-pub --concurrency 3` 定向运行阅读器图片收藏、收藏通知、预读、阅读会话及基础图片任务和选择操作共 12 个文件，167 项通过。
- `dart analyze test/features/reader/reader_exit_integration_test.dart` 无问题。未在本地运行全量测试或平台构建。
