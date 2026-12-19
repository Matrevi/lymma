# AtomHouse 合成训练同步与恢复

涉及范围 `repo`、`apps`、`services/sync`、`services/community`、`services/inference`、`packages/training-core`

## 需求与边界

按[工业化实施计划](../production/training-rollout.md)推进。承接[部署基线](atomhouse-core.md)、[社区身份](pb-p2-v3-auth-community-chat.md)、[组摘要契约](../../services/sync/README.md)和[双端接口](training-interfaces-v1.md)。基线为远端 main 4473992。主写工具、iPhone 适配器与联测用例，保留页面、端内日志、Watch 训练逻辑和现有 Python 路由。只测试隔离合成数据，不能因健康写入获准而启用云备份。

## 行为与异常

- 在 lymmacoretest 增加 POST training，用户来自平台当前调用，拒绝主体字段。专用表 training_log 不给 participant 或外部用户开放。云端固定测试动作、UUID 前缀和时间，不接受真实样本。手机生产入口关闭。独立验证 FastAPI 身份和权限，不能将其令牌当作平台会话。
- 以 generation 区分授权世代，版本单调递增。明确允许后方可条件写、读本人集合和删除。拒绝陈旧版本，重复操作无额外计数，墓碑阻止复活，撤销后清空当前视图并拒绝旧请求。写入和自动快照同一批提交，损坏时停止写入，允许从同版完好副本读取。容量限制应给出稳定错误并为撤销保留余量。
- iPhone 提供独立同步队列与受限 HTTPS 传输。按已认证主体和授权世代隔离持久化，退出停止任务，旧回调不能改新队列。断网或临时错误有限退避，遵守 Retry-After，冲突与登录问题停发。只验证合成输入和离线重启，不接入真实日记。
- 演练仅限空的专用表。每次只清理已核对归属和测试标志的键。备份到私有对象后下载核对，移除本轮主副本之一验证降级恢复，恢复后比对并清理。只保存计数和版本。失败后禁止删表。

## 验收条件

1. 匿名、越界字段、换人、旧世代、同号异载荷、旧版本、重复请求、删除后重放、写入失败、快照损坏均有负向或恢复检查。离线验证不同 caller 同 ID 互不影响。
2. 预检与发布验证表结构、权限、函数版本，真实合成写入与恢复后核对表和对象无本轮残留。不得把 owner 演练当作两个受限身份登录。
3. iPhone 验证队列重启、撤销、重试、换号与 HTTP 结果。用相同协议将手机合成请求交给 Mac 受控 CLI，验证云端写入。设备直接联网只做未登录检查。两台真机重跑单测及 WatchConnectivity 只读状态查询，记录缺项。
4. 仓库检查、Python 两服务、Swift 核心与协议验证、上线和回退步骤均可复核。真实身份接入、模型、健康记录、公开流量、自动计费均不放行。

5. 主线回归检查中服务测试应能从各自目录找到 services 包；深蹲连续动作样本不得跨 2.7 秒缺帧，且空摘要应报告断言失败而非数组越界。按 [P5](pb-p5-ppt-backend-closure.md) 核对原 16 条加 4 条深蹲提示。不调整产品动作阈值。

6. 以最新 main 的真机编译为前提，修复端内新旧同名类型解析与 Swift 6 编译阻塞。计划存储和 Agent 决策遵循 TrainingCore.WorkoutCart，页面保持端内类型。以双端测试确认兼容，不更改用户训练记录或平台设置。

7. 主线营养适配器显式将五种端内餐次映射到共享类型，保持端内短码存储不变。决策卡优先采用给定版本，仅在缺失时异步读取存储，聊天响应保留原离线分支。

8. 相机预览只在主线程读取已锁保护的预览引用，采集仍归现有串行队列。不可给 AVCaptureSession 新增全局并发声明。仅验证编译及合成相机路径。

9. 回环 HTTP 显式开启社区业务路由，两个独立合成身份注册，私有动态仅本人读，刷新后旧会话失效，退出后拒绝继续读取。默认运维模式仍然不挂载业务路由。手机 P2 至 P4 夹具按当前共享枚举与 Swift Testing 的断言语义校验。

## 执行记录

- 2026-12-20 核对远端最新主线和部署工作树。主工作区有两处 Xcode 未提交变动，独立工作树从 origin/main 建立，带入 b8ad436 的 AtomHouse 增量。

### 发布前回归

- 既有 main 将同名页面和共享类型混用，并有异步默认值、重复解包、跨隔离相机引用及测试枚举过期问题。明确类型和执行线程，按共享契约中的 muscleGain、nuts、mat_shoulders 更新合成断言。首次服务测试缺少仓库导入路径，改为服务入口设置路径。缺帧用例按既有阈值补连续站立样本，未改产品计次逻辑。
- 服务目录分别执行 make test-ci。社区 9 项通过，含双身份私有可见性、刷新轮换、退出及备份恢复；推理 15 项通过。练习事件测试初次未传 JUNIT_FILE，按工具约定传入后 4 项通过。swift test 验证 TrainingCore 67 项、MotionKit 26 项、LiveLink 3 项通过。
- xcodebuild -showdestinations 确认两个实际目标，分别以独立构建目录运行。iPhone 17 Pro Max（iOS 27.3）175 项 Swift Testing 和 5 项 XCTest 通过，云访问用例按设计留待发布后。Apple Watch Series 10（watchOS 26.6）24 项单测与首页 UI 检查通过。第一次只读联测手表已配对但不可达，等待 45 秒超时，前台重开后收到 status 成功回复，合成请求已提取。
- 预发布构建再加入成对设备状态用例。仅在显式开启时运行，实际复测通过。手机 UI 定向执行 testCameraUsesSelectedExercise 与 testFailedSaveRetainsCorrection 两项均通过。本轮没有重跑完整 UI 套件。
- make check BASE=origin/main 通过 62 项，make plan BASE=origin/main 为 ABCEFG，make overlap BASE=origin/main 重叠 0。python3 -B -m tools.atomhouse.release 模拟通过，预期首发增加训练表。未安装 Docker，未运行容器 G；本机仅真机测试，未运行模拟器 CI。
