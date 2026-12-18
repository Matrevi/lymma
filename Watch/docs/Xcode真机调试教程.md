# Xcode 真机调试教程（零基础版）

目标：把 LuckyStar 装到你的 iPhone 和 Apple Watch 上，在手表上看到传感器数据，并在 Mac 上拿到分析报告。

整个过程分两部分：

- **第一次**：全程用 Xcode 的图形界面点几下。Xcode 会自动帮你处理证书、准备设备，最省心。
- **以后每次**：直接用 `Watch/scripts/` 里的脚本，一条命令完成（下文的 `scripts/…` 命令都在 `Watch` 文件夹里运行）。

第一次大约需要 **30~60 分钟**，大部分时间在等 Xcode 准备设备。请提前准备：

- iPhone 和 Apple Watch 都**充好电**，并且已经配对
- 一根能**传数据**的 iPhone 数据线（有些充电线不能传数据）
- Mac、iPhone、手表连**同一个 Wi‑Fi**
- 一个 Apple ID（普通账号就行，不用付费）

---

## 第 0 步：认识 Xcode 窗口（2 分钟）

在 Finder 里打开 `Moblie` 文件夹，**双击 `LuckyStar.xcodeproj`**，Xcode 就会打开工程（它包含手机 App，并会一起编译、安装 `Watch` 文件夹里的手表 App）。窗口大致是这样：

```
┌────────────────────────────────────────────────────────────────────┐
│ ▶ ■   [LuckyStar ›] [iPhone 名称 ›]            顶部工具栏            │  ← ①运行/停止  ②Scheme  ③运行到哪台设备
├──────────────┬─────────────────────────────────────┬───────────────┤
│ 左侧导航栏     │            中间编辑区                 │  右侧检查器     │
│ 📘 LuckyStar  │   （点不同文件，这里显示不同内容）        │  （一般用不到）  │
│  📁 LuckyStar │                                     │               │
│     Phone    │                                     │               │
│  📁 LuckyStar │                                     │               │
│     Watch    │                                     │               │
│  📦 MotionKit │                                     │               │
├──────────────┴─────────────────────────────────────┴───────────────┤
│ 底部调试区（控制台日志在这里）                         🔍 过滤框        │
└────────────────────────────────────────────────────────────────────┘
```

要记住的 4 个地方：

| 位置 | 作用 |
|---|---|
| 左上角 **▶** 按钮（快捷键 `⌘R`） | 编译并安装到设备、启动 App |
| 左上角 **■** 按钮（`⌘.`） | 停止运行 |
| 顶部中间的 **Scheme**（例如 `LuckyStar`） | 选择运行哪个 App：`LuckyStar` 是 iPhone 端，`LuckyStarWatch` 是手表端 |
| Scheme 右边的**设备名** | 选择运行到哪台设备 |

> 第一次打开时，左下角或顶部可能显示 “Resolving Package Graph” / “Fetching…”。这是在加载项目里的 MotionKit 包，等它消失再继续。

> **找不到 “Window → Devices and Simulators”？** Xcode 27 把它移到了 **Product → Destination → Manage Devices…**（教程后面统称“设备窗口”）。其他打开方式：
> 1. 快捷键 **`⇧⌘2`**（Shift + Command + 2）
> 2. 顶部的设备选择器（Scheme 右边显示设备名的地方）→ 点开 → 最下面的 **Manage Devices…**
> 3. 菜单栏 **Help（帮助）** → 搜索框输入 `Devices`，系统会把对应的菜单项高亮指出来

---

## 第 1 步：在 Xcode 里登录 Apple ID（3 分钟）

1. 屏幕左上角菜单栏点 **Xcode → Settings…**（设置），快捷键 `⌘,`
2. 选择顶部的 **Accounts** 标签（新版本可能叫 **Apple Accounts**）
3. 点左下角 **+** → 选 **Apple ID** → **Continue**
4. 输入 Apple ID 和密码，完成双重认证
5. 登录后，右侧会出现一个团队，名字类似 **“你的名字 (Personal Team)”**，说明登录成功
6. 关掉设置窗口

> 免费账号（Personal Team）完全可以真机调试，只有两个限制：装上的 App **7 天后过期**，需要重新 ▶ 安装一次；每台设备最多同时装 3 个自己开发的 App。

---

## 第 2 步：给两个 App 选择签名团队（3 分钟）

签名就是告诉苹果“这个 App 是谁做的”，没有签名就装不到真机上。

1. 在**左侧导航栏最上面**，点蓝色图标的 **LuckyStar**（工程本身，不是文件夹）
2. 中间区域左边会出现一列：**PROJECT** 下面是 LuckyStar；**TARGETS** 下面是 `LuckyStar` 和 `LuckyStarWatch`
3. 在 TARGETS 里点 **LuckyStar**
4. 中间顶部点 **Signing & Capabilities** 标签
5. 勾选 **Automatically manage signing**（自动管理签名）
6. **Team** 下拉框选择 **你的名字 (Personal Team)**
7. 在 TARGETS 里点 **LuckyStarWatch**，重复第 4~6 步

选完团队后，看 Team 下面的提示：

- ✅ **没有红字**，或者显示 Signing Certificate: Apple Development：成功
- ⏳ 红字是 **“Your team has no devices from which to generate a provisioning profile”** 或 **“No profiles for 'com.luckystar.fitness' were found”**：**这是正常的，不用管**。原因是还没有连接过任何设备，Xcode 不知道要把 App 装到哪台机器上。继续做第 3 步，iPhone 连上并被选为运行设备后，回到这里点 **Try Again**，红字就会消失
- ❌ 出现红字 **“Failed to register bundle identifier”** 或 **“…is not available”**：说明 `com.luckystar.fitness` 这个 ID 已经被别人注册了。处理方法见下面的「改 Bundle ID」。

### 改 Bundle ID（只在报错时做）

在 Mac 的“终端”里，进入项目文件夹后运行下面这条命令（把 `zhangsan` 换成你自己的英文名或拼音，只能用字母、数字和点）：

```bash
scripts/ls-deploy.sh --bundle com.zhangsan.luckystar --rename-only
```

它会一次性改好 iPhone 和手表的 ID，以及两者之间的关联。看到 “只修改了 Bundle ID” 就成功了。回到 Xcode：如果弹窗问文件已改变，选 **Read From Disk** / 重新读取。然后再看第 2 步的红字是否消失。

> 不熟悉终端：按 `⌘空格` 搜索 “终端” 并打开，输入 `cd ` （cd 后面有个空格），把 LuckyStar 文件夹从 Finder 拖进终端窗口，按回车，就进入项目文件夹了。

---

## 第 3 步：iPhone 打开开发者模式（5 分钟）

iOS 默认**不显示**这个开关，需要先让 iPhone 连一次 Xcode。

1. 用数据线把 **iPhone 连到 Mac**
2. iPhone 解锁，弹出 **“要信任此电脑吗？”** → 点 **信任** → 输入锁屏密码
3. 回到 Xcode，菜单 **Product → Destination → Manage Devices…**（旧版叫 Window → Devices and Simulators，快捷键 `⇧⌘2`），左侧应该能看到你的 iPhone
4. 拿起 iPhone：**设置 → 隐私与安全性 → 拉到最底部 → 开发者模式** → 打开
5. iPhone 提示需要重启 → 点 **重新启动**
6. 重启后解锁，会再弹一次确认 → 点 **打开**，输入密码

> 如果“隐私与安全性”最底部找不到“开发者模式”：保持数据线连接，在 Xcode 顶部的设备菜单里选中这台 iPhone，等几秒再去找。

---

## 第 4 步：开启无线调试（2 分钟）

1. Xcode 的设备窗口（Product → Destination → Manage Devices…）里，左侧点你的 iPhone
2. 右侧勾选 **Connect via network**（通过网络连接）
3. 等 iPhone 名字旁边出现一个 **🌐 地球图标**，说明无线连接已经建立
4. 现在可以**拔掉数据线**。以后只要 Mac 和 iPhone 在同一个 Wi‑Fi、iPhone 是解锁的，就能无线调试

> 新版 Xcode 可能没有这个勾选框，因为配对后默认就支持无线连接。拔线后设备列表里仍然能看到 iPhone 就可以。

---

## 第 5 步：让 Xcode 准备设备（10~30 分钟，主要是等）

第一次连接时，Xcode 要往 iPhone 和手表里拷贝调试组件，这一步比较慢。

1. Xcode 顶部的**设备选择器**（Scheme 右边）→ 点开，选你的 **iPhone**
2. 如果看到 **“Preparing iPhone for development”** / **“Copying shared cache symbols”** 之类的进度：**等它跑完**，期间保持 iPhone 解锁、不要断开
3. 戴上 Apple Watch 并**解锁**，靠近 iPhone，蓝牙和 Wi‑Fi 都打开
4. 在设备窗口里，iPhone 下面会出现 **Apple Watch**（第一次可能要 1~5 分钟）
5. 手表上如果弹出 **“信任这台电脑？”**，点 **信任**
6. 手表也会进行 **Preparing…**，同样耐心等待（手表比较慢，10~20 分钟都正常）

### 手表打开开发者模式

手表连过 Xcode 之后，开关才会出现：

1. 手表上打开 **设置 → 隐私与安全性 → 开发者模式** → 打开
2. 手表重启，重启后再确认一次 **打开**

> 一直看不到手表时，按顺序试：解锁手表 → 手表重启 → iPhone 重启 → Xcode 退出重开。手表的连接经常要多等几分钟。

---

## 第 6 步：第一次运行（5 分钟）

**先装 iPhone 端：**

1. 顶部 **Scheme** 选 **LuckyStar**，设备选**你的 iPhone**
2. 点 **▶**（或 `⌘R`）
3. 第一次会在 iPhone 上报 **“不受信任的开发者”**，打不开。iPhone 上进入：
   **设置 → 通用 → VPN与设备管理 → 开发者 App 下面你的 Apple ID → 信任**
4. 回到 Xcode 再点一次 **▶**，iPhone 上会打开 LuckyStar
5. 弹出“健康”权限 → 全部打开 → 允许

**再装手表端：**

1. 顶部 **Scheme** 切换到 **LuckyStarWatch**
2. 设备选**你的 Apple Watch**（在设备菜单里通常显示为 “xxx 的 Apple Watch via xxx 的 iPhone”）
3. 点 **▶**，第一次可能要等几分钟
4. 手表上自动打开 LuckyStar；弹出权限申请时全部允许

---

## 第 7 步：看传感器数据（马上就能用）

1. 手表 App 首页点 **传感器自检**
2. 手表上能看到：采样率、姿态（横滚 / 俯仰 / 偏航）、陀螺仪、加速度、前臂抬角、腕部旋转、步数和今日公里数，下面还有逐项检查（✅ / ❌）
3. 转转手腕、抬抬手臂，数字会跟着变化
4. **在 Xcode 里看日志**：菜单 **View → Debug Area → Activate Console**（`⇧⌘C`），底部出现控制台。在控制台右下角的**过滤框**输入 `LS`，就只显示本项目的日志
5. **在 iPhone 上看**：打开 LuckyStar → **实时监测（真机调试）**，手表的数据会实时同步过来并画成曲线（iPhone App 要停留在这一页）

## 第 8 步：完整测一次训练（3 分钟）

1. 手表 **传感器自检** 页底部点 **开始测试训练**
2. 做 5~10 次哑铃弯举或推举（空手模拟也可以），动作幅度大一些
3. 停下休息 5 秒，再做一组（用来测试自动分组）
4. 训练中手表默认显示数据页。手指**从屏幕左边往右划**，切到控制页 → 点 **结束**
5. 稍等几秒，iPhone 的 LuckyStar 首页会出现这次训练。点进去可以看到：组和次数、行程、峰值速度、爆发评分、波形；点任意一次动作还能看 3D 手部轨迹

## 第 9 步：在 Mac 上拿到完整报告

在终端（项目文件夹里）运行：

```bash
scripts/ls-pull.sh
```

完成后打开 `captures/pull-日期时间/analysis/` 里的文件夹：

- `report.txt`：文字报告（数据质量、陀螺仪、姿态、手腕角度、步数和公里、每次动作的行程和爆发数据）
- `report.html`：双击用浏览器打开，可以看到还原的动作波形和手部轨迹图
- `trajectory.html`：**动态轨迹回放**，按真实时间播放每次动作的三维手部轨迹（按速度着色）、手表姿态模型和波形时间轴；可拖动旋转、点任意一次跳转，还能「录制本组视频」导出 MP4/WebM
- `samples.csv`：每一帧的原始数据，可以用 Excel 或 Numbers 打开

---

## 以后每次调试：3 条命令

设备都设置好以后，就不用再点 Xcode 了：

```bash
scripts/ls-doctor.sh
```

```bash
scripts/ls-deploy.sh
```

```bash
scripts/ls-console.sh watch
```

1. `ls-doctor.sh` 检查一切是否正常，有问题会告诉你怎么修
2. `ls-deploy.sh` 编译并安装到 iPhone 和手表，然后启动 App
3. `ls-console.sh watch` 在终端实时显示手表日志，按 `Ctrl + C` 结束，日志会自动保存成 CSV

---

## 常见问题速查

| 你看到的提示 | 原因 | 怎么办 |
|---|---|---|
| Signing for "LuckyStar" requires a development team | 没选团队 | 回到第 2 步，两个 target 都要选 |
| Your team has no devices from which to generate a provisioning profile / No profiles for '…' were found | 还没连过设备 | 用数据线连 iPhone → 信任 → 顶部设备菜单选中它 → Signing 页点 **Try Again**（免费账号不能在网页上手动添加设备，只能这样连） |
| Failed to register bundle identifier / is not available | ID 被别人用了 | 第 2 步的「改 Bundle ID」 |
| Developer Mode disabled | 开发者模式没开 | 第 3 步（iPhone）/ 第 5 步（手表） |
| Untrusted Developer / 不受信任的开发者 | 第一次安装 | iPhone：设置 → 通用 → VPN与设备管理 → 信任 |
| iPhone is busy: Preparing… / Copying shared cache | 第一次准备设备 | 等待，保持设备解锁，不要拔线 |
| Device is locked | 设备锁屏了 | 解锁 iPhone 或手表 |
| Waiting to reconnect to Apple Watch / 手表一直连不上 | 手表连接不稳定 | 解锁手表、靠近 iPhone、开关一次手表 Wi‑Fi；还不行就重启手表，再重启 Xcode |
| 设备窗口（Xcode 27 叫 **Device Hub**）里只有 iPhone，没有手表 | ① 手表没配对到这台 iPhone；② 网络开了“设备隔离”（公司/公共 Wi‑Fi 常见）；③ 用的是**这台 iPhone 自己开的热点** | ① iPhone「Watch」App 里确认已配对；② 换家用 Wi‑Fi 或**另一台手机**的热点，三台设备连同一个网络，iPhone 蓝牙打开；③ Device Hub 里右键 iPhone → Unpair，重插数据线重新信任。不需要登录同一个 iCloud |
| 手表「隐私与安全性」里找不到开发者模式 | 手表还没被 Xcode 发现过 | 先解决上一行，手表出现在 Device Hub 后开关就会出现 |
| 手表 App 安装失败，提示描述文件不含该设备 | 手表没登记到团队 | 运行 `scripts/ls-deploy.sh`，脚本会先以手表为目标编译一次，自动登记 |
| 手表 App 一打开就闪退 | 看具体原因：运行 `scripts/ls-console.sh watch`，找 `Terminating app due to uncaught exception` 那一行（曾遇到：健康权限说明文字太短，HealthKit 判定为无效值） | 把那一行发给我；崩溃报告也可以拉回 Mac：`xcrun devicectl device copy from --device <手表> --domain-type systemCrashLogs --source / --destination captures/crash` |
| No such module 'MotionKit' | 包还没加载完 | 等左下角加载完成；或者菜单 File → Packages → Reset Package Caches |
| 签名报错里提到 HealthKit | 账号类型不支持该能力 | 把报错原文发给我，我改成不依赖 HealthKit 的调试版 |
| 7 天后 App 打不开 | 免费账号的签名到期 | 再按一次 ▶，或运行 `scripts/ls-deploy.sh` |
| 手表「传感器自检」采样率是 0 | 运动权限被拒绝 | 手表：设置 → 隐私与安全性 → 运动与健身 → 打开 LuckyStar |
| iPhone「实时监测」一直显示“未收到数据” | 手机端 App 不在前台，或手表关了推送 | iPhone 保持在这一页；手表首页打开「实时推送到 iPhone」 |

卡住时，把 Xcode 里的**红色报错原文**，或者 `scripts/ls-doctor.sh` 的输出复制发给我，我帮你看。
