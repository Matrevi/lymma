# 原型目录并入 apps/：Watch/ 与 Mobile/ 搬迁

涉及范围 `repo`、`apps`

## 需求与边界

手表 App 已经并入 `apps/watchos`，仓库根目录的 `Watch/` 和 `Mobile/` 只剩两类东西：被 `apps/` 依赖的内容（算法包、协议文档），和已被取代的原型工程。本次把它们全部搬到 `apps/` 下对应的文件夹，仓库根目录不再有 `Watch/`、`Mobile/`，之后可以只删原型、不影响依赖。

不包含：

- 删除任何文件或分支。本次只搬、改路径，不删内容。原型工程仍可单独编译和部署。
- 改动手表端或手机端的功能和界面代码。
- 把 `MotionKit` 移到仓库根目录的 `packages/`（另行讨论，见[合并规格](wf-watch-merge-prototype.md)阶段 5）。
- 删除远程的 `Watch` 分支。

## 行为与异常

### 新位置

| 原位置 | 新位置 | 说明 |
| --- | --- | --- |
| `Watch/Packages/MotionKit` | `apps/watchos/Packages/MotionKit` | 算法包与 `lscli` 工具。手表端、原型和之后的手机端都依赖它 |
| `Watch/docs/watch-api` | `apps/watchos/docs/watch-api` | LiveLink 协议文档与样例 |
| `Watch/` 其余内容（旧手表 App `LymmaWatch/`、`LymmaWatch.xcodeproj`、`Config/`、`scripts/`、`README.md`、本机的 `build/` 与 `captures/`） | `apps/watchos/Prototype/` | 手表原型 |
| `Mobile/`（含 `LymmaPhone/`、`LymmaMobile.xcodeproj`、`Config/`、`server/`、`scripts/`、`docs/`、`README.md`，以及本机的 `server/data/`） | `apps/ios/Prototype/` | 手机原型 |

- `apps/watchos/Packages`、`docs`、`Prototype` 与 `apps/ios/Prototype` 都不在 `apps/lymma.xcodeproj` 的同步目录里，**不会被编进产品 App**。
- 本机忽略的数据（`captures/` 里的真机数据、`build/`、`server/data/`）随目录一起搬，仍被各自的 `.gitignore` 忽略，不进入仓库。`MotionKit` 的 `.build` 缓存里记着旧的绝对路径，搬完后删掉让它重新生成。

### 需要同步修改的引用

- `apps/lymma.xcodeproj` 对 `MotionKit` 的本地包路径。
- 手表原型工程对 `MotionKit` 的路径，手机原型工程对 `LymmaWatch`、`Config`、`MotionKit` 的路径。
- 原型脚本（`ls-deploy.sh`、`ls-doctor.sh`、`ls-pull.sh`、`ls-analyze.sh`、`ls-console.sh`、`_common.sh`）里推算出的工程、`MotionKit`、`captures` 路径。
- 各 README 与协议文档里的相对链接和路径写法。
- `docs/specs/` 里所有指向旧路径的链接与路径文字。

### 异常

- 搬完后仍有指向旧路径的链接（`make check` 的链接检查会报）：视为未完成。
- 原型工程搬完无法编译：视为未完成，要么修路径，要么回退。

## 验收条件

1. 仓库根目录没有 `Watch/`、`Mobile/`；上表所列新位置都存在。
2. `apps/watchos/Packages/MotionKit` 里 `swift test` 全部通过（搬迁前为 25 项）。
3. `apps/lymma.xcodeproj` 的 `lymma-watch`（`generic/platform=watchOS`）与 `lymma`（`generic/platform=iOS`）均 `CODE_SIGNING_ALLOWED=NO` 编译成功，手表单元测试通过。
4. 手表原型工程（`LymmaWatch` 方案）与手机原型工程（`LymmaPhone` 方案）在新位置仍可编译。
5. 原型脚本能算出正确路径：`ls-doctor.sh` 等脚本引用的 `MOBILE`、`LSCLI`、`captures` 指向新位置。
6. `make check` 里文档链接与路径检查没有新增失败（`assets/avatars/README.md` 的既有失败不属于本次）。
7. `git status` 里这些文件显示为重命名，而不是删除加新增；没有文件丢失（搬前搬后跟踪文件数一致）。

## 执行记录

- 2026-12-19，用 `git mv` 语义搬迁（`git status` 显示为重命名，无删除），仓库根目录已没有 `Watch/`、`Mobile/`。搬前跟踪 422 个文件，搬后手表来源 55 个、手机来源 29 个（含手机原型新增的图标资源），文件无丢失。
  - 路径修改：`apps/lymma.xcodeproj`（`MotionKit` 改为 `watchos/Packages/MotionKit`）、手表原型工程（`../Packages/MotionKit`）、手机原型工程（手表源码、配置、`MotionKit` 三处，含包引用名）、原型脚本 `_common.sh`（新增 `KIT` 变量，`MOBILE` 改为 `apps/ios/Prototype`）与 `ls-doctor.sh`、两份原型 README、协议文档与样例说明、真机调试教程、`server-api.md`，以及 `docs/specs/` 里 7 份带子路径的引用。`wf-watch-merge-prototype.md` 与 `watch-launch-animation.md` 等里“未触碰 `Watch/`”这类对历史的描述保持原样。
  - 验证：`MotionKit` `swift test` 25 项通过；`lymma-watch`（`generic/platform=watchOS`）、`lymma`（`generic/platform=iOS`）、手表原型 `LymmaWatch`（`generic/platform=watchOS`）、手机原型 `LymmaPhone`（`generic/platform=iOS`，内嵌手表原型）均 `CODE_SIGNING_ALLOWED=NO` 编译成功；手表单元测试 12 项通过；`ls-doctor.sh` 依赖的 `ROOT`、`KIT`、`MOBILE` 经实际 `source` 验证指向存在的目录；`make check` 中与本次相关的失败为 0，其余失败（`assets/avatars/README.md`、`wf-watch-strength-ui.md` 等指向旧 Legacy 路径的引用）与搬迁前基线逐文件一致。
  - 未验证：用原型脚本实际部署到真机（只验证了路径推算和语法）；`lscli` 重新编译后的运行；`pf-ios-livelink-adoption.md` 草稿在检查里报“请在「涉及范围」填写有效的模块名”，它是未提交的本地草稿，非本次引入，提交前需修正。
  - 遗留：`MotionKit` 与协议文档仍在 `apps/watchos/` 下，是否再移到仓库根目录的 `packages/`、何时删除两个原型，等你确认。
