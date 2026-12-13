# Build and Development

Default Chinese version: [build.zh.md](build.zh.md)

This guide is for developers building, testing, or maintaining VeneraNext from source. For installation and usage, see the root [README](../../README.md).

## Prerequisites

- Flutter `3.47.9`, which includes Dart `3.13.7`
- JDK `17` for Android builds
- A Rust toolchain; Android builds require the corresponding Android targets
- Native tooling for the target platform, such as Android SDK / NDK, Xcode, Visual Studio, or Linux GTK/WebKit dependencies
- Windows local builds require Developer Mode because the `pdfrx` native assets used by PDF import create symbolic links during the build

Check the Flutter environment first:

```bash
flutter doctor -v
flutter --version
```

## Dependencies

Clone the repository and resolve dependencies from its lock file:

```bash
git clone https://github.com/CyrilPeng/venera-next.git
cd venera-next
flutter pub get --enforce-lockfile
dart tool/prepare_prism.dart
```

Do not delete or regenerate `pubspec.lock` without understanding the dependency changes.

See [Dependency Governance](dependencies.en.md) for Git fork provenance, pinned commits, and upgrade requirements.

### Critical Version Pin

The project uses `rhttp 0.15.1` and must keep `flutter_rust_bridge 2.11.1`. With an incompatible version, a build may succeed while the resulting application cannot access the network and reports:

```text
flutter_rust_bridge has not been initialized
```

Check the pinned version in PowerShell:

```powershell
Select-String pubspec.lock -Pattern "flutter_rust_bridge" -Context 0,6
```

The result must include:

```yaml
version: "2.11.1"
```

## Quality Checks

Run at least the following before submitting code:

```bash
python .github/scripts/check_structure_imports.py
flutter analyze --no-pub
flutter test --no-pub
git diff --check
```

CI runs `flutter test --coverage`, publishes line coverage in the workflow summary, and uploads `coverage/lcov.info`. Coverage is currently a visible baseline rather than a repository-wide hard threshold. Changes to critical behavior still require focused tests.

Quality checks, platform builds and PR smoke builds share `.github/actions/ci-resources`. It detects CPUs, process affinity and standard cgroup limits. Concurrency is capped by available CPUs and a memory budget: reserve 2 GiB, then allow 1.5 GiB per test worker or 1 GiB per build task. Typical public 4-core/16-GiB runners use four workers; 3-core/7-GiB macOS runners use three. Unknown memory is reported as `unknown` and uses the CPU limit.

Full Flutter and TV tests use `CI_TEST_JOBS`. CMake, CTest, Cargo, Rust tests, Swift and Gradle share the budget, with Gradle project parallelism enabled. Ninja and Xcode invoked directly by Flutter retain their own CPU scheduling; neither reads `CMAKE_BUILD_PARALLEL_LEVEL`. Android mobile/TV and macOS/iOS builds remain sequential within their shared directories. Mainline HarmonyOS scripts read the budget; frozen legacy sources retain their original scripts.

Expensive steps use `.github/scripts/ci_resources.py run --label name -- command`. The Actions summary reports the exit code, elapsed time, mean and peak CPU utilization, mean physical memory usage, and peak usage alongside total physical memory. Measurements cover all workloads visible to the runner, including persistent Gradle daemons and other jobs. The concurrency budget still respects process and container limits.

The wrapper samples at both ends of the command and approximately once per second in between. Average CPU utilization divides accumulated busy ticks by total ticks across valid intervals. Peak CPU uses the busiest interval. Memory usage is total physical memory minus available memory. Linux uses [procfs](https://www.kernel.org/doc/html/latest/filesystems/proc.html), Windows uses [GetSystemTimes](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-getsystemtimes) and [GlobalMemoryStatusEx](https://learn.microsoft.com/en-us/windows/win32/api/sysinfoapi/nf-sysinfoapi-globalmemorystatusex), and macOS uses [Mach host counters](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/host_info.h), counting [free and inactive pages](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/vm_statistics.h) as available. Short spikes can fall between samples. Missing measurements display as `—`, including CPU on Windows hosts with multiple processor groups.

Pull requests also run `依赖安全审查` and `PR 平台冒烟构建`. Dependency review blocks newly introduced dependencies with high or critical vulnerabilities. Affected paths select Android, Windows, Linux, macOS or iOS smoke builds. Android mobile and TV share one ARM64 runner; documentation-only changes skip platform jobs. Quality checks also run navigation, input, low-memory, and update regressions with the actual TV flavor. Dart formatting is checked only for Dart files changed by the current PR, so historical formatting differences do not block new contributions. The `main` branch requires code analysis, dependency review, and the platform smoke-build gate to pass, and direct force-pushes or branch deletion are disabled.

For release-related changes, also run:

```bash
python .github/scripts/release_version.py --check
```

## Android Build

Place local release signing files at:

```text
android/keystore.jks
android/key.properties
```

Example `android/key.properties`:

```properties
storePassword=your store password
keyPassword=your key password
keyAlias=your key alias
storeFile=../keystore.jks
```

Build the APK:

```bash
flutter pub get --enforce-lockfile
dart tool/prepare_prism.dart
flutter build apk --release --flavor mobile
flutter build apk --release --flavor tv
```

Artifacts are written to `build/app/outputs/apk/mobile/release/` and `build/app/outputs/apk/tv/release/`. Explicitly pass `--flavor mobile` or `--flavor tv` for Android. Do not set a global `default-flavor`, which would interfere with the existing iOS/macOS Xcode schemes. Selecting Android in GitHub Actions always builds mobile and TV for every architecture; flavor/architecture inputs have been removed. See [Android TV Distribution](../distribution/android_tv.en.md) for its separate package, version-code offset, updates, and release checks.

Signing files and passwords are sensitive and must not be committed.

## Desktop and iOS Builds

With the native toolchain installed on the corresponding operating system, run:

```bash
flutter pub get --enforce-lockfile
dart tool/prepare_prism.dart
flutter build windows
flutter build linux
flutter build macos
```

Use a no-codesign build to validate iOS first:

```bash
flutter pub get --enforce-lockfile
dart tool/prepare_prism.dart
flutter build ios --release --no-codesign
```

For Windows installer, portable package, and winget manifest maintenance, see [Windows Distribution](../distribution/windows.en.md).

### Desktop and iOS CI Runtime

Windows clears stale installed files in `runner/Release` while retaining CMake/MSBuild intermediates. `windows/build.py` uses `--no-pub`, so first resolve the lockfile as above. It writes the portable ZIP directly from Release, avoiding a full staging copy. CI caches the pinned Inno Setup installation and checks that the restored compiler exists. The ISCC launcher's file version is fixed at `0.0.0.0` and does not identify the compiler engine version.

macOS and iOS build sequentially in one Apple job when selected, sharing Flutter/Xcode/Rust preparation and CocoaPods download caches. The Flutter SDK matches the runner architecture; macOS release remains universal. An iOS-only build installs only the iOS Rust target. DMG staging uses APFS clones with a normal-copy fallback. DMG and IPA uploads remain separate, and iOS native/bundled-version validation remains enabled.

Linux uses a matrix containing only selected x64/ARM64 runners. APT installs missing dependencies and reuses tools already provided by the image. C/C++ uses architecture-specific ccache; Rust caches remain separate. DEB, RPM, AppImage and Arch packages reuse one compiled Flutter bundle. Restored AppImage tools still pass SHA-256 checks. The Arch image needs fakeroot without compilers or application runtime packages; GTK/WebKit remain declared package dependencies. BuildKit caches packaging and AppImage smoke-test images. ARM64 skips Docker when tests are skipped.

Distribution compression favors speed: low-level Deflate for Windows ZIP/IPA, LZMA2 fast for Inno, low-level zlib for DMG, xz level 1 for DEB, and zstd level 3 for RPM/Arch/AppImage. Packages may be slightly larger; installation layout, architectures and signature/provenance requirements remain intact. Uploads avoid recompressing compressed packages. Repeated builds cancel older runs for the same branch and platform selection, while different selections coexist. Initial cache creation has a cost; measure savings using subsequent cumulative runner time and cache-hit statistics.

Rust compilation progress is also saved after a failure under a separate `partial` key. Retries prefer progress from matching inputs, and only successful jobs publish the complete cache key. Cache-save failures do not change the build result.

## GitHub Actions and Release Versions

Repository workflows handle continuous integration, manual builds, tag releases, and distribution metadata. The release version is maintained centrally in `release.json`:

```json
{
  "version": "1.2.3",
  "build": 123
}
```

Before a release, update `release.json`, then synchronize and validate related files:

```bash
python .github/scripts/release_version.py --write
python .github/scripts/release_version.py --check --tag v1.2.3
```

`pubspec.yaml`, the release tag, and the version section in `CHANGELOG.md` must match `release.json`. `alt_store.json` is not a version source. After a stable GitHub Release succeeds, workflows update it from release assets; RC prereleases do not update the AltStore source.

`代码分析` starts with lightweight version, structure and architecture checks, then selects tests from the complete PR diff or all commits in a push. Documentation and distribution metadata skip Flutter, emulator and Apple runners. Dart changes retain the full Flutter suite and coverage; native platform checks follow affected paths. Unknown inputs, unavailable diffs, manual builds and tags conservatively use the full scope. Dependency review still checks PR dependencies. PR smoke builds select affected platforms; Android mobile and TV share one runner and compile ARM64 only. Full builds reuse the same quality workflow before multi-platform compilation.

Development uses `codex/agent-center-tab`. Manual `构建` selects platforms only. Selecting Android always produces mobile and TV APKs for ARM32, ARM64, x86_64 and universal: eight APKs and two manifests, with no Android flavor/architecture inputs. Both flavors build sequentially, sharing Flutter, Gradle and native Rust outputs. Each flavor is independently verified and staged immediately, then uploaded in one `android_build` artifact. Android-only quality checks skip Apple runners. Full and tag builds require the same complete Android artifact set.

Rust caches include source downloads and actual Cargo target directories, separated by OS, host architecture, target/profile, lockfiles, toolchain, build configuration and Rust source. Source changes can restore dependency caches with the same configuration; Cargo decides what to rebuild. Toolchain preparation retains usable installations and adds only missing toolchains or targets. Gradle task caching is enabled. Android needs 20 GiB free; sufficient space skips cleanup. Only hosted GitHub runners with insufficient space remove unrelated tools on demand, preserving the full tool cache, Android SDK and Flutter.

Manual runs of `构建`, `完整构建`, and `HarmonyOS Release HAP` offer a `skip_tests` checkbox, disabled by default. Reusable workflows receive the same option. It skips Python, Dart, Swift and Rust tests, Android Provider regressions, Windows native/startup tests, Linux AppImage smoke tests, and HarmonyOS host tests. Static analysis, version/dependency checks, compilation, and artifact integrity/signature checks still run. PRs and main-branch CI run tests for affected paths by default; automatic tag releases run the full suite.

Android release workflows require these repository Secrets:

- `ANDROID_KEYSTORE`: Base64 content of the keystore file
- `ANDROID_KEY_PROPERTIES`: text content of `key.properties`

`ANDROID_KEY_PROPERTIES` can use this format directly, without changing `storeFile`:

```properties
storeFile=keystore.jks
storePassword=<ANDROID_KEYSTORE_PASSWORD>
keyAlias=<ANDROID_KEY_ALIAS>
keyPassword=<ANDROID_KEY_PASSWORD>
```

Only the Android signing preparation step reads these Secrets. It writes the keystore and properties to `$RUNNER_TEMP/android-signing/`, with directory mode `700` and file mode `600`. Gradle reads these temporary files through `ANDROID_KEYSTORE_FILE` and `ANDROID_KEY_PROPERTIES_FILE`; the absolute temporary keystore path overrides `storeFile` in CI. No `android/app/keystore.jks` is needed in the repository. Missing Secrets or invalid Base64 fail the job; cleanup runs on success or failure, and signing files are never uploaded as artifacts. Local builds without these environment variables still read `android/key.properties` and its `storeFile` value.

Before compilation, the JDK reads the configured alias's public certificate using the same Java Properties escaping rules as Gradle. Its expected SHA-256 reaches APK verification through `ANDROID_EXPECTED_SIGNER_SHA256` and release verification through a reusable-workflow output. Every APK and manifest must match this independent identity; CI rejects missing or malformed fingerprints. Invalid keystore passwords or aliases fail before expensive compilation. Forks may use their own certificates, but differently signed APKs cannot replace upstream installations directly; retain the same keystore for subsequent upgrades.

After a stable release, the AltStore workflow reuses the fixed `automation/update-altstore` branch and creates a pull request. Configure `ALTSTORE_PR_TOKEN` with permission to push a branch and create pull requests in this repository; when it is not configured, the workflow falls back to `WINGET_PKGS_TOKEN`. A missing token or failed PR creation now fails the job instead of reporting success with only an orphan branch.

Issue classification and format checks run by default without an AI API. `.github/scripts/issue_policy.py` validates structured reports, category-specific evidence and classification/missing-information labels. New/edit/reopen and comment changes trigger rechecks; the same bot comment is updated. Bot events, PRs, closed Issues and historical formats are skipped. Required labels are created when absent; existing label colors and descriptions are preserved. See the [reporting guide](../user/issue_reporting.en.md).

Optional AI summaries are disabled by default and run only for complete opened/edited reports. After verifying `API_URL` and `API_KEY`, set `ENABLE_AI_ISSUE_CHECK` to `true`; `ISSUE_CHECK_MODEL` can override the model. Format and AI jobs have separate per-Issue queues; skipped bot jobs cannot replace pending human checks, and slow AI calls do not block later format checks. AI updates its marked comment using the body and reporter/maintainer supplements; failure does not affect the fixed rules. Suggestions require maintainer review and never close Issues. Issue text is not interpolated into shell commands, and automation does not download attachments.

Never put Secrets, signing files, or real passwords in code, logs, or documentation examples.

## Troubleshooting

### The Build Succeeds but the App Has No Network Access

First confirm that `flutter_rust_bridge` is still `2.11.1` and that dependencies were resolved from the current repository `pubspec.lock`. Do not blindly upgrade dependencies to address initialization failures.

### `flutter_rust_bridge has not been initialized`

This usually means dependency versions have drifted. Restore the repository `pubspec.lock`, confirm the required Flutter version, and run:

```bash
flutter pub get --enforce-lockfile
dart tool/prepare_prism.dart
```

### `Unable to satisfy pubspec.yaml using pubspec.lock`

The Flutter/Dart version or package-source environment usually does not match. Check the Flutter version required by this guide and the output of `flutter doctor -v`; do not immediately delete the lock file.

### Slow Gradle Downloads

You may temporarily use a local Gradle wrapper mirror or configure a network proxy. Environment-specific URLs must not be committed. Before submitting changes, verify that `gradle-wrapper.properties` does not contain local mirror edits.

## Run the full test workflow separately

Cloud Codex may run bounded tests for the current changes in the cloud environment; full suites use the fork's separate **全量测试** workflow, `tests.yml`. Select the reviewed working branch and run it without inputs. It calls the shared `analyze.yml` checks with every platform enabled and tests on, including manual runs after documentation-only commits. It has no package or signing jobs and its cancellation group is independent of builds.

`build.yml` retains platform selection and the existing `skip_tests=false` default; the old `tests_only` input has been removed. Selected package jobs wait for their common quality gate. Quality checks follow the selected platform families; release callers reuse their completed gate through `quality_checked`. Different package selections use independent quality groups. Signing, package verification and platform-specific startup/share/AppImage checks remain in package builds.

Record the run URL, exact head SHA and required job conclusions. Wait until a full run is at least 20 minutes old before checking, then at least 10 minutes between checks. Successful dispatch is not a passing result; this workflow does not publish a Release. See the Chinese guide for the CLI command.
