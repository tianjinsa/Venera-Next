# Agent 长代码围栏流式对照（2026-12-09）

在 Linux x86_64 的 Flutter 3.47.9 实际 Agent 手机宽度组件中，用 80 个已有轮次，注入相同的 16,384 UTF‑8 字节。两种正文均分 32 包，每包 512 字节，每包间隔 80 ms 虚拟时间，等价于五个 16 ms 测试帧。中文每包结束一个多行渲染段落；C++ 使用同一围栏，最后一包才闭合。两者分别为 5,504 和 16,384 个 UTF‑16 单元。

| 指标 | CJK 多段 | C++ 单围栏 |
| --- | ---: | ---: |
| 单包五帧测试泵中位数（ms） | 34.111 | 34.946 |
| BUILD 累计（ms） | 308.600 | 286.467 |
| LAYOUT 累计（ms） | 928.911 | 1,202.277 |
| PAINT 累计（ms） | 460.816 | 379.339 |
| 实际构建的 Markdown 正文数 | 36 | 68 |
| 单独重放 AST 解析累计（ms） | 30.620 | 8.646 |
| 末包 80 ms 观察窗结束至最后显现片段启动（虚拟 ms） | 32 | 64 |
| 最后片段显现设定时长（虚拟 ms） | 71 | 16 |
| 旧轮次重建数 | 0 | 0 |

帧阶段取 Dart VM 根时间线标记。解析对真实组件重建时记录的每个输入，用 Markdown GitHub Flavored AST 单独计时，取多次重放中位数；其范围不包含构造 Widget、语法高亮、文本测量或画面呈现。从注入最后一包算起，最后一片分别在第 112 ms、144 ms 启动，再按最后一行的显现时长推进；这些均为虚拟时间。两种内容在当前夹具中单包耗时接近，C++ 的额外成本主要出现在观测到的布局阶段；AST 解析未随开放围栏成为瓶颈。本轮提交复测夹具。下一步如需研究代码行布局，先在真机用相同正文验证哪段布局消耗超过帧预算，再核对逐行左到右显现、横向滚动、复制和高亮。表格列宽未单独测量。

第二次实跑中，CJK／C++ 的布局累计为 893.416／1,299.281 ms，AST 重放为 26.572／7.039 ms，最后切片的启动和设定时长相同。两次都观察到 C++ 的布局差异。

## 复跑

```sh
flutter test --enable-vmservice --no-pub -j 1 -r expanded \
  --dart-define=VENERA_LONG_FENCE=true benchmark/agent/agent_long_ui_bench.dart
flutter test --no-pub -j 1 -r expanded \
  test/agent/agent_long_content_test.dart \
  test/agent/agent_markdown_scroll_test.dart \
  test/agent/agent_page_test.dart
```

## Android 最小复测

当前云端没有附加 Android 设备。用同一 Profile SHA 的固定本地 SSE 重放两份正文，分别记录贴底、手指按住、手动上翻的输入与呈现时间、UI 和 Raster 帧、首字和末行显现；用同一 Release SHA 核对视觉与输入。Prism 设置入场用同一幅已解码图片，各做 10 次关闭／极致玻璃；工具栏开关各做 20 次相邻翻页，用 Perfetto FrameTimeline 核对 UI、Raster 和实际呈现。详见[采样条件](performance-audit-20261208-collection-ui.md#android-最小复测方案)及[阅读器 ADB 夹具](../../benchmark/reader/README.md)。
