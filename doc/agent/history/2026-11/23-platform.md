# 窄屏布局、Android 插件、剪贴板和 SAF

[归档于 2026-11-23](README.md) · [迁移索引](../../migration.md) · [现行登记表](../../branch-change-register.md) · A01 C03 R12

## Android/iOS 窄屏界面（2026-11-23）

- 基线 `8f6f11d925f6f58f0163a26f91dd101fc4a4b861`。`MobileUi` 在 Android/iOS 的 600 逻辑像素及以下接入 Prism。浮动底栏继续驱动现有导航器，五个主标签和 Agent 提示沿用原有状态。共用顶栏将返回、快捷组、更多放在独立槽位，详情复制使用 Prism 子菜单，Agent 模型选择复用原搜索与选择逻辑并支持拖动收起。
- 玻璃偏好经现有类型化设置队列持久化，默认标准档，关闭时保留动效。宽屏、桌面、TV 保留原有界面，阅读器入口沿用现有全屏路由。鸿蒙从此分支同源码打包的兼容适配另处理。
- 固定 Prism 官方 Git 主分支提交和 Flutter 3.47.9。直接导入所用公开模块可避开 Flutter 3.50 才有的滚动 API。PDF 引擎跟进 0.4.6。应用严格分析保留警告和信息门禁，两个复制的上游插件路径交给依赖来源与补丁审计。[依赖与回退记录](../../../development/dependencies.zh.md#手机界面)
- Windows 本地使用 Flutter 3.47.9 和 Git 锁定提交运行 22 个相关测试文件，247 项通过，20 项按测试条件跳过。覆盖滑选提交与取消、子菜单分层返回、设置写入、模型面板拖动、会话键盘避让、TV 和阅读会话。严格静态分析、Dart 格式、依赖来源、架构边界和版本同步检查通过。全量 Actions、安装包与 Android/iOS 真机 shader 尚待验证。

## Android 与 SAF 构建兼容（2026-11-23）

- 基线 `d5f913b9f5cc1db288537139f2d8d308d19e5ebb`。手机 Release 在 Gradle 配置阶段被 Flutter 3.47.9 拒绝，现有 Kotlin 2.1.0 低于 2.2.20 门槛。[Android 构建记录](https://github.com/tianjinsa/Venera-Next/actions/runs/45145679502)
- SAF 回归由 Flutter 新工程模板生成 AGP 9.1 配置，探针随后写入旧 Kotlin 插件与 `android.kotlinOptions`，导致 Release 脚本编译失败。探针的消费者和测试 Provider 现使用应用的插件版本和 Gradle wrapper。应用与自管 SAF 插件使用 Kotlin 2.3.21、AGP 8.13.2 及 JVM 17 编译选项。AGP 8.13.2 自带的 R8 支持 Kotlin 2.3 元数据，应用和探针保留 Release 压缩校验。[SAF 回归记录](https://github.com/tianjinsa/Venera-Next/actions/runs/45145697932) · [AGP 8.13.2](https://developer.android.com/build/releases/agp-8-13-0-release-notes#8-13-2)
- Windows 本地针对 Android 签名、构建计划、SAF 产物及工作流运行 52 项检查，47 项通过，5 项按条件跳过。Flutter 3.47.9 生成及复用探针目录时，消费者和 Provider 的插件版本、wrapper 和 JVM 17 设置一致，旧模板配置被替换。依赖审计和版本同步检查通过。

## Prism 翻译与分页测试（2026-11-23）

- 基线 `4fc04302f5e3ab631e3c651de6523fc430622491`。翻译覆盖测试在 Windows Flutter 3.47.9 上复现九个 Prism 文案缺失，已补入简体及繁体字典。
- CI 的分页保留用例在 `pumpAndSettle` 超时。本地让下一页继续加载时，在同一行复现超时。用例现在保留选页时的 PhotoView 和控制器同一对象断言，推进分页动画后检查滚动已停止，再提供下一页数据并等待真实解码。
- 7 个定向测试文件共 89 项通过，覆盖左向、右向和纵向分页、图片预缓存、翻译字典与 Prism 控件。变更文件的严格静态分析、格式、架构边界和版本检查通过。

## 原生剪贴板编译 SDK（2026-11-23）

- 基线 `e0e241fb84efd7bee786827c35a9378707663099` 的 `assembleMobileRelease` 在 `super_native_extensions` 的 `checkReleaseAarMetadata` 任务失败。这个模块和 `irondash_engine_context` 都固定为 API 31，Flutter embedding 引入的 AndroidX AAR 最高要求 API 34。[失败日志](https://github.com/tianjinsa/Venera-Next/actions/runs/45152844841/job/137619061654) · [上游问题](https://github.com/superlistapp/super_native_extensions/issues/578)
- Android 根工程通过 AGP 的 `finalizeDsl` 为这两个插件取其原始编译 SDK 和应用编译 SDK 中的较大值。Flutter 3.47.9 下两者都采用 API 36。
- Windows 隔离工程使用 Gradle 8.14、AGP 8.13.2、锁定的两个插件和 Flutter 3.47.9 Release embedding，复现基线的两个 API 31 错误，修改后两个 Release AAR 元数据任务都通过。Android、SAF 和工作流脚本定向检查 47 项通过、5 项按条件跳过。结构、架构依赖和版本同步检查通过。本次验证范围为 AAR 元数据和脚本检查。

## Android 插件编译 SDK（2026-11-23）

- 基线 `8e98d9fce8272add2213f397dea4162c50a73f6a` 的 AAR 检查在 `zip_flutter` 失败。锁定的 23 个 Android 插件中，`zip_flutter` 和 `rhttp` 声明 API 33，`super_native_extensions` 和 `irondash_engine_context` 声明 API 31。Flutter embedding 引入的 AndroidX AAR 要求至少 API 34。[失败日志](https://github.com/tianjinsa/Venera-Next/actions/runs/45157079573/job/137633504757)
- Android 根工程在 AGP 的 `finalizeDsl` 阶段为 `com.android.library` 子模块应用 `:app` 的编译 SDK 下限，当前为 API 36。插件声明更高 API 时继续使用自己的值。
- Windows 使用 Flutter 3.47.9、Gradle 8.14 和 AGP 8.13.2 配置真实 Android 依赖图，确认应用与 23 个插件的实际编译 SDK 均为 API 36。23 个插件与手机／TV 两个变体的 25 项 Release AAR 元数据任务全部通过。Android、SAF 和工作流脚本定向检查 47 项通过、5 项按条件跳过，结构、架构和版本同步检查通过。验证范围为 AAR 和脚本检查。

## 旧登记补充

### 2026-11-23 Android 插件编译 SDK

- C03。手机和 TV 共用的 Android 根工程把应用编译 SDK 作为插件库的下限。AGP 创建任务前对齐编译 SDK，各插件和手机／TV 变体继续执行 Release AAR 元数据检查。[迁移与验证记录](#android-插件编译-sdk2026-11-23)

### 2026-11-23 原生剪贴板编译 SDK

- C03。Android 根工程在 AGP 完成 DSL 配置时为两个原生剪贴板模块对齐应用的编译 SDK，覆盖手机和 TV Release 共用的 AAR 元数据检查。[迁移与验证记录](#原生剪贴板编译-sdk2026-11-23)

### 2026-11-23 Prism 翻译与分页测试

- Prism 的九个控件文案加入简繁字典，继续由 `translations_test.dart` 检查字典覆盖。R12 的 `gallery_precache_test.dart` 在下一页仍加载的情况下验证 PhotoView 与控制器的复用，并分别等待翻页和解码完成。[迁移与验证记录](#prism-翻译与分页测试2026-11-23)

### 2026-11-23 Android 与 SAF 构建兼容

- C01、C03。Flutter 3.47.9 的 Android 构建使用 Kotlin 2.3.21、AGP 8.13.2 和 Gradle 8.14。隔离 SAF 探针沿用应用的 Gradle 和插件版本，应用、SAF 插件与探针统一通过 `compilerOptions` 设定 JVM 17。手机／TV 的签名、ABI 拆包和 SAF 混淆产物校验继续使用原入口。[迁移与验证记录](#android-与-saf-构建兼容2026-11-23)

### 2026-11-23 Android/iOS 窄屏界面

- A01、A02、A14。共用顶栏的快捷动作组成可回弹的胶囊，更多菜单独立锚定，漫画详情复制菜单逐层返回。Agent 模型面板支持滑动收起，现有输入避让和会话动作沿用原入口。
- 「设置 → 外观」保存关闭、标准、极致三档。三个档位保留按压、底栏拖动和菜单动画。渲染器缺少 shader 支持时启用 Prism 的磨砂回退。手势、持久化、依赖版本及验证环境见[迁移记录](#androidios-窄屏界面2026-11-23)。
