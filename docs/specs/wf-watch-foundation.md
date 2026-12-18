# 手表入口与双端夹具联测

涉及范围 `apps`、`packages/training-core`

## 需求与边界

WF 维护，WB 与 PF 复核。交付前台独立计时与合成消息联测。腕上明确仅计时，无后台采集、健康写入或假存档。

## 行为与异常

抬腕先读状态与时长，心率缺失用横线和文字。暂停与继续共享位置，结束独立确认，取消不结束。超过小时保留全部位数，支持滚动和放大文字。界面关闭不调用结束。联测只读取固定样例，按 CI 指定路径输出 JUnit。

## 验收条件

1. 启动可直接开始，无权限弹窗，暂停后取消结束仍暂停，再次确认返回开始。时间格式覆盖跨小时。
2. Linux 可用标准库运行联测，断言样例字段、51 秒与非法版本，失败必须非零退出。

## 执行记录

- 基线检查 F 因缺少 tests/integration/Makefile 受阻。真实手表后台、腕落、锁屏与触感另验。
- 2026-12-18，`CI_SCOPES=apps python3 -m tools.repo job --job F` 通过 2 项夹具断言并核验 JUnit。仅在 macOS 使用 Python 标准库执行，未实测 Linux 节点。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch` 配合 watchOS 27.3 模拟器执行 test，2 项单测、1 项 UI 测试通过。检查手表首屏，开始、暂停、取消结束和确认结束均可操作。小表盘、辅助大字与真实腕落另验。
