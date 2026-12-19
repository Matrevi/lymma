# Lymma 云端托管部署与服务器规格估算指南

> 本文档面向 Lymma（`luckystar`）当前完整后端架构（`services/community` + `services/inference` 含 P3 识图与 P4 Personal Agent），说明 **云端模型选型（`qwen4-max`、`kimi-k3.1-pro` 等）**、**云端必须部署的组件** 以及 **不同用户规模下的服务器内存、CPU 与磁盘估算**。

---

## 一、`kimi-k3.1-pro` 与 `qwen4-max` 模型兼容说明

### 1. 结论：**两者都可以直接接入，且无需自建 GPU 服务器**

Lymma 云端推理与 Personal Agent 通过 [provider.py](../services/inference/provider.py) 中的 `OpenAICompatibleProvider` 走标准 **OpenAI Chat Completions 协议**（`/chat/completions`），因此 **凡是提供 OpenAI 兼容接口的云端大模型 API** 都可以无缝切换：

| 模型选项 | 常见接入地址（`LYMMA_LLM_BASE_URL`） | 模型 Code（`LYMMA_LLM_TEXT_MODEL`） | 注意事项与推荐参数 |
| --- | --- | --- | --- |
| **通义千问（百炼免费额度）** | `https://dashscope.aliyuncs.com/compatible-mode/v1` | `qwen4-max`（按百炼控制台实际模型 Code） | 旗舰大模型响应有时在 4–10 秒；建议配置 `LYMMA_LLM_RESPONSE_FORMAT=json_object`、`LYMMA_LLM_DISABLE_THINKING=1`、`LYMMA_AGENT_TIMEOUT_SECONDS=12` |
| **Kimi（月之暗面 / 百炼托管）** | `https://api.moonshot.cn/v1` 或百炼兼容端点 | `kimi-k3.1-pro`（以所选平台控制台 Code 为准） | 同样支持标准 OpenAI 兼容协议；若模型自带深度思考链，建议开启 `LYMMA_LLM_DISABLE_THINKING=1` 避免聊天首包过慢；若需拍餐/器械识图，请额外核对所选模型是否支持图像输入或单独指定 `LYMMA_LLM_VISION_MODEL` |
| **其他兼容模型（DeepSeek / OpenAI 等）** | 对应厂商 `/v1` 兼容端点 | 如 `deepseek-chat` / `gpt-4o-mini` | 零代码改动，仅换环境变量 |

> **关键结论**：大模型推理完全托管在厂商云 API 上，**你自己的云服务器不需要 GPU**，只需极轻量的普通 CPU 云主机即可。

---

## 二、云端实际需要部署哪些服务？

结合当前仓库的 [docker/compose.yaml](../docker/compose.yaml) 与 [生产服务设计](production/services.md)，云端只需要部署 **3 个轻量容器**（均基于 Alpine / Python slim + 标准库 SQLite WAL，**零 PostgreSQL、零 Redis、零向量数据库**）：

| 组件 | 目录 / 镜像 | 职责 | 持久化数据 |
| --- | --- | --- | --- |
| **1. 反向代理网关 (`gateway`)** | `nginxinc/nginx-unprivileged`（HTTPS/TLS 终端） | 统一入口、HTTPS 证书、转发 `/v1/auth` `/v1/posts` `/v1/knowledge` `/ws/community` 到社区服务，转发 `/v1/inference/*` `/v1/agent/*` 到推理与 Agent 服务 | 无（仅证书与静态配置） |
| **2. 社区与认证服务 (`community`)** | [services/community](../services/community/README.md)（FastAPI + SQLite WAL + WebSocket） | 邮箱注册/登录/Token、公开广场动态、圈子、评论、关注、私聊 WebSocket、知识卡、每日问答、社区图片存储 | 独立数据卷 `community-data:/data`（`community.sqlite` + 压缩图片目录） |
| **3. 推理与 Personal Agent 服务 (`inference`)** | [services/inference](../services/inference/README.md)（FastAPI + SQLite WAL + FTS5） | P3 6 类识图/计划接口 + P4 Personal Agent 多轮会话、FTS5 零向量记忆检索、Guardrail 校验、决策卡、Proactive 主动留言、Dreaming 规则学习 | 独立数据卷 `agent-data:/data`（`agent.sqlite`；与社区库零共享，**不存任何训练视频或 HealthKit 原始数据**） |

> **为什么极度省资源？**
> 1. 遵循 Lymma 隐私边界：训练视频、骨骼关键点、手表 50 Hz IMU 波形、HealthKit 原始样本和个人日记**全部留在 iPhone / Apple Watch 本地**，绝不上传云端。
> 2. 借鉴 Linger 零 Embedding 设计：Personal Agent 记忆检索基于 SQLite 原生 FTS5 + 中文 Bigram + RRF，**不需要额外跑向量数据库或 Embedding 模型**（省下 2–8 GB 内存）。

---

## 三、云服务器内存（RAM）与存储（Disk）精确估算

### 1. 各进程常驻内存拆解

| 进程 / 组件 | 单实例常驻内存 | 并发峰值内存 | 备注 |
| --- | :---: | :---: | --- |
| Linux 系统 + Docker Daemon | ~300 MB | ~450 MB | Ubuntu / Debian 轻量镜像 |
| `gateway` (Nginx + TLS) | ~20 MB | ~50 MB | 极低开销 |
| `services/community` (Uvicorn + FastAPI + SQLite WAL) | ~90 MB | ~250 MB | 含 WebSocket 连接与图片上传缓冲 |
| `services/inference` (P3 + P4 Agent + SQLite FTS5) | ~110 MB | ~400–512 MB | 含 SSE 长连接、512 KB 识图内存解码与 FTS5 页缓存 |
| 可选监控（Prometheus + Grafana，Demo 期可不开） | ~350 MB | ~600 MB | 仅正式运维需要 |
| **业务核心合计（不含监控）** | **~520 MB** | **~1.15 GB** | — |

### 2. 存储空间（磁盘）增长拆解

| 存储类别 | 占用规律 | 演示 / 50 人内 | 500 活跃用户（半年） | 5,000 活跃用户（一年） |
| --- | --- | :---: | :---: | :---: |
| 操作系统 + Docker 镜像（Python slim + Nginx） | 固定基线 | ~4 GB | ~5 GB | ~6 GB |
| `community.sqlite`（账号/帖子/评论/私聊） | 约 50–150 KB / 人·月 | < 50 MB | ~0.5 GB | ~8 GB |
| 社区上传压缩图片（单张 <= 512 KB） | 约 5–15 MB / 活跃人·月 | ~0.5 GB | ~30 GB | ~300 GB（建议迁对象存储 OSS/R2） |
| `agent.sqlite`（多轮对话/摘要/FTS5 索引/规则） | 约 30–80 KB / 人·月（纯脱敏文本） | < 30 MB | ~0.3 GB | ~5 GB |
| 容器滚动日志 + SQLite 每日自动备份（保留 7–14 天） | 镜像+库体积 1.5x | ~1 GB | ~5 GB | ~25 GB |
| **磁盘总需求（含余量）** | — | **~10 GB（推荐 20–40 GB）** | **~50 GB（推荐 80 GB）** | **100 GB 系统盘 + OSS 对象存储** |

### 3. 分阶段服务器选型建议（直接照着买）

| 阶段 | 目标并发 / 用户规模 | 推荐配置（CPU / 内存 / 磁盘 / 带宽） | 月成本参考（国内云轻量应用服务器） | 部署建议 |
| --- | --- | --- | :---: | --- |
| **黑客松 / PPT 演示 / 内测（当前阶段）** | 1–50 人，并发 < 10 | **2 核 CPU · 2 GB 内存 · 40 GB SSD · 3–5 Mbps** | 约 ¥25–50 / 月 | 关闭监控栈，直接一台轻量云跑 `gateway + community + inference`，绰绰有余 |
| **小规模公测（推荐起步稳妥版）** | 100–500 人，并发 20–50 | **2 核 CPU · 4 GB 内存 · 80 GB SSD · 5 Mbps** | 约 ¥60–120 / 月 | 开启每日 SQLite 备份与基础监控，内存余量充足不 OOM |
| **正式运营成长版** | 1,000–5,000 人 | **4 核 CPU · 8 GB 内存 · 100 GB SSD + 对象存储（OSS）** | 约 ¥200–400 / 月 | 社区图片迁至对象存储 + CDN，避免占满单机磁盘与带宽 |

---

## 四、云端部署时的两个必做收尾项

1. **放开 Nginx 业务路由**：当前仓库 [docker/nginx/nginx.conf](../docker/nginx/nginx.conf) 是最小运维基线（仅放行 `/livez` 与 `/readyz`），上线联调时需在反代层配置 TLS（HTTPS）并增加 `/v1/auth`、`/v1/posts`、`/v1/circles`、`/v1/knowledge`、`/v1/conversations`、`/ws/community` → `community:8000`，以及 `/v1/inference/`、`/v1/agent/` → `inference:8000`（并给 `/v1/agent/turns` 开启 `proxy_buffering off` 支持 SSE 流式响应）。
2. **调高 `inference` 容器内存与持久化卷**：启用 `LYMMA_AGENT_API=1` 时，在生产覆盖编排中给 `inference` 挂载独立卷 `agent-data:/data`、设置 `LYMMA_AGENT_DATA=/data`，并将 `mem_limit` 从 `256m` 调整为 `512m`。
