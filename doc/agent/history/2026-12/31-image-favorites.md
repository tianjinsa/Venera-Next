# 图片收藏、画廊滚动与旧版导入

2026-12-31（UTC） · [O10、O17](../../register/performance.md)

个人分支 `codex/agent-center-tab` 快进至 `681026fda6ea` 后开始。此前已优化阅读器单图收藏和首页切换，本次追踪整库读取、已加载列表的交互、预览和批量写入。没有修改数据库格式或依赖锁文件。

## 实现与边界

- `db6da04e` 原先每次比较都遍历两本漫画的图片。现在累加章节长度，只在本轮排序保存数量或比例，保留数量筛选优先级和零页分母的比较行为。
- `a001a69c` 按漫画和来源分组，在同一事务内按章过滤。保留章节 ID、重复页的删除次数、重复章节序号和回滚语义。用固定种子 81733 构造 500 组删除请求，对照旧实现逐列比较，全部一致。
- `344c1ef4` 超过 100 本或图片章节 JSON 超过 256 KiB 时使用只读后台连接。历史操作队列等待连接关闭，已有事务继续使用原连接。列表、画廊与首页各自合并未完成读取期间的刷新，20 次连续通知连同初次读取只触发两次统计。替换管理器或退出后忽略旧结果。`ba198725` 登记排序和刷新文件。
- `4c52e030` 统计按游标逐本汇总，排行仅保留标识、文本和计数。读完或遇到异常均释放语句。列表仍需返回完整模型。
- `99a2b2f0` 预览按显示尺寸及像素密度等比解码，画廊宽度向上取 24 物理像素的倍数。缩略图在内存中区分尺寸，磁盘、查看和保存仍使用原图。修正列表重排后旧状态仍显示上一本的问题。`bb2b7b77` 网格列数取自视口，滚动时不再替换所有子项的构造器，窗口变化仍能重排。
- `2da8bc5d` 横向列表按每格 98 加两边各 4 逻辑像素定位，避免大幅跳转时逐张构建中间页。保留首尾位置和现有间距。
- `98757588` Pica 旧库导入按漫画和来源分组，再索引章节和已有页码。保留先写已有记录再写新增记录的顺序，以及已有标题、章节和图片键。

## 对照实测

Linux x86_64，Flutter 3.47.9，Dart 3.13.7。同机合成数据，云主机负载有波动，绝对耗时仅供参考。下表给出耗时中位数，单位为毫秒。排序和删除使用 Dart AOT，按旧、新、新、旧（ABBA）复测，单组预热 2 轮后测 9 轮，每版 18 个样本。排序探针抽取页面实际方法及辅助函数，使用与统计基准相同的模型样本，只计已加载列表的筛选及排序，按 ID 顺序校验。删除使用内存 SQLite，计入事务及剩余行数查询，准备数据在计时外。

| 操作 | 调整前 | 调整后 |
| --- | ---: | ---: |
| 1,200 本、89,953 张按数量排序 | 63.348 | 0.549 |
| 同库按收藏比例排序 | 71.959 | 0.435 |
| 同库筛选超过 50 张再按标题排序 | 5.823 | 0.346 |
| 删除单章 5,000 张 | 86.418 | 5.249 |
| 删除 1,800 本各 3 张 | 181.732 | 57.077 |
| 删除单张 | 0.048 | 0.030 |
| 大库列表读取期间主事件循环的最长间隔 | 130.056 | 21.730 |
| 同次完整列表读取 | 130.056 | 175.551 |
| 同规模统计，包含读取和后台任务 | 150.883 | 102.254 |
| 画廊连续滚动 25 步 | 731.686 | 322.181 |
| 横向预览 180 张首尾跳转 | 624.234 | 49.800 |
| Pica 导入 3,000 本各 2 章、每章 3 页 | 454.131 | 199.956 |
| Pica 导入单章 8,000 页 | 97.817 | 33.307 |

- 大库读取用预热后的 WAL 文件对比同步读取与自动分流。新旧按 ABBA 顺序各 18 个样本。每 1 毫秒记录主事件循环间隔，含收尾间隔。后台调度降低最长停顿，但整批返回约慢 35%。20 本小库仍同步，耗时 1.819 → 1.962 毫秒。单张删除首次测得 0.029 → 0.062 毫秒，复测方向相反，差异只有数十微秒，未确认收益。事件间隔不能直接换算真机帧率。
- 统计基准 `1ed9f0d0` 每本 6 章，按索引加 8000 设随机种子，每章 1–24 张。独立子进程排除建库占用，预热两轮再测 7 轮。用同一脚本对比 `681026fd` 和当前代码，ABBA 各 14 个样本，三组排行及总数校验值均为 `982740716`。两次进程峰值 RSS 从 86.55–86.64 MiB 降至 17.52–17.72 MiB。该值仅代表统计进程。
- Flutter 组件测试实际解码 1536×2048 PNG，读取 `ImageInfo.sizeBytes`。原图 12 MiB，2 倍屏列表 192×256 为 192 KiB，画廊样例 288×384 为 432 KiB。原图字节保持一致。
- 画廊用 Flutter 调试测试、300 张缓存命中图片、800×600 视口和 1 倍像素密度。每轮从偏移 400 开始，每步移动 16 逻辑像素，计入一次 pump，预热 2 轮再测 7 轮。相邻步骤持续挂载的图片组件含缓存区，实例复用从 0/7,644 到 7,644/7,644。
- 横向预览同样使用 800×600 视口与已缓存图片，首尾交替跳转，计入一次 pump。首次分开运行得到 523.316 → 111.468 毫秒，表中为同一进程按 ABBA 复测的中位数。每组预热 2 次后各取 7 次，每版合计 14 次。两版间距均为 106，滚动上限均为 18313.2 逻辑像素。
- Pica 在同一 Flutter 调试进程中交替执行旧、新导入逻辑，预热 2 轮，各测 9 轮。按页、章节、漫画顺序生成交错记录，每次清空测试图片表，计入跨库事务，排除建库与读回校验。

## 复跑与验证

依赖使用本地缓存与现有锁文件。在线解析试图调整依赖，改用 `flutter pub get --offline --enforce-lockfile` 和 `dart tool/prepare_prism.dart`。Dart AOT 基准依赖可动态加载的系统 SQLite 3。要对比起点，在临时目录取出旧版本的模型、行转换、仓储和统计四个文件，再让相同基准通过相对路径引用它们。其他临时计时探针未纳入仓库。

```bash
work=$(mktemp -d)
bench=benchmark/image_favorites/library_statistics_bench.dart
for part in models row repository statistics; do
  file="image_favorites_${part}.dart"
  git show "681026fd:lib/features/history/$file" > "$work/$file"
done
sed 's@package:venera_next/features/history/@@g' "$bench" > "$work/baseline.dart"
dart compile exe --packages=.dart_tool/package_config.json "$work/baseline.dart" -o "$work/before"
dart compile exe "$bench" -o "$work/after"
for version in before after after before; do "$work/$version"; done

flutter test --no-pub --reporter expanded --concurrency=3 \
  test/features/image_favorites/*_test.dart test/features/history/image_favorite*_test.dart \
  test/features/history/{attached_history_repository,history_repository,history_refresh_widget}_test.dart \
  test/features/reader/image_favorite*_test.dart \
  test/features/sync/{pica_import_storage,pica_import,legacy_pica_reader,favorites_import}_test.dart \
  test/foundation/{base_image_provider,base_image_provider_shutdown,image_provider_release,photo_view_image_ownership}_test.dart
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed $(git diff --name-only 681026fd -- '*.dart')
python3 .github/scripts/check_structure_imports.py
python3 .github/scripts/check_architecture_dependencies.py
(umask 022 && python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py')
python3 .github/scripts/tests/test_agent_docs.py
git diff --check 681026fd
```

最终定向测试覆盖 31 个文件，242 项通过。静态分析、21 个 Dart 文件的格式、导入边界、架构依赖、文档索引和差异检查均通过。Python 脚本测试 366 项，359 项通过，缺少 PowerShell，跳过 7 项 Windows 命令行检查。未运行全量工作流或平台打包，未测真机帧率、整机内存、真实网络源及用户数据库。
