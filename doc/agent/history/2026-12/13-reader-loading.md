# 阅读器加载背景与删除收藏夹点外取消

[月目录](README.md) · [登记表](../../branch-change-register.md) · R04 R13 O08

从远端 `codex/agent-center-tab` 的 `86fc2b601a699e499d2bbce8f7809599b9be23b2` 开始。环境为 Cloud Linux 和 Flutter 3.47.9。

## 复现与修复

- `9de2082c` 原来单图等待和加载错误共用带底部返回按钮的组件，测试在解码尚未完成时找到了多余的返回图标。PhotoView 的自定义等待和错误分支会绕过成图的背景绘制，透明区域露出滤镜外的底色。另在章节准备时复现了自定义亮度遮罩缺失。现在等待时只显示小进度圈，背景复用图片的装饰配置，章节准备也应用阅读亮度。章节准备保留左上角返回，单页失败保留返回和重试。
- `3546a304` 原异步确认路由统一禁止点击遮罩关闭。改为只给本地删除收藏夹开启点外取消，沿用保存中的返回限制。修复前点击弹窗外部后仍能找到弹窗。修复后在真实 SQLite 夹具中确认原文件夹、两条收藏、当前选择与追更设置都未变。手机布局还核对了取消、确认与提交指示器的中心位置，提交中点外不会关闭或重复提交。
- `b04656b6` [全量测试 #10](https://github.com/tianjinsa/Venera-Next/actions/runs/49005916298/job/150733805790) 中，共享图片交接的第二个阅读器在断言时还没有收到图片。旧测试在本地通过，未能确认上次失败根因。用同文件已有的限时等待方法取代固定推进一帧，在图片送达或出错时结束，仍要求成功收到图片且源只加载一次。未改图片交接实现。

## 验证

- 在原生解码器返回首帧后暂停传递，启用暖色夜览、强度 0.5 和阅读亮度 50%。在章节准备、单页等待和实际显示后读取画面左边距同一点的 RGBA，三次完全一致。核对小圈为 20 × 20，图片等待和显示时均没有额外返回键，连续切换三个章节仍显示对应标题。深色主题用损坏的 PNG 分别测试返回书库和恢复文件后重试。
- 临时回放另测两条正常返回路径，均通过。复用 reader_exit_integration 的手机夹具，停在单图首帧等待时，分别触发系统返回和点击展开后顶部工具栏的返回按钮，200 毫秒后放行首帧，两次都回到书库。
- 在仓库根目录运行 `flutter test --no-pub --concurrency=3 -r expanded`，以下 16 个文件均省略 `_test.dart`。首次 435 通过、23 跳过，新增损坏图片返回测试在等待错误提示时超时。两个损坏图片测试共享了已结束测试的缓存操作队列。让每个测试分别创建并释放自己的临时缓存后，同组复跑 436 通过、23 项 Windows 专用测试跳过，无失败。
  - `test/features/reader/` 下 reader_exit_integration、display_image_provider、comic_image_retry、gallery_page_continuity、loading_history、shell_presentation、brightness、platform_effects、gallery_precache、image_precache、waterfall_loading_stability。
  - `test/features/favorites/favorite_confirmation_ownership` 和 `test/components/` 下 async_confirm_dialog、async_confirm_dialog_ownership、mobile_action_layout、app_dialog。
- 另用 `flutter test --no-pub --concurrency=2 --coverage -r expanded` 运行 display_image_provider 和 comic_image_retry，15 项全部通过，含全量 #10 曾失败的共享图片交接用例。
- `flutter analyze --no-pub --fatal-infos --fatal-warnings`、10 个 Dart 文件的格式、结构导入、架构依赖、版本同步、Git 依赖与差异空白检查通过。使用 `umask 022` 运行 `python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py'`，359 通过、7 跳过。
- 未运行 Flutter 全量或安卓手机、TV 真机测试。像素对比取自 Flutter 测试渲染结果。
