# Android Release 插件注册

[归档于 2026-11-15](README.md) · [迁移索引](../../migration.md) · [现行登记表](../../branch-change-register.md) · C03

## #178 后续 Android Release 构建修复（2026-11-15）

- 用户回传 [构建 43713176724](https://github.com/tianjinsa/Venera-Next/actions/runs/43713176724) 的 Android job 失败，源码为 `d0db79cc2f6431432cbb2f1943476ae016ef93f4`。致命错误是 Java 注册文件包含 `integration_test`，而非字体裁剪、过时 API 提示或目录监视提示。
- 已核对固定 Flutter 3.41.4 源码：`FlutterCommand.regeneratePlatformSpecificToolingIfApplicable` 在 `shouldRunPub=false` 时提前返回；`injectPlugins(releaseMode:true)` 才会过滤 dev 插件；Gradle PluginHandler 则始终排除 Release 的开发插件依赖。根因是原构建脚本的 `--no-pub` 与新增设备测试插件相互作用，留下前置 `pub get` 的开发模式注册文件。
- 两种 Android Release 构建恢复 Flutter 默认平台准备流程；前置锁文件校验不变，不删除测试依赖、不把测试插件加入正式依赖、不手改生成文件、不清理原生缓存。修正现有 Python 构建回归的两种 flavor 断言。按用户要求仅推送后用 Actions 构建（`skip_tests=true`），云端不编译，也不轮询构建完成。

验证：`python3 -m unittest discover -s .github/scripts/tests -p test_ci_optimization.py -k AndroidBuildTests`，3 项通过；`git diff --check` 通过。未在云端编译 Android，实际构建交给 Actions。

## 旧登记补充

### 2026-11-15：Android Release 开发插件注册修复

- 用户回传 `d0db79cc` 的 Android 构建失败：`GeneratedPluginRegistrant.java` 引用了 `integration_test`，但 Release Java classpath 没有该开发插件。
- C03：Flutter 3.41.4 在 `--no-pub` 下也跳过按 Release 模式重新生成平台注册文件；前置普通 `pub get` 则包含开发插件，Gradle 的 Release 排除规则造成两者不一致。移除手机／TV Release 命令中的 `--no-pub`，使用 Flutter 自身的模式过滤；保留前置 `--enforce-lockfile`、顺序构建、原生缓存、签名及全部 APK 校验。不修改 SDK、生成文件或正式包依赖。
- 现有构建命令回归同时检查两种 flavor 允许重新生成注册文件。仅执行相应 Python 脚本测试，不在云端编译应用；推送后继续使用 `skip_tests=true` 的 Android Actions，不轮询。
