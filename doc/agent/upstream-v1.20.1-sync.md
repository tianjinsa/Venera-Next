# v1.20.1 选择性同步

2026-12-18 · [月目录](history/2026-12/README.md) · [整合清单](register/upstream.md) · [上次同步](upstream-v1.20.0-sync.md)

从 `tianjinsa/Venera-Next` 的 `codex/agent-center-tab` 远端提交 `b098a87f4b555fd1946de2c654bca551b244ead1` 开始。上一版 `v1.20.0` 解引用为 `84bd99285b4b31dc358df30719d7dc66f7ebb9c9`，已由 `7fb487a0` 关联。本版 `CyrilPeng/Venera-Next` 正式标签 `v1.20.1` 的对象为 `8c9e24ddd8956ed4d9bd96a832a411d6f636804a`，解引用为 `80496d0c55ab06f1e23237731fd5a226659d5ea7`。

功能按 fork 现有结构独立实现。下表覆盖两标签间的 11 个提交。后续同步仍逐项复核未采纳项，GitHub 的 behind 数只反映提交关系。

## 已采纳范围

| 上游行为 | fork 提交 | 实际边界 |
| --- | --- | --- |
| [#268](https://github.com/CyrilPeng/Venera-Next/issues/268) · `1b6fbe90` | `6c129dd5ae057398cb08f7e9dcf2a9671129e760` | 纵向连续与瀑布流点按、音量键按可见高度的 85% 前后移动。按缩放比例换算滚动距离，抵达边缘后补足裁切部分。同帧及动画中的重复输入合并，末图解码和瀑布流预取期间避免误切章。进度条保持按图定位。 |
| [#276](https://github.com/CyrilPeng/Venera-Next/pull/276) · `0532b7d4` | `7f194e080fcbda8051e35a0887b36566f93925a4` | 先校验原生效文件的标识，剩余文件按路径排序。仅在解析器确认同标识且本轮已有成功加载的脚本时跳过副本。文件全部保留。导入时的解析、标识及数据错误继续交给原事务回滚。手动安装仍拒绝重复源。 |
| [#275](https://github.com/CyrilPeng/Venera-Next/issues/275) · `bbe1efbc` | `44f195d6a027c5b684b9e622b7f52d34e25840be` | 仅 TV 主界面使用焦点域记住内容区和侧栏的位置。先在内容内向左移动，到左缘才进入侧栏，向右恢复内容焦点。窄屏排除隐藏收藏夹，保留现有导航、布局、样式和触摸行为。 |
| `80496d0c` 中的版本号 | `b7ccc6a4dd5c366b9e89c3f38f580d53b8194195` | 从 `1.20.0+257` 对齐到 `1.20.1+258`。独立元数据提交只改 `release.json`、`pubspec.yaml` 及版本检查所需的更新日志标题。 |

## 未采纳及下次复核项

| 上游提交 | 处理与原因 |
| --- | --- |
| `57e2d53b` | 保留 Windows 现有缓存与构建流程。检查 `subosito/flutter-action@v2` 的 `setup.sh`（文件对象 `ef8f64ba`），Windows 无 unzip 时已有系统 tar 回退。未额外安装 Chocolatey unzip 或增加冷缓存工作流。若出现解压失败，复核当时的 action 修订和 runner。 |
| `490ea4ea`、`769faa28` | 上游 AltStore 的 v1.20.0 发行数据与说明未带入，保留 fork 更新渠道。 |
| `c43eac4f` | 发布说明尾注、旧安装指南兼容及续发白名单调整与本版版本读取无关。沿用 fork 现有校验和发布范围。 |
| `191abbfe`、`11c8584b` | 不引入解锁后更新提醒或更换阅读退出流程。fork 已在 `bc905b7e` 处理源脚本异常阻塞退出，保留现有会话收尾。 |
| `8c8674e0` | 不引入评论交互、章节交界提示与开关、脚本 API、翻译和示例。HarmonyOS 复制示例及架构清单的新增条目均随这些功能暂缓。 |
| `80496d0c` 的其余部分 | 暂缓桌面阅读快捷键和对应说明。其余上游日志、文档及测试未整文件迁入。 |

## 依赖、版本和登记表

- 两标签的 `pubspec.yaml` 仅版本行不同，`pubspec.lock` 同为 `02f8dc3a`，上游 Flutter 3.41.4、Rust 1.92.0、平台插件及其他锁文件无版本增量。保留 fork 的 Flutter 3.47.9、Dart 3.13.7、Prism UI `be311026e8951345a39a9152559aa924fd9dc021` 及其准备脚本。fork 锁文件仍为 `bf68094e`。
- 首次锁定解析提示将移除 `path_parsing`。复查固定 Prism 提交并以独立 Prism 缓存重新解析，保留 `path_parsing 1.1.0` 且锁文件字节一致，未解除锁定。首次差异未在隔离验证中复现。
- 应用从随包的 `pubspec.yaml` 读取版本。以 `android_tv_build.py` 的 `build_metadata` 和 Gradle 规则核对正式构建的通用包与三个 ABI，手机 versionCode 为 2580–2583，TV 按原偏移为 2002580–2002583。这是元数据计算，未生成安装包。
- 逐表核对 [A01–A16](register/agent.md)、[O01–O12](register/performance.md)、[R00–R13](register/fixes.md)。更新 A01、O12、R12，保留 Agent 入口与索引、Prism UI、收藏层级和关键词屏蔽、历史复合主键与扩展列、备份生命周期、源编辑事务、阅读退出、横向与分页阅读、工具栏绘制和缓存策略。
- [C01–C06](register/build.md) 保留包名、签名、缓存、并发、打包、工作流触发条件与发布行为。[M01–M02](register/maintenance.md) 沿用目标分支、署名及月目录。以上为代码核对，未对全部登记项逐项实测。

## 定向验证

Cloud Linux 下执行 `flutter pub get --enforce-lockfile`、`dart tool/prepare_prism.dart`、`dart tool/check_git_dependencies.dart`。12 个改动的 Dart 文件通过 `dart analyze` 与格式检查。以下各批均通过，包含重叠用例。

| 批次 | 结果与覆盖 |
| --- | --- |
| 三项合测 | 34 项。多数长图、末图、反向点按、音量键、快速输入、缩放、滑块和原退出路径。使用 QuickJS、实际归档和 SQLite 验证重复导入、改名、保留副本、漫画与收藏、进度、解析失败、原标识变化和损坏数据回滚。包含 TV 宽窄屏往返及详情页隔离。 |
| TV 配置 | 6 项。验证 TV flavor 的导航默认值、焦点往返和隐藏收藏夹。 |
| 末图边界 | 7 项。补查解码中占位图、单张长图放大两倍后的实际屏幕位移、首尾裁切及瀑布流等待。 |

在仓库根目录用 Bash 复查同一范围。首批后追加了末图解码用例，当前首条命令会多选该用例。

```bash
flutter test --no-pub --concurrency=3 --reporter expanded --name 'vertical screen turns|screen turns wait|300-page slider jump|continuous view mounts with explicit dependencies|phone gallery reports progress without|survives a cancelled QuickJS source HTTP failure|TV rail|TV focus scrolls|duplicate script|duplicate import preserves|failed reload preserves|individual malformed file|successful reload removes|acknowledged events navigate' test/features/reader/{reader_exit_integration,continuous_owner,slider_navigation,continuous_input,volume_controller}_test.dart test/features/comic_source/{source_data_admission,source_lifecycle}_test.dart test/components/navigation_bar_insets_test.dart test/features/discovery/discovery_pages_test.dart
flutter test --no-pub --concurrency=2 --flavor tv --dart-define=EXPECT_TV=true --dart-define=TV_BUILD=ci-test --dart-define=TV_REVISION=tv-test --reporter expanded --name 'TV rail|TV focus scrolls|navigation defaults to the actual build' test/app_runtime/tv_build_profile_test.dart test/components/navigation_bar_insets_test.dart test/features/discovery/discovery_pages_test.dart
flutter test --no-pub --concurrency=2 --reporter expanded --name 'vertical screen turns|screen turns wait' test/features/reader/{reader_exit_integration,continuous_owner}_test.dart
python3 .github/scripts/check_structure_imports.py
python3 .github/scripts/release_version.py --check --tag v1.20.1
python3 .github/scripts/validate_release.py --build-only
python3 .github/scripts/tests/test_agent_docs.py
```

未做 Android 120 Hz 真机、实体遥控器、远端 WebDAV 服务、Windows 冷缓存、全量或压力测试。未实测帧耗时，未执行打包、发布或手动工作流。

## 历史关联

以独立的 `git merge -s ours --no-ff` 接入正式标签解引用后的提交，文件树应与第一父提交完全一致。用下列命令定位并核对关联点，第二父提交须为上表正式标签提交。

```bash
upstream=80496d0c55ab06f1e23237731fd5a226659d5ea7
link=$(git log --first-parent --merges --format=%H -1 --fixed-strings --grep='关联上游 v1.20.1 历史')
test "$(git rev-parse "$link^2")" = "$upstream"
test "$(git rev-parse "$link^{tree}")" = "$(git rev-parse "$link^1^{tree}")"
git merge-base --is-ancestor "$upstream" "$link"
```
