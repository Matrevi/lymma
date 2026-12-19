# Lymma · Apple Watch 端

Apple Watch 负责采集，iPhone 负责分析与可视化。训练中不需要按任何按钮：自动分组、自动计次、结束后自动回传。

本文件夹是**手表 App** 及其配套：算法包 MotionKit（手机端也依赖它）、手表 ↔ iPhone 接口文档、真机调试脚本。算法包和接口文档已移到上一级（`../Packages/MotionKit`、[../docs/watch-api](../docs/watch-api/README.md)）。手机 App 在 [../../ios/Prototype/README.md](../../ios/Prototype/README.md)。

> 2026-12-19 起，这是**手表原型**，已被产品手表 App（`apps/watchos`，工程 `apps/lymma.xcodeproj`）取代；保留它是为了真机上能继续对照和部署旧版。

## 能力一览

| 需求 | 实现 | 位置 |
|---|---|---|
| 陀螺仪 | `CMDeviceMotion.rotationRate`，支持时用 `CMBatchedSensorManager` 200 Hz，否则 100 Hz | `LymmaWatch/MotionRecorder.swift` |
| 手腕角度 | 由重力向量计算前臂抬角、腕部旋转，由姿态四元数计算航向；按佩戴手和表冠方向自动校正 | `MotionKit/Kinematics.swift` `WristKinematics` |
| 手部轨迹 | 世界系加速度对单次动作做双重积分，首尾零速约束（ZUPT）+ 回位约束抑制漂移 | `TrajectoryReconstructor` |
| 行程 | 单次动作沿主运动轴（PCA）的最大位移，另算轨迹总长、全场手部总行程 | `SessionAnalyzer.analyzeRep` |
| 爆发分析 | 峰值速度、向心均速、峰值加速度、爆发率（m/s³）、W/kg 峰值功率、0–100 爆发评分、组内速度损失（VBT） | 同上 |
| 还原动作波形 | 原始帧全量存储（60 B/帧，LZFSE 压缩）；整场 LTTB 降采样曲线 + 单次动作全分辨率波形 | `MotionSampleCodec`、`apps/ios/Prototype/LymmaPhone/RepDetailView.swift` |
| 步数 / 公里 | 训练中用 `CMPedometer` + HealthKit 实时统计；全天步数和距离直接读 HealthKit（无需打开 App） | `WorkoutManager`、`HealthService` |

## 「无感」体现在哪里

1. **一键或零操作开始**：在 iPhone 上点「力量 / 跑步」，通过 `startWatchApp` 远程唤起手表并开始，手表上不用操作。
2. **自动分组**：按运动能量做滞回判断，识别「组」与「休息」。
3. **自动计次**：实时计次用流式主轴估计加半周期计数，离线计次用自相关求节奏，再从位移、前臂角度、腕部旋转三路信号中选周期性最强的一路找峰。
4. **后台持续采集**：使用 `HKWorkoutSession`（`workout-processing` 后台模式），息屏或低亮度时也继续采集，界面自动降低刷新率。
5. **自动同步**：结束后压缩成 `.lsms` 文件，通过 `WCSession.transferFile` 后台回传；未连上手机时先留在 Outbox，下次自动补传。
6. **全天计步**：直接读取「健康」里的步数和距离，不需要单独开 App 记录。

组结束时默认轻触一次提醒，可在手表首页关闭。

## 目录结构

```
apps/watchos/Prototype/
├── LymmaWatch.xcodeproj   只含手表 App 的工程（手表端日常开发用）
├── LymmaWatch/            watchOS App：训练会话、传感器采集、实时分析、表盘界面、回传
├── Config/                    手表的 Info.plist 与 entitlements
├── docs/Xcode真机调试教程.md
└── scripts/                   真机部署、控制台、拉数据、分析脚本

apps/watchos/Packages/MotionKit/   纯算法 Swift 包（iOS / watchOS / macOS 共用）+ Mac 命令行工具 lscli
apps/watchos/docs/watch-api/       手表 ↔ iPhone 接口文档（协议 v1）与样例数据
apps/ios/Prototype/LymmaMobile.xcodeproj   手机 App 工程，同时以 ../../watchos/Prototype 的源码编译并内嵌手表 App（装到真机时用它）
```

> 手表 App 必须内嵌在 iPhone App 里才能安装和与手机通信（Bundle ID：`com.luckystar.fitness` / `com.luckystar.fitness.watchkitapp`）。`LymmaWatch.xcodeproj` 适合手表端单独编译、改代码；要装到真机，用 `scripts/ls-deploy.sh` 或打开 `../../ios/Prototype/LymmaMobile.xcodeproj` 运行 `LymmaPhone` scheme。

## 运行

1. 用 Xcode 打开 `../../ios/Prototype/LymmaMobile.xcodeproj`（手表端只改代码时也可以打开本目录的 `LymmaWatch.xcodeproj`）。
2. 在两个 target 的 *Signing & Capabilities* 里选择你的开发团队；如果 `com.luckystar.fitness` 已被占用，改成你自己的 Bundle ID（手表的 ID 必须以 iPhone 的 ID 为前缀）。
3. 选择 `LymmaPhone` scheme，运行到**真机 iPhone**，手表 App 会随之安装。**运动传感器必须在真机 Apple Watch 上测试**，模拟器没有陀螺仪数据。
4. 没有手表时，可在 iPhone App 右上角菜单选「生成演示数据」，查看完整的分析和可视化效果。

算法单元测试（只需 Mac）：

```bash
cd ../Packages/MotionKit && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

## 真机无线调试

> 第一次用 Xcode？先看 **[docs/Xcode真机调试教程.md](docs/Xcode真机调试教程.md)**，从登录 Apple ID 到看到手表数据，一步步来。

| 脚本 | 作用 |
|---|---|
| `scripts/ls-doctor.sh` | 环境自检：Xcode / watchOS SDK / 开发证书与团队 ID / iPhone 与手表的连接方式和开发者模式 / 算法单元测试 / Mac 分析工具 |
| `scripts/ls-deploy.sh [团队ID] [--bundle 前缀]` | 编译 → 无线安装到 iPhone 和手表 → 启动两端 App |
| `scripts/ls-console.sh [watch\|phone] [--raw]` | 带控制台启动 App，实时显示传感器摘要；Ctrl-C 后日志自动转 CSV（保存在 `captures/`） |
| `scripts/ls-pull.sh` | 从 iPhone 和手表拉取训练原始数据，在 Mac 上生成完整报告 |
| `scripts/ls-analyze.sh <文件/目录>` | 分析 `.lsms` / `.raw` 文件；`demo` 用合成数据自测，`log2csv` 转换控制台日志 |

**检测流程**
1. `scripts/ls-doctor.sh`，把 ✘ 项都处理掉（首次需要用数据线连一次 iPhone，并打开两端的开发者模式）。
2. `scripts/ls-deploy.sh`。
3. `scripts/ls-console.sh watch`，然后在手表上打开 **Lymma → 传感器自检**：
   - 立即显示：实测采样率、姿态（横滚 / 俯仰 / 偏航）、陀螺仪三轴、加速度三轴、重力模长、前臂抬角 / 腕部旋转、主轴速度、实时计次、自检期间步数和今日步数 / 公里。
   - 逐项检查：设备运动、陀螺仪、加速度计、200 Hz 高频、计步、距离、运动权限、健康权限、与 iPhone 的连接、佩戴方向。
   - 同时 iPhone 的 **实时监测** 页会显示同样的数据和最近 10 秒的曲线，可导出 CSV。
4. 在手表上点 **开始测试训练**，做 5~10 次弯举或推举后结束。数据会自动传到 iPhone，iPhone 上可以看到轨迹、行程、爆发分析和波形。
5. `scripts/ls-pull.sh`：在 `captures/pull-*/analysis/<训练ID>/` 生成：
   - `report.txt`：基本信息、步数与距离、数据质量（丢帧、重力模长、静止零偏）、陀螺仪、加速度、姿态、手腕角度，以及逐组逐次的行程、轨迹长度、峰速、均速、峰加速度、爆发率、功率、角速度和评分
   - `report.html`：还原的动作波形、每次动作的轨迹正视图与俯视图、速度曲线（单文件，可离线打开）
   - `trajectory.html`：动态轨迹回放（三维轨迹按速度着色 + 四元数驱动的手表姿态模型 + 波形时间轴），可在页面内录制成视频
   - `samples.csv`：全分辨率每帧数据（四元数、姿态、陀螺仪、加速度、重力、世界系加速度、手腕角度）
   - `reps.csv`、`trajectories.csv`、`report.json`

**控制台日志格式**：手表每 0.1 s 打印一行 `[LS] <模式> t,rate,att_roll,…`（字段见 `LivePacket.csvHeader`），每 1 s 打印一行中文摘要。另外：`[LS-REP]` 表示每次计次，`[LS-WORKOUT]` 表示训练开始和结束，`[LS-SYNC]` 表示传输状态，`[LS-DIAG]` 表示自检项。在 Xcode 控制台里用 `LS` 过滤即可。

**拉不到数据时的备选方式**：在 iPhone 的训练详情页点右上角分享，隔空投送到 Mac，然后运行 `scripts/ls-analyze.sh ~/Downloads/xxx.lsms`。也可以在 Finder 侧栏选中 iPhone → 文件 → Lymma，把 Sessions 文件夹拖出来。

## 算法说明与边界

- **坐标系**：CoreMotion 四元数的旋转方向约定因来源而异。分析时用「重力在世界系应为 (0,0,−1)」自动判定方向，两种约定得到的结果一致（有单元测试覆盖）。
- **轨迹精度**：惯性积分会随时间漂移。这里只在单次动作的时间窗内积分，并在首尾施加零速和回位约束，形状和行程（厘米级）可信；跨动作的绝对位置不可信，所以不提供。
- **实时计次 vs 离线计次**：手表上的数字是实时预览，iPhone 上的离线分析才是准确结果。
- **爆发评分**是启发式加权（峰值速度 50%、峰值加速度 30%、爆发率 20%），满分阈值在 `SessionAnalyzer.analyzeRep` 里，建议用真实数据重新标定。
- **W/kg 功率**按「沿主轴移动单位质量」计算；乘以负重（kg）就是器械功率。

## 手表 → iPhone 实时链路（不需要服务器 / 局域网）

两台设备在 5 m 内时，WatchConnectivity 自动走蓝牙或点对点 Wi‑Fi，和是否连同一个 Wi‑Fi、是否连 Mac 都无关。

| 训练类型 | 手表记录什么 | 实时推送 | iPhone 显示 |
|---|---|---|---|
| 力量 / 功能性 / 自由（健身，默认原地） | 200 Hz 动作原始数据（加速度、陀螺仪、姿态） | 降到 15 Hz（分箱平均），每 0.5 s 一个压缩数据块；结束后传 15 Hz 完整文件（手表本地仍按 200 Hz 采集，用于手表上的实时计次） | 边收边分析：自动分组、计次、最新一次的三维手部轨迹、行程、峰速、爆发 |
| 跑步（含步行，户外；可在 iPhone 设目标距离，手表显示离目标还有多远） | GPS 路线（不记录手部轨迹），同时写入“健康”训练路线 | 每 2 s 一批 GPS 点 | 地图实时画路线（按速度着色）、距离、当前 / 平均配速、每公里分段 |

- 每秒还会推送心率、步数、步频、能量、手表计次。
- 开始 / 结束消息在离线时自动排队补发；实时链路跟不上时丢弃个别数据块，训练结束后手表仍会后台传完整文件，iPhone 以完整文件为准自动覆盖。
- 手表 App 异常退出留下的 `.raw` 会在下次启动时自动修复并同步。
- 手表开始训练时，iPhone 首页自动打开「正在训练」页面。

## 对外接口文档（给 iPhone 端开发组）

- [../docs/watch-api/README.md](../docs/watch-api/README.md)：手表 ↔ iPhone 接口（协议 v1）：消息目录、二进制格式、指令、时序与可靠性规则、接入模板。
- [../docs/watch-api/fixtures/](../docs/watch-api/fixtures/)：样例数据（所有消息、实时数据块、健身 / 跑步完整文件及期望解析结果），没有手表也能开发和测试。重新生成：`cd ../Packages/MotionKit && swift run -c release lscli fixtures --out ../../docs/watch-api/fixtures`
- [../../ios/Prototype/docs/server-api.md](../../ios/Prototype/docs/server-api.md)：社区服务器 HTTP 接口。

## 后续可做

- 用 App Intents `StartWorkoutIntent` 接入 Ultra 的 Action Button 或 Siri 开始训练。
- 用 `CMSensorRecorder` 做全天 50 Hz 加速度后台记录，自动发现「忘了开训练」的时段。
- 用 Core ML 做动作类型识别（卧推、深蹲、弯举等），配合动作库给出标准幅度参考。
- 记录负重，输出绝对功率和 1RM 估算。
