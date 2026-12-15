# 构建与分发（C01–C06）

[登记表索引](../branch-change-register.md) · [迁移与验证](../migration.md)

这些变化同样位于二次开发分支，不能在合并工作流时遗漏。使用说明见[构建文档](../../development/build.zh.md)。

| 编号 | 保留行为与来源提交 | 实现与验证入口 |
| --- | --- | --- |
| C01 | Flutter 3.47.9 锁定解析后运行 `dart tool/prepare_prism.dart`，项目私有副本只允许给 `prism_list.dart` 和 `route_motion_hold.dart` 各补一条 `ScrollCacheExtent` 导入，核验 Git 源和完整差异。独立 `tests.yml` 固定完整质量门禁，不经过构建、无打包／签名或跳过测试输入；替代旧 `build.yml tests_only`。构建保留默认关闭的 `skip_tests` 与平台开关，所选平台统一等待一次公共质量检查；按平台选择范围，发布调用通过 `quality_checked` 复用通过结果。跳过测试仍保留静态检查、编译、签名及产物校验（原 `00bdd61`，本轮分离入口） | `.github/workflows/tests.yml`、`build.yml`、`analyze.yml`、`main.yml`、`harmonyos-release.yml`、`tool/harmonyos/ci_full_app.py`；`test_workflow_entrypoints.py`、`test_android_signing.py`、`tool/harmonyos/test_full_app.py` |
| C02 | Android 签名从 fork Secrets 写入 runner 临时目录，受限权限且结束清理；按配置的 keystore/alias 取得预期公开证书，所有 APK/发布校验匹配该身份，不硬编码上游证书或信任 APK 自报身份（`00bdd61`、`af00d83`） | `android/app/build.gradle`、`.github/scripts/AndroidSigningIdentity.java`、`android_tv_build.py`、工作流；`test_android_signing.py`、`test_android_signing_identity.py`、`test_android_tv_build.py` |
| C03 | Android 选择后固定构建手机/TV 全部 8 个 APK 和两份清单；两种 flavor 顺序复用编译；单 ABI 拆包不与 Flutter/NDK 过滤互斥，PR ARM64 冒烟使用正确拆包参数（`49fbc67`、`1262aea`、`001a9cf`） | `.github/scripts/build_android.py`、`android_tv_build.py`、`android/app/build.gradle`；`test_android_tv_build.py`、`test_ci_optimization.py` |
| C04 | PR 按变更范围选择重型检查和平台冒烟；同平台旧构建取消、跨平台保留，所选平台组合透传独立质量并发键；独立全量测试与构建不互相取消。各 runner 按 CPU／内存配置测试及编译并发，按步骤记录退出码、耗时和整台 Runner 的 CPU 与物理内存采样值，缺测时保留退出码。资源脚本变更触发全部范围。Rust 使用已有工具链与真实编译缓存，分离恢复/保存，失败缓存显式保存，磁盘仅低空间时清理（`49fbc67`、`001a9cf`、`cefb7a3`）。仅跳过测试时的范围检查使用单核 ubuntu-slim，原生任务和覆盖率保留原平台。 | `.github/scripts/ci_scope.py`、`ci_resources.py`、`prepare_rust_toolchain.py`、`prepare_android_space.py`、`.github/actions/ci-resources/`、`rust-cache/`、`rust-cache-save/`；`test_ci_resources.py`、`test_workflow_entrypoints.py`、`test_ci_optimization.py`、`test_desktop_ci.py`、`.github/workflows/analyze.yml` |
| C05 | Windows 保留中间文件、流式 ZIP/正确 Inno Setup 启动器及缓存；macOS/iOS 共用准备、按需 Rust targets/CocoaPods 缓存（`001a9cf`、`cefb7a3`） | `windows/build.py`、`windows/build.iss`、`windows/build_arm64.iss`、`.github/scripts/prepare_apple_build.py`、工作流；`test_windows_build.py`、`test_windows_installer.py`、`test_desktop_ci.py`、`test_apple_rustup_wrapper.py` |
| C06 | Linux x64/ARM64 共用矩阵、C/C++ 缓存、依赖检测及可复用打包/冒烟容器；Arch 预编译打包不额外安装编译器/GTK/WebKit；兼容的快速压缩，上传避免重复压缩（`001a9cf`） | `.github/scripts/prepare_linux_build.py`、`build_linux_packages.py`、`build_arch_package.py`、相关 Dockerfile、`debian/build.py`；`test_linux_packages.py`、`test_arch_package.py`、`test_debian_package.py`、`test_desktop_ci.py` |

表内省略目录的构建脚本位于 `.github/scripts/`，测试位于 `.github/scripts/tests/`，工作流位于 `.github/workflows/`。不因优化 runner 用时移除完整发布所需的全部平台、双 flavor、签名及产物门禁。
