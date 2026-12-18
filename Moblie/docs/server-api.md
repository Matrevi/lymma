# LuckyStar 社区服务器接口文档

> 版本：1.0　·　文档日期：2026-12-18　·　服务端代码：[server/luckystar_server.py](../server/luckystar_server.py)
>
> 社区功能（账号与基础信息、器械动作与重量记录、标准动作、好友、朋友圈）的 HTTP 接口。服务器目前运行在开发组的 Mac 上（局域网），以后可以原样部署到云主机。
> 手表与 iPhone 之间的接口见 [watch-api/README.md](../../Watch/docs/watch-api/README.md)。

## 1. 基本约定

| 项 | 约定 |
|---|---|
| 地址 | `http://<Mac 局域网 IP>:8787`，例如 `http://192.168.27.98:8787`。Mac 上运行 `scripts/ls-server.sh status` 查看 |
| 自动发现 | 局域网 Bonjour 服务类型 `_luckystar._tcp`（参考实现：`LuckyStarPhone/Community/CommunityStore.swift` 的 `ServerDiscovery`） |
| 格式 | 请求和响应都是 JSON（UTF‑8），**字段名为下划线风格**（Swift 用 `keyDecodingStrategy = .convertFromSnakeCase`） |
| 时间 | Unix 秒（Double），例如 `1797594334.43` |
| ID | 16 位十六进制字符串 |
| 鉴权 | 除注明“无需登录”的接口外，都要带请求头 `Authorization: Bearer <token>`；token 在注册时返回，请存钥匙串 |
| 成功 | HTTP 200，返回对象或数组；没有返回内容的接口返回 `{"ok": true}` |
| 失败 | HTTP 4xx / 5xx，返回 `{"error": "中文原因，可直接显示"}` |

常见错误码：`400` 参数不对 · `401` 未登录或 token 失效（客户端应清除 token 并引导重新创建账号）· `404` 不存在或无权查看（不区分这两种，避免泄露）· `413` 数据太大 · `500` 服务器出错。

iOS 工程需要：
- Info.plist：`NSAppTransportSecurity` → `NSAllowsLocalNetworking = YES`（局域网 HTTP）；`NSBonjourServices` = `["_luckystar._tcp"]`；`NSLocalNetworkUsageDescription`。
- 发图片时：`NSPhotoLibraryUsageDescription`（用 PhotosPicker 时可不需要，但建议加上）。

## 2. 数据对象

### User（用户）

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | String | |
| `name` | String | 昵称 |
| `avatar` | String | 头像（一个 emoji），默认 `💪` |
| `bio` | String | 简介 |
| `friend_code` | String | 6 位好友码（只在“我的资料”里返回） |
| `gender` | String | `""` / `"男"` / `"女"`（只在我的资料里） |
| `birth_year` | Int? | 只在我的资料里 |
| `height_cm` | Double? | 只在我的资料里 |
| `body_weight_kg` | Double? | 我的资料里；好友主页里也会返回 |
| `created_at` | Double | 只在我的资料里 |

公开信息（别人能看到的）只有 `id`、`name`、`avatar`、`bio`。

### Exercise（器械动作）

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` / `user_id` | String | |
| `name` | String | 例如“杠铃卧推” |
| `equipment` | String | 杠铃 / 哑铃 / 固定器械 / 绳索 / 壶铃 / 自重 / 药球 / 其他（自由文本） |
| `muscle` | String | 主要肌群，例如“胸”“腘绳肌 / 臀” |
| `default_kg` / `default_reps` / `default_sets` | Double? / Int? / Int? | 常用重量、次数、组数（记一笔训练后自动更新为该次的重量和次数） |
| `notes` | String | |
| `best_kg` | Double? | 历史最大重量（服务器计算） |
| `last_log` | Object? | 最近一次记录 `{kg, reps, sets, performed_at}` |
| `standard_count` | Int | 关联的标准动作数量 |
| `created_at` / `updated_at` | Double | |

### ExerciseLog（训练记录）

`id`、`exercise_id`、`user_id`、`kg`、`reps`、`sets`、`session_id`（可选，手表训练 ID）、`notes`、`performed_at`、`created_at`。

### Standard（标准动作）

手表录下的一次“标准”动作，用作以后的对比参考。

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` / `user_id` | String | |
| `exercise_id` | String? | 关联的器械动作 |
| `name` | String | |
| `kg` | Double? | 当时的重量 |
| `metrics` | Object | 数值指标（键为下划线风格，见下），**只包含数字** |
| `source` | String? | 来源，参考实现写 `"<训练ID>#<组>-<次>"` |
| `trajectory` | [{x,y,z}] | 三维手部轨迹（米），**只在详情 / 创建时返回** |
| `axis` | {x,y,z} | 主运动轴，只在详情里返回 |
| `velocity` | [Double] | 主轴速度曲线，只在详情里返回 |
| `created_at` | Double | |

`metrics` 的键（来自 MotionKit 的 `RepReport`，参考实现全部上传）：`rom` 行程 m · `path_length` m · `duration` s · `peak_velocity` m/s · `mean_concentric_velocity` m/s · `peak_acceleration` m/s² · `rate_of_force` m/s³ · `time_to_peak_velocity` s · `peak_angular_velocity` °/s · `peak_power_per_kg` W/kg · `elevation_range` ° · `roll_range` ° · `explosiveness` 0–100 · `recorded_at` Unix 秒。

> 注意：Swift 的 `convertFromSnakeCase` **不会**转换字典的键，`metrics` 解码为 `[String: Double]` 后仍用 `metrics["peak_velocity"]` 读取。

### Post（朋友圈动态）

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | String | |
| `author` | User（公开信息） | |
| `text` | String | 最多 2000 字 |
| `images` | [String] | 图片路径，例如 `/media/3f2a….jpg`，拼上服务器地址访问 |
| `workout` | Object? | 训练摘要（客户端自定义的 JSON 对象，服务器原样保存），见下 |
| `standard` | Standard? | 附带的标准动作（不含轨迹，查看轨迹请调详情接口） |
| `likes` | [{id, name}] | 点赞的人 |
| `liked` | Bool | 我是否点过赞 |
| `comments` | [{id, text, created_at, user: {id, name, avatar}}] | |
| `mine` | Bool | 是否是我发的 |
| `created_at` | Double | |

参考实现使用的 `workout` 字段：`title`、`kind`（`motion` / `route`）、`start`、`duration`；健身另有 `sets`、`reps`、`hand_travel`、`peak_explosiveness`；跑步另有 `distance`（米）、`pace`（秒/公里）；通用的 `steps`、`avg_hr`、`kcal`、`session_id`。

## 3. 接口

### 3.1 服务与账号

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/health` | 无需登录。返回 `{ok, name: "LuckyStar", version, time, users}`，用来检测服务器是否在线 |
| POST | `/api/register` | 无需登录。创建账号，返回 `{user, token}` |
| GET | `/api/me` | 我的资料（User，完整字段） |
| PATCH | `/api/me` | 修改资料，只传要改的字段，返回新的 User |
| GET | `/api/users/<id>` | 他人主页：公开信息 + `is_friend`；如果是好友，另有 `body_weight_kg` 和 `exercises`（Exercise 数组） |

注册请求（`name` 必填，其余可选，与 PATCH 可用字段相同）：

```json
POST /api/register
{"name": "阿星", "body_weight_kg": 72.5, "height_cm": 178}
```

```json
{"user": {"id": "57000595c3aa5776", "name": "阿星", "avatar": "💪", "bio": "", "friend_code": "QHHYQM",
          "gender": "", "birth_year": null, "height_cm": 178.0, "body_weight_kg": 72.5, "created_at": 1797594334.34},
 "token": "<token>"}
```

PATCH `/api/me` 可用字段：`name`、`avatar`、`bio`、`gender`（字符串）；`birth_year`（整数）；`height_cm`、`body_weight_kg`（数字，0–10000）。传 `null` 表示清空。

> 原型阶段没有密码：token 就是登录凭证，丢了就无法再登录同一个账号。正式上线前需要补上密码 / Apple 登录。

### 3.2 器械动作与训练记录

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/presets` | 无需登录。内置器械动作库 `[{name, equipment, muscle}]`（28 个） |
| GET | `/api/exercises` | 我的器械动作（按最近更新排序） |
| POST | `/api/exercises` | 新建：`{name, equipment, muscle, default_kg, default_reps, default_sets, notes}`（`name` 必填） |
| PATCH | `/api/exercises/<id>` | 修改，字段同上 |
| DELETE | `/api/exercises/<id>` | 删除（它的训练记录一起删除；关联的标准动作保留，只是不再关联） |
| GET | `/api/exercises/<id>/logs` | 训练记录，最近 200 条，按时间倒序 |
| POST | `/api/exercises/<id>/logs` | 记一笔：`{kg, reps, sets, notes?, session_id?, performed_at?}`；同时更新该动作的 `default_kg`、`default_reps` |
| DELETE | `/api/logs/<id>` | 删除一条训练记录 |

```json
GET /api/exercises
[{"id": "e9363be263207b88", "user_id": "57000595c3aa5776", "name": "杠铃卧推", "equipment": "杠铃", "muscle": "胸",
  "default_kg": 62.5, "default_reps": 8, "default_sets": 4, "notes": "",
  "created_at": 1797594334.41, "updated_at": 1797594334.43,
  "best_kg": 62.5, "last_log": {"kg": 62.5, "reps": 8, "sets": 4, "performed_at": 1797594334.43}, "standard_count": 0}]
```

### 3.3 标准动作

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/standards[?exercise_id=<id>]` | 我的标准动作列表（不含轨迹） |
| POST | `/api/standards` | 保存，见下 |
| GET | `/api/standards/<id>` | 详情（含轨迹）。自己的或好友的都能看 |
| DELETE | `/api/standards/<id>` | 删除自己的 |

```json
POST /api/standards
{"name": "卧推标准动作", "exercise_id": "e9363be263207b88", "kg": 60,
 "data": {"trajectory": [{"x": 0, "y": 0, "z": 0}, {"x": 0, "y": 0.01, "z": 0.2}],
          "axis": {"x": 0, "y": 0, "z": 1}, "velocity": [0, 0.5, 0],
          "rom": 0.42, "peak_velocity": 0.8, "source": "<训练ID>#1-3"}}
```

- `data.trajectory` 必填，2–2000 个点；`data` 里其余**数字字段**都会出现在返回的 `metrics` 里。
- 轨迹直接用 MotionKit `RepReport.trajectory`（80 个点）、`SetReport.axis`、`RepReport.velocityCurve`。参考实现：`CommunityStore.saveStandard`。

```json
{"id": "da17490955e651a1", "user_id": "57000595c3aa5776", "exercise_id": "e9363be263207b88", "name": "卧推标准动作", "kg": 60.0,
 "created_at": 1797594334.44, "metrics": {"rom": 0.42, "peak_velocity": 0.8}, "source": "<训练ID>#1-3",
 "trajectory": [{"x": 0, "y": 0, "z": 0}, {"x": 0, "y": 0.01, "z": 0.2}], "axis": {"x": 0, "y": 0, "z": 1}, "velocity": [0, 0.5, 0]}
```

### 3.4 好友

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/friends` | 好友列表（公开信息） |
| POST | `/api/friends` | `{code: "QHHYQM"}`（不区分大小写）。**原型阶段输入好友码即互为好友，无需对方确认**；返回对方公开信息 |
| DELETE | `/api/friends/<id>` | 删除好友（双向解除） |

### 3.5 朋友圈

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/feed?before=<时间>&limit=<1–50>` | 我和好友的动态，按时间倒序。翻页：`before` 传上一页最后一条的 `created_at`；返回少于 `limit` 条表示到底了 |
| POST | `/api/posts` | 发布：`{text, images, workout, standard_id}`，至少有一项不为空；`images` 最多 9 个，必须是 `/api/media` 返回的路径；`standard_id` 必须是自己的标准动作 |
| DELETE | `/api/posts/<id>` | 删除自己的动态 |
| POST | `/api/posts/<id>/like` | 点赞 / 取消点赞（切换），返回更新后的 Post |
| POST | `/api/posts/<id>/comments` | 评论：`{text}`（最多 500 字），返回更新后的 Post |
| DELETE | `/api/comments/<id>` | 删除自己的评论 |

只有作者本人和作者的好友能看到、点赞、评论一条动态；其他人访问返回 404。

```json
POST /api/posts/d8924339ddc5dd4b/comments   {"text": "太强了"}
{"id": "d8924339ddc5dd4b", "author": {"id": "57000595c3aa5776", "name": "阿星", "avatar": "💪", "bio": ""},
 "text": "今天卧推 62.5 kg", "images": [],
 "workout": {"title": "力量训练", "kind": "motion", "start": 1797588000, "duration": 1800, "sets": 4, "reps": 26},
 "standard": {"id": "da17490955e651a1", "name": "卧推标准动作", "kg": 60.0, "metrics": {"rom": 0.42, "peak_velocity": 0.8}, "…": "…"},
 "created_at": 1797594334.47, "likes": [{"id": "a045fbb26857f1e7", "name": "小李"}], "liked": true,
 "comments": [{"id": "a6c7e63d6e57706a", "text": "太强了", "created_at": 1797594334.49,
               "user": {"id": "a045fbb26857f1e7", "name": "小李", "avatar": "💪"}}],
 "mine": false}
```

### 3.6 图片

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/api/media` | 请求体为图片**原始字节**（不是 multipart），支持 JPEG / PNG / HEIC，最大 10 MB。返回 `{url: "/media/<文件名>", bytes}` |
| GET | `/media/<文件名>` | 无需登录。读取图片（带长期缓存头） |

建议客户端先把长边压到 1600 像素、JPEG 质量 0.8 左右再上传（参考实现 `UIImage.resizedForUpload`）。发动态时先逐张上传，再把返回的 `url` 放进 `images`。

## 4. 调试

```bash
scripts/ls-server.sh start | stop | restart | status | log | backup
python3 server/selftest.py                          # 接口自检（临时实例，30 项）
python3 server/selftest.py http://<地址>:8787       # 对正在运行的服务器自检（会创建测试用户）
curl http://<地址>:8787/api/health
```

浏览器打开 `http://<地址>:8787/` 可以看服务器统计（用户数、动作数、动态数）。

## 5. 当前限制（原型阶段）

- 只在局域网可用：iPhone 和 Mac 要连同一个 Wi‑Fi 或热点，开启了“客户端隔离”的公司 / 公共 Wi‑Fi 连不上。异地访问需要 Tailscale 之类的组网或部署到云端。
- 没有密码和好友确认；HTTP 未加密（只在局域网放开）。
- 没有推送通知；朋友圈需要下拉刷新。
- 接口变更会在本文档底部记录。

| 日期 | 版本 | 变更 |
|---|---|---|
| 2026-12-18 | 1.0 | 首个版本 |
