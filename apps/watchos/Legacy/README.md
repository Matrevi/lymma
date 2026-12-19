# Legacy（不参与编译）

阶段 1 合并时从 `apps/watchos` 移来的原实现（`App`、`Features`、`Contracts`、`Adapters`、`PreviewSupport`、`Tests`、`UITests`）。
这个目录不在工程的同步目录里，不会被编译。阶段 2 从这里挑选要并入的 UI 设计与功能（动作选择器、诊断页、休息界面设计、App 图标相关等），
接到 LiveLink 与 `WorkoutManager` 之后删除对应文件；全部处理完后删除本目录。完整历史见 git。
规格：`docs/specs/wf-watch-merge-prototype.md`。
