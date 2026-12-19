# 手表接口样例数据

全部由 `lscli fixtures` 合成（不含真实健康数据或真实轨迹），用于没有手表时开发和测试 iPhone 端。字段说明见 [接口文档](../README.md)。

| 路径 | 内容 |
|---|---|
| `messages.json` | 所有控制消息与 `transferFile` 元数据样例；`Data` 字段写成 `{"$data_utf8_json": …}` |
| `live/chunk-0000.bin` ~ `chunk-0003.bin` | 实时数据块（`LSC1` 二进制，每块 8 帧），`chunk-header.txt` 为逐字节解释 |
| `motion/<ID>.lsms` / `.json` | 健身完整文件（15 Hz，706 帧）与元数据 |
| `motion/<ID>.samples.csv` | `.lsms` 逐帧解码结果，用于核对 |
| `motion/<ID>.report.json` | 期望分析结果：2 组 12 次 |
| `route/<ID>.lsroute` / `.json` | 跑步路线（398 个点）与元数据 |
| `route/<ID>.summary.json` | 期望路线统计：约 1239 m |

重新生成：`cd apps/watchos/Packages/MotionKit && swift run -c release lscli fixtures --out ../../docs/watch-api/fixtures`（会覆盖本目录除 README 外的文件）。
