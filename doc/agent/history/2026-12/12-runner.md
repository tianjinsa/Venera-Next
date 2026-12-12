# 构建摘要显示整台 Runner 的负载

[2026-12-12](README.md) · [C04](../../register/build.md) · `b8a98197` → `371b6927`

旧摘要按已退出子进程计算 CPU，内存只取单进程最大 RSS。常驻服务及并行任务会漏记。共用脚本改为在命令起止与运行期间每秒读取系统累计 CPU 时间和物理内存。并发仍按任务的资源限制配置。[平台口径与缺测规则](../../../development/build.zh.md)适用于所有使用 `ci_resources.py run` 的步骤。

## 验证

- `python3 -m unittest discover -s .github/scripts/tests -p 'test_ci_resources.py'` 通过 23 项，覆盖并发预算、三个平台的计数器、短命令、信号、采样失败和退出码。
- Linux 实测让包装命令休眠 3.1 秒，同时让独立进程分配 192 MiB 并忙等 2 秒。并发预算为 4 核、16 GiB。整机采样为 5 核、17.59 GiB，CPU 平均 17.1%、采样峰值 20.0%，已用内存均值 0.98 GiB、峰值 1.03 GiB。该值包含机器上所有任务。
- Windows 和 macOS 使用模拟计数器验证，未在对应系统上实跑。峰值来自采样，可能遗漏短暂尖峰。
