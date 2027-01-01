# 下载断点、归档传输、长目录与本地阅读

2027-01-01（UTC） · [O02、O18](../../register/performance.md)

在 `codex/agent-center-tab` 从 `f0a934c98676d0a9df76086ea583a851167dc8d8` 开始。此前的封面优化已覆盖漫画列表、图片收藏与评论。本轮检查下载列表、实际写入路径、长目录选择和本地阅读入口。

## 变更与边界

- `3228d737` 每章只准备一次目录。用下一页下标向前填补并发位，已写完的成功页释放任务对象。已调度范围内仍保留未完成和失败项，游标只跨过连续成功页。跳过缺页时仍记录原位置。推进后立即保存一次快照，不设置等待时间，不跨越尚未处理的错误。保留原快照格式、任务所属书库、取消清理和补页流程。分组缺页说明只展开一次章节表。单独用首图延迟的 500 页任务检查，完成后任务表保留的页面对象从 500 个降为 0 个。这是表内对象数，未测进程峰值。
- `1952223f` 用 `BytesBuilder(copy: false)` 接收 HTTP 字节块。单块可直接交给写队列，小包合并后写入。保留原来的 16 KiB 阈值、分段偏移、串行写入和续传文件。对照过 128 KiB 阈值，本机大块响应下写入次数相同，未采用。
- `b28f860e` 队列变化更新列表，进度只更新当前行和控制栏。用任务实例区分同 ID 的恢复对象。封面按可用高度、文字缩放和设备像素比等比缩小，保留原文件。
- `b213389f` 选择窗口用集合判定已完成的章节，仍按目录顺序全选，手选保留点击顺序。打开本地漫画时已有的历史位置优先，分组缺省位置仍使用最后一个命中组里的首个本地章节。直接命中首章时不建整本索引。
- `4eff209e` 提供[可跨版本复跑的下载基准](../../../../benchmark/network/download_bench.dart)。

## 测量

Linux x86_64，Flutter 3.47.9，Dart 3.13.7，Flutter 调试测试。主机负载有波动，以下为同机合成负载的中位数。耗时单位为毫秒。

| 场景 | 调整前 | 调整后 |
| --- | ---: | ---: |
| 300 页，图片到达后立即落盘 | 1,207.423 | 781.659 |
| 同一负载，首图等待最后一页开始请求 | 1,033.070 | 727.634 |
| 本机回环 HTTP，8 MiB 加 317 字节尾块 | 524.031 | 208.458 |
| 下载列表 80 次进度通知与 pump | 1,050.616 | 428.206 |
| 5,000 章，打开下载选择的同步部分 | 78.763 | 7.156 |
| 同一目录，「全部下载」回调 | 38.903 | 1.020 |
| 本地阅读定位，后半已下载，平铺目录 | 28.995 | 0.495 |
| 同一目录，分成 500 组 | 32.176 | 0.483 |
| 1,000 章分 20 组，生成 250 章的缺页说明 | 17.536 | 0.816 |

- 前三行按旧、新、新、旧的顺序运行。每个进程各场景预热一次，再测 5 次，每版共 10 个样本。图片使用同一张 1×1 PNG、5 个下载位、真实文件与队列原子替换。计入恢复时首次保存及每次快照长度查询，排除数据库登记与最终读回。逐页校验 PNG 和末次游标。正常到达时快照从 301 次、10,729,828 字节降到中位 28 次、998,120 字节（27–28 次）。首图延迟时降到中位 2 次、71,292 字节（2–3 次）。字节数为各次 JSON 文件长度之和。真实网络下若每页之间都足够保存一次，快照次数可能不变。
- 表中前三行采用最终提交的基准代码，图片任务计时到队列完成回调。早一轮用相同负载和顺序，图片任务计时到测试用的运行 Future 完成。三项的中位数分别为 949.926 → 562.889、1,081.605 → 466.405、511.531 → 135.945 毫秒。两轮均单独汇总，避免混用计时边界。
- 归档分为 2 MiB 一段，最多 4 段并发，计时含 HEAD、请求、文件和续传状态写入。计时后逐字节验证。回环测试主要反映本机处理开销，不能推算外网下载速度。
- 下载列表复用 `downloading_page_test.dart` 的任务替身。20 个任务，800×600，默认测试像素比，每次通知后推进 16 毫秒。预热一轮再测 5 轮，活动项标题读取保持 80 次，其他项从 400 次降到 0。另用 2 倍像素比实际解码 1,200×1,600 PNG，读取 `RawImage` 得到 180×240，按每像素 4 字节计算单帧从 7,680,000 降到 172,800 字节。未测整机内存。
- 目录使用 5,000 个顺序 ID，本地保存后 2,500 个。沿用 `chapter_download_selection_test.dart` 的 SQLite 和侧栏夹具，单独计时调用 `download()` 到首次返回和执行「全部下载」回调，排除路由动画，核对发布的 ID 和顺序。预热 1 轮再测 7 轮。阅读定位和缺页说明预热 2 轮再测 7 轮。最初直接建集合使全本已下载的平铺首章定位从 0.034 增到 0.313 毫秒，所以加了首章命中时直接返回的路径，复测 0.031 → 0.001 毫秒。界面、目录和缺页计时使用临时探针，仓库保留行为回归。

## 复跑和验证

在已准备好锁定依赖和 Prism 的仓库根目录，运行以下 Bash 命令。旧版实现从基线提交提取到临时目录，使用同一套夹具和依赖，无须切换分支。基准输出微秒，计算中位数时去掉负数轮次。

```bash
work=$(mktemp -d)
bench=benchmark/network/download_bench.dart
git show f0a934c9:lib/features/local_comics/images_download_task.dart | sed -E "s@^import '([a-z_]+.dart)';@import 'package:venera_next/features/local_comics/\\1';@" > "$work/images_download_task.dart"
git show f0a934c9:lib/network/file_downloader.dart > "$work/file_downloader.dart"
sed -e 's@package:venera_next/features/local_comics/images_download_task.dart@images_download_task.dart@' -e 's@package:venera_next/network/file_downloader.dart@file_downloader.dart@' -e "s@../../test/support/@file://$PWD/test/support/@" benchmark/network/download_bench.dart > "$work/baseline.dart"
for file in "$work/baseline.dart" "$bench" "$bench" "$work/baseline.dart"; do
  flutter test --no-pub -r expanded "$file"
done
```

本地阅读对照沿用上面的临时目录。

```bash
git show f0a934c9:lib/features/local_comics/local_reading.dart > "$work/old_read.dart"
cat > "$work/read.dart" <<'DART'
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/local_comics/local_reading.dart' as current;
import 'old_read.dart' as old;

void main() {
  test('local reading', () {
    const n = 5000;
    final flat = ComicChapters({for (var i = 0; i < n; i++) 'chapter-$i': 'Title $i'});
    final grouped = ComicChapters.grouped({
      for (var i = 0; i < n; i += 10)
        'g$i': {for (var j = i; j < i + 10; j++) 'chapter-$j': 'Title $j'}
    });
    final all = flat.ids.toList();
    final tail = all.sublist(n ~/ 2);
    for (final (name, book, ids, history) in [
      ('flat-tail', flat, tail, null), ('flat-all', flat, all, null),
      ('flat-history', flat, tail, 3), ('grouped-tail', grouped, tail, null)
    ]) {
      for (var round = -2; round < 7; round++) {
        final a = Stopwatch()..start();
        final before = old.resolveLocalReadingStart(
          chapters: book, downloadedChapters: ids, historyChapter: history);
        a.stop();
        final b = Stopwatch()..start();
        final after = current.resolveLocalReadingStart(
          chapters: book, downloadedChapters: ids, historyChapter: history);
        b.stop();
        expect(after, before);
        print('$name round=$round before=${a.elapsedMicroseconds} after=${b.elapsedMicroseconds}');
      }
    }
  });
}
DART
flutter test --no-pub -r expanded "$work/read.dart"
```

定向回归与仓库检查使用以下命令。

```bash
flutter test --no-pub -r expanded -j 3 \
  test/features/local_comics/download*_test.dart \
  test/features/local_comics/{local_reading,local_chapter_storage,local_manager,local_repository,local_registration_storage,local_archive_visibility}_test.dart \
  test/features/comic_details/{archive_download,archive_download_action,archive_download_dialog,chapter_download_selection,chapters,tag_navigation}_test.dart \
  test/features/reader/{chapter_loader,image_downloads}_test.dart \
  test/app_runtime/android_downloads_test.dart test/network/file_downloader_test.dart
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed $(git diff --name-only f0a934c9 -- '*.dart')
python3 .github/scripts/check_structure_imports.py
python3 .github/scripts/check_architecture_dependencies.py
(umask 022 && python3 -m unittest discover -s .github/scripts/tests -p 'test_*.py')
python3 .github/scripts/tests/test_agent_docs.py
git diff --check f0a934c9
```

23 个文件的 295 项 Flutter 回归全部通过，另以种子 `20270101` 生成 5,000 组空目录、分组、重复 ID、部分历史等输入，对照旧版阅读位置均一致。两项下载基准在新旧实现上均通过。`flutter analyze --no-pub` 无问题，改动的 Dart 文件格式、导入边界、架构基线和差异空白检查通过。Python 测试共 366 项，359 项通过，7 项 Windows CLI 测试因缺少 PowerShell 跳过。更新索引后单独复验 3 项文档检查通过。

没有运行全量工作流、平台打包、真机存储访问或真实漫画源测试。
