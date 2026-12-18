# LuckyStar · iPhone 端（参考实现）

接收 Apple Watch 的数据并分析、可视化：训练记录、三维手部轨迹、跑步地图，以及社区功能（动作库、标准动作、好友、朋友圈）。

手表 App、算法包 MotionKit 和手表 ↔ iPhone 接口文档在 [../Watch](../Watch)。

## 目录结构

```
Moblie/
├── LuckyStar.xcodeproj   手机 App 工程；同时用 ../Watch/LuckyStarWatch 的源码编译手表 App 并内嵌进来
├── LuckyStarPhone/       iOS App：接收、分析、健康数据、图表与 3D 轨迹、社区
├── Config/               手机的 Info.plist 与 entitlements
├── server/               社区服务器（Python 标准库 + SQLite）及接口自检
├── scripts/ls-server.sh  服务器管理
└── docs/server-api.md    社区服务器 HTTP 接口
```

依赖 `../Watch/Packages/MotionKit`（本地 Swift 包），所以拉代码时要把 `Moblie` 和 `Watch` 两个文件夹一起拉下来，保持同级。

## 运行

1. 用 Xcode 打开 `LuckyStar.xcodeproj`，选择 `LuckyStar` scheme。
2. 在两个 target 的 *Signing & Capabilities* 里选择你的开发团队；如果 `com.luckystar.fitness` 已被占用，改成你自己的 Bundle ID（手表的 ID 必须以 iPhone 的 ID 为前缀）。
3. 运行到真机 iPhone，手表 App 会随之安装。也可以用 `../Watch/scripts/ls-deploy.sh <团队ID>` 一键编译、安装、启动两端。
4. 没有手表时，可在 iPhone App 右上角菜单选「生成演示数据」。

## 接入手表数据

看 [../Watch/docs/watch-api/README.md](../Watch/docs/watch-api/README.md)：消息格式、必须实现的回调、样例数据。关键参考代码：

- 接收与分发：`LuckyStarPhone/SessionLibrary.swift` 的 `WatchConnector`
- 边收边分析：`LuckyStarPhone/LiveSession.swift`
- 唤起手表训练：`LuckyStarPhone/HealthService.swift` 的 `startOnWatch`
- 三维轨迹绘制与回放：`LuckyStarPhone/TrajectoryView.swift`

## 社区服务器（本机 Mac）

社区功能（账号与基础信息、器械动作与重量、标准动作、好友、朋友圈）的数据保存在你 Mac 上的服务器里。只用 Python 标准库 + SQLite，不需要安装依赖。

```bash
scripts/ls-server.sh start     # 后台启动 + 局域网广播（iPhone 自动发现）
scripts/ls-server.sh status    # 状态、iPhone 可用的地址、数据大小
scripts/ls-server.sh log       # 实时日志
scripts/ls-server.sh backup    # 备份到 server/backups/
scripts/ls-server.sh stop
python3 server/selftest.py     # 接口自检（临时实例，不碰正式数据）
```

- 数据：`server/data/luckystar.db`（SQLite）和 `server/data/media/`（朋友圈图片）。浏览器打开 `http://<Mac 地址>:8787/` 可以看服务器统计。
- iPhone App 有四个标签页：训练 / 动作库 / 朋友圈 / 我的。第一次在「我的」里点自动发现的 Mac（或手动输入地址）→ 创建账号。
- 动作库：从 28 个内置器械动作里挑选或自定义，记录 重量 kg × 次数 × 组数，自动统计最佳重量和重量变化。
- 标准动作：在训练记录里打开某一次动作 → 右上角「设为标准动作」，保存三维轨迹和行程、峰速、爆发等指标，可关联到器械动作并分享。
- 朋友圈：文字 + 最多 9 张图 + 训练摘要 / 标准动作；用好友码互加好友，只有好友能看到彼此的动态，可以点赞、评论。
- 网络要求：iPhone 和 Mac 要在同一个局域网（同一个 Wi‑Fi，或 Mac 连 iPhone 的个人热点）。开启了“客户端隔离”的公司 / 公共 Wi‑Fi 会连不上。离开局域网后要远程访问，可以再加 Tailscale 之类的组网工具。
- 原型阶段的简化：没有密码（登录凭证保存在 iPhone 钥匙串）；输入好友码即互为好友，不需要对方确认；HTTP 只在局域网内放开，未加密。
- 接口文档：[docs/server-api.md](docs/server-api.md)
