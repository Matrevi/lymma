# Lymma Docker 落地与运行手册

这套环境用于社区与推理服务的本机联调、合成数据演练和发布候选配置检查。日常 iPhone、Apple Watch 与共享 Swift 包开发仍走原来的 Xcode 流程。**本阶段只开放运维探测**。不接收训练数据，不启用账号、社区发布、模型请求、个人云备份或公网流量。范围和验证记录见[功能规格](../docs/specs/docker-foundation-v1.md)。

## 1. 执行顺序与交付条件

| 顺序 | 主责与操作 | 通过标准 | 失败处理 |
| --- | --- | --- | --- |
| 1 环境 | 服务维护者在完整仓库根目录运行 `make docker-config` | 开发、监控、生产模板均通过，生产模板使用虚构摘要 | 查覆盖文件、端口和镜像格式 |
| 2 服务 | 两端服务维护者分别执行 `make -C services/community test-ci`、`make -C services/inference test-ci` | 真实回环 HTTP 测试和 SQLite 异常测试通过，JUnit 有执行用例 | 保留失败记录，修复对应服务 |
| 3 编排 | 开发者执行 `make docker-smoke`，再用 `make docker-up` 联调 | 新项目构建、探测、容器重建、数据校验和隔离恢复通过 | 只清理失败的随机项目，保留开发卷 |
| 4 观测与演练 | 值班人按下文启动监控，验证两路样本，执行快照和恢复检查 | 两个目标均可采集并就绪，快照可读且版本正确 | 查采集和存储，缺证据时停止候选流转 |
| 5 合入与候选 | 维护者执行 `make ci BASE=origin/main`，发布负责人用真实摘要执行 `make docker-prod-check` | 归档提交、检查结果、镜像摘要和上一稳定版本，评审[生产验收矩阵](../docs/production/verification.md) | 缺业务、恢复、负载或回退证据继续保持内部范围 |

步骤 1–4 可以使用合成数据独立复现。G3 的账号隔离与模型控制、G4 的生产演练由[生产路线图](../docs/production/README.md)另行跟踪。这里的 CI 检查项 G 仅指容器冒烟。

## 2. 本机联调

需要 Git、Make、Python 3.9+ 和支持 `docker compose up --wait` 的 [Docker Compose 插件](https://docs.docker.com/reference/cli/docker/compose/up/)，构建还需要 Linux 容器引擎、Buildx、Docker Hub 和 PyPI 访问。确认 Docker 上下文指向本机，文件共享允许读取当前仓库的 `docker/`。F 的原生服务测试另用 Python 3.13 或 3.14，必要时指定 `SERVICE_PYTHON`。只做仓库检查可直接 `make check`。

```sh
docker context show
docker version
docker compose version
docker buildx version
make docker-config
make docker-smoke
make docker-up
make docker-ps
python3 docker/scripts/probes.py 18081
curl -fsS http://127.0.0.1:18081/community/readyz
curl -fsS http://127.0.0.1:18081/inference/readyz
```

[Nginx](nginx/nginx.conf) 只在宿主回环地址发布端口。可按需把 [.env.example](.env.example) 复制为本地 `docker/.env`，或在启动时使用 `LYMMA_PORT=18082 make docker-up`。同步修改探测端口。变量仅用于端口和公开镜像标识，禁止写入凭据。所有入口和项目选择见[容器工具](../tools/containers.py)。

| 探测 | 预期 | 边界 |
| --- | --- | --- |
| `/livez` | 200 | 网关进程可响应 |
| `/community/livez`、`/inference/livez` | 200，服务名和 `alive` | 进程存活 |
| `/community/readyz` | 200，`ready` | SQLite 可开启写事务、处于 WAL 模式且元数据版本匹配。异常返回 503 |
| `/inference/readyz` | 200，`ready`，`provider=disabled` | 仅推理网关进程就绪，未装载供应商客户端 |
| `/metrics`、两服务前缀下的指标及业务路由 | 404 | 指标只在容器网络提供，业务待单独验收 |

`make docker-down` 停止并移除本机 `lymma-dev` 的容器和网络，保留命名卷。再次 `make docker-up` 会复用卷。多份检出共享这个开发项目，同一引擎请只运行一份。冒烟使用独立 `lymma-ci-<随机值>`、临时端口和新卷，结束时只删除该项目的卷、容器、网络和本次本地构建镜像。禁止对开发或候选项目运行带 `--volumes` 的清理命令。

## 3. 架构与监控

[公共配置](compose.yaml)设置非 root 身份、只读根目录、临时写目录、资源上限和日志轮转。两个服务分别加入独立内部网络，只有社区使用数据卷。网关按服务名重新解析地址，重建后探测允许短暂等待。[开发覆盖](compose.dev.yaml)从 `services/` 的[允许清单](../services/.dockerignore)构建 [community](../services/community/Dockerfile) 和 [inference](../services/inference/Dockerfile)。相对路径按[首个 Compose 文件](https://docs.docker.com/compose/how-tos/multiple-compose-files/merge/)解析。

```sh
make docker-monitor
make docker-ps
curl -fsS http://127.0.0.1:13000/api/health
```

[监控覆盖](compose.monitoring.yaml)在同一开发项目追加 Prometheus 和 Grafana。命令会经 Grafana 检查预置面板和两路指标。打开 [Lymma 服务状态](http://127.0.0.1:13000/d/lymma-services)，等待两个采集周期。查看每个实例的 `up` 和 `lymma_service_ready`，正常均为 1。前者为 0 优先排查采集、网络与进程，前者为 1 且后者为 0 优先排查依赖。没有样本标记为未知。Prometheus 每 10 秒采集，保留目标为 24 小时或 128 MB，未发布端口。Grafana 使用临时存储与匿名只读展示，只供本机合成测试。关闭监控时运行 `make docker-down` 再 `make docker-up`。正式环境另建访问控制、告警通知与数据保留策略。

## 4. 社区在线快照与隔离恢复

在社区服务就绪后运行。快照只针对本机合成社区库，禁止放入真实个人数据。快照是明文，保留在忽略目录，仅供本机核验。

```sh
make docker-backup
# 将路径换成上一步输出的文件名
make docker-restore-check BACKUP=build/backups/community-实际编号.sqlite
```

[快照工具](../services/community/backup.py)通过 SQLite 在线备份接口复制已提交的数据，包括尚在 WAL 的内容。工具先恢复到独立临时库，校验 `integrity_check` 与元数据版本，再保存为权限 0600 的新文件。每次检查均使用独立路径，不替换在线库。当前容器临时空间 24 MiB，演练同时写入输入和恢复副本，只适合小型合成库。检查失败时保留原卷和上次成功的快照，不复制单独的在线主文件，不删除初始化标记。

[命名卷](https://docs.docker.com/engine/storage/volumes/)可以跨容器重建保留数据。整卷丢失时新空卷会被视为首次初始化。正式接管之前需另验卷身份、加密异域副本、删除水位重放、恢复窗口、业务对账与回切，遵循[故障处置手册](../docs/production/operations.md)。

## 5. 发布候选、更新和回退

[候选覆盖](compose.prod.yaml)无构建任务，仅绑定 `127.0.0.1:28080`，使用外部已构建的镜像。发布负责人从可信构建清单取得两个仓库路径与摘要。设置 `LYMMA_COMMUNITY_REPOSITORY`、`LYMMA_INFERENCE_REPOSITORY`，再设置 `LYMMA_COMMUNITY_SHA256`、`LYMMA_INFERENCE_SHA256`。仓库路径不含标签，摘要填 64 位小写十六进制字符。

```sh
make docker-prod-check
```

检查只解析并验证配置，不拉取候选镜像、不推送、不部署。使用示例摘要通过模板检查无法证明镜像存在或来源可信。正式发布另需验证镜像签名、依赖清单与扫描结果、外层 HTTPS、[托管密钥挂载](https://docs.docker.com/compose/how-tos/use-secrets/)、迁移可逆性、负载上限及值班人。SQLite 阶段保持单写实例。禁止将本机匿名监控或临时库用于线上。

- 更新基础镜像时复核来源和多架构清单，按 [Docker 构建建议](https://docs.docker.com/build/building/best-practices/)更新固定摘要。更改 Python 依赖先改 `services/runtime/*.in`，再在该目录执行以下命令，复核差异并重跑 F 和 G。
- 回退时停止放量，保存当前配置与故障证据。用上一稳定提交及两份已核验摘要重做候选检查，确认旧版本兼容当前数据后才允许受控回切。若不兼容，停写并按隔离恢复流程对账，禁止直接回灌覆盖在用卷。回切后复核探测、错误率和业务一致性。

```sh
cd services/runtime
for name in requirements test; do
  uv pip compile --python-version 3.13 --universal --generate-hashes --no-header \
    --only-binary :all: "$name.in" -o "$name.lock" || exit 1
done
```

## 6. 排障与证据

| 现象 | 处理 |
| --- | --- |
| Docker 命令或引擎缺失 | 先用 `make check` 和原生 F 定位代码问题。补齐本机引擎及插件后重跑 G |
| 镜像或依赖拉取失败 | 核对本地代理、DNS、仓库可达性与摘要，不关闭哈希校验 |
| 网关返回 502 或 503 | 如容器健康而宿主探测失败，先换空闲的 `LYMMA_PORT` 并确认本机已转发。用 `make docker-ps` 区分容器退出、解析失败与依赖异常。检查卷权限、可用空间和数据库版本 |
| 健康检查失败 | 用下方命令查看有限日志。只记录脱敏故障码，禁止归档原始数据、令牌、请求正文与查询串 |
| 任务被强制中断 | 用 `docker compose ls -a` 核对随机项目名和执行记录，只处理本次遗留项目，禁止全局清理 |

```sh
docker compose -p lymma-dev -f docker/compose.yaml -f docker/compose.dev.yaml \
  -f docker/compose.monitoring.yaml logs --tail 50
```

每次候选复核填写提交、平台和镜像摘要、探测结果、快照时间、恢复耗时、数据核对结果、未验项、回退版本与责任人。发布判定按 [PRD15–18](../docs/production/verification.md)执行。
