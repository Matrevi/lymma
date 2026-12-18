# Docker 本机联调与发布候选 v1

涉及范围 `repo`、`services/community`、`services/inference`

## 需求与边界

在 [G3–G4](../production/README.md) 前建立可重复的云服务运行环境。手机、手表、签名与 Swift 包仍按原流程构建。社区与推理各自提供独立的 FastAPI 运维入口。此阶段只交付运行基础、容器编排、状态探测、持久化与验证工具。禁止开放真实发帖、账号、模型请求、个人备份或外网发布。生产覆盖文件用于受控候选验证，正式放量继续受 [PRD09–18](../production/verification.md) 约束。

## 行为与异常

- 各服务维护自己的 Dockerfile。根目录 `docker/` 管理 Compose、开发与生产覆盖、Nginx、可选 Prometheus/Grafana、示例变量与演练脚本。开发和验收使用不同的项目、网络及卷。容器非 root 运行，限制权限、CPU、内存与日志大小。环境文件不存密钥，构建上下文按允许文件收窄。
- 开发默认仅 Nginx 在本机 127.0.0.1:18081 接收探测，启动后从宿主校验实际可达性，分别转到两个服务。内部 `/livez` 报告进程存活，`/readyz` 报告本阶段依赖状态，`/metrics` 仅允许内部采集。不提供外部业务路由，不打印请求正文、查询串或凭据。推理禁用真实供应商并明确报告关闭。监控按需启动，本机与生产分开。
- 社区首次初始化独立 SQLite WAL 数据卷。文件被移除、损坏或无法写入时就绪检查返回 503，不静默重建运行中的数据库。支持在线一致性快照和隔离恢复验证，不覆盖在线数据库，销毁测试卷仅限本次随机项目。推理不挂数据卷。
- 生产配置只接受显式提供的带 SHA-256 摘要的候选镜像，不从工作区构建、不自动推送或部署。外层 HTTPS、托管密钥、异域加密备份、告警接收与真实故障接管须在上线前另验。
- A 继续离线运行。F 按受影响的服务运行真实测试并核对 JUnit。新增 G 检查 Compose 配置和隔离容器冒烟。镜像内 Python 代码、Dockerfile 和共享运行时改动同时触发 F 与 G。Docker 改动不触发双端或私有备份任务。缺工具或运行引擎明确受阻。Jenkins 在隔离 Linux 环境运行，禁止将共享宿主的 Docker 接口暴露给未受信 PR。

## 验收条件

1. 开发与生产配置可解析。生产缺少镜像、使用浮动标签时拒绝启动。检查端口、网络、只读根文件系统、资源和安全设置。监控不随默认启动开放。显式启动监控时核对面板、两服务采集与就绪样本。校验项目卷名称和挂载目标，禁止复用其他项目的卷。
2. 两个服务的真实 HTTP 测试均通过，社区库损坏时存活正常而就绪失败。推理关闭时无出站调用，业务入口不可用。服务测试产出非空 JUnit。
3. 隔离构建启动后，两个探测均可达，外部指标和业务入口不可达。写入合成标记后重建社区容器，数据仍在，快照隔离恢复校验通过。停止测试后只清理本次测试项目。
4. 新增 CI 路径映射、失败与受阻测试。运行 `make check`、`make ci BASE=origin/main`，分开记录静态、服务、容器与外部未验项目。
5. 提供本机启动、停止、排障、版本固定、候选验证、回退和备份恢复步骤。更新模块与 CI 导航，保留原开发流程。

## 执行记录

- 2026-12-18，基线 `e3c0afe`。两个服务仅有协议文档，未安装可用 Docker CLI。计划在隔离环境验证，真实生产部署不在本次范围。
- 服务验证使用合成数据。Python 3.14 下分别运行 `make -C services/community test-ci` 和 `make -C services/inference test-ci`，通过 3 项与 2 项测试，F 核对两个 JUnit 报告。覆盖真实回环 HTTP、锁竞争、移除及损坏数据库、关闭业务入口、WAL 在线快照和损坏快照拒绝。
- 本机使用临时 Linux arm64 虚拟机，Docker CLI 29.10.2、Engine 29.5.2、Compose 5.8.1。为下载依赖，构建阶段通过临时环境转发本机代理。固定摘要的 Python 3.13、Nginx 和两个服务镜像构建或拉取成功。Colima 等待虚拟机全部初始化时超时，Lima 仍显示运行，Docker 引擎持续可用，容器测试与最终 CI 均通过。已关闭并清理本次临时虚拟机，未安装系统级 Docker。
- `make docker-config` 通过开发、监控与生产模板检查。`make docker-prod-check` 使用本地构建的两份镜像摘要通过，变量缺失和填入 `latest` 均被拒绝。未连接候选注册表或发布生产镜像。
- `make docker-smoke` 通过。网关转发的四个探测均可达，外部指标和业务路径均为 404。社区重建后合成标记 17 仍在，快照隔离恢复通过。复核 `docker volume ls`，随机项目的测试卷已清理，开发卷保留。
- 初测端口 18080 被本机其他程序占用，容器健康但宿主探测返回 502。改为 18081 并增加启动后宿主探测。`make docker-up`、`make docker-ps`、`make docker-backup`、`make docker-restore-check BACKUP=<本次快照>`、`make docker-down` 后再启动均通过，快照权限为 0600。
- `nginx -t` 和 `promtool check config /etc/prometheus/prometheus.yml` 在对应容器中通过。持有社区写锁期间，社区存活 200、就绪 503，推理就绪 200 且供应商关闭。Prometheus 查询中社区 `lymma_service_ready` 按 1 → 0 → 1 变化，两路 `up` 保持 1。
- `make docker-monitor` 通过，Grafana 健康接口、预置 Lymma 面板和数据源查询成功，社区与推理两个实例的 `up` 与 `lymma_service_ready` 均为 1。没有用真实数据或对外接入监控。
- `make check`、`make check PYTHON=/opt/homebrew/bin/python3.14`、`make ci BASE=origin/main` 通过。A 共 38 项，F 共 5 项，G 完成隔离构建与演练。`make overlap` 相对本地 `origin/main` 无重叠，`git diff --check` 通过。
- 未验证真实 Jenkins 节点、候选镜像来源与签名、外层 TLS、真实业务权限、生产负载与告警、异域灾备和故障接管。本次没有执行生产发布，未改动或构建 Apple 客户端。后续按[执行手册](../../docker/README.md)和[生产验收矩阵](../production/verification.md)逐项验收。
