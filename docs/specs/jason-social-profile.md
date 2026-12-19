# Jason 的社交与个人主页

涉及范围 `apps`、`repo`

## 需求与边界

2026-12-20，用户要求正常的社交、聊天和个人页，提前准备好友、留言、申请、关注、圈内动态、徽章与自律点阵。仅为真机 Debug 的内置 Jason 身份补充资料。沿用[本机训练账号](two-workout-modes.md)、[社群](pf-community-feed.md)、[徽章库](pf-profile-showcase.md)和[云端盘点](atomhouse-app-audit.md)。本次限定例外取代此前要求 Jason 私人社交、徽章和点阵初始均为空的规定。访客、邮箱、显式预览和 Watch 不继承这些预设。

## 行为与异常

- 社交页无独立演示按钮、环境标签、测试跳转或版本提示。即便缓存了配对文件，也不触发调试界面或请求。工程联测保留在隔离测试路径，与本机身份无关。
- 私有 AtomHouse 的 `lymmashowcase.stories` 按单独的内容版本追加 Jason 的合成快照。使用原有作者和头像标识，不创建可登录账号，不发布到正式社区，不向他人发送消息或邀请。先核对工作区、表与访问范围，版本已存在时只读回比对。内容冲突或格式异常时停止，保留原有 33 篇、事件、配对和云函数。
- 手机与数据库共用同一版内容，离线读取随包快照，不将本机个人资料传到服务。缺少有效快照时保留原有页面与日记。聊天红点、已读、同意、拒绝、关注、加入和退出沿用现有交互。本人发出的聊天和发布仍限当前会话。已处理的申请、已读与关注、入圈选择按本机账号保留，避免重进后反复出现。
- 仅在个人主页、空间和图鉴中合并展示徽章。年度点阵统计同一批可见自然日，未来和今天不预填，实测日优先，同一天只算一次。不写训练、健康、饮食、目标、墨驰对话、正式成就或奖励，不改变 Watch 和相机路径。保留原头像、资料、徽章陈列偏好和已确认训练，不清空设备容器。
- 沿用现有 SwiftUI 组件、原生导航与读屏标签，不新增权限。手机代码变更仅原位更新 iPhone，保留用户手测。

## 验收条件

1. 旧配对文件不能引出调试按钮。推荐保留 10 篇，Jason 初始有至少 20 条关注动态、四个运动圈各至少 8 条、至少 3 个已加入，支持正常过滤与查看详情。
2. 至少 8 个好友会话、5 条陌生人留言及对应申请，有已读和未读之分。重复同意只产生一个好友。切换本机账号不串数据。
3. 初始点亮 7 枚徽章，年度和月份点阵一致。空日记仍无运动、健康和奖励记录，实际确认组可正常保存并在重新登录时读回。
4. 独立回读云端快照与本机数据源逐字段一致，原目录与云函数版本不变。对真机做少量定向测试，核对同包的健康详情、签名及安装回执。提交前执行仓库重叠、计划与检查，记录未验收边界。

## 执行记录

- 04:46–04:49（UTC+8），核对主线与 `origin/main` 均为 `86ebca0`。此前 04:33 安装后，`8d59182` 又把缓存文件判断和入口加回社交页，04:36 的覆盖包包含此入口。读取对应规格、账号初始化、聊天、徽章、日历和云端发布实现。用两套 `xcodebuild -showdestinations` 及 `devicectl` 回读 iPhone 17 Pro Max、Apple Watch Series 10 安装信息。保留工程签名与 Watch 方案的两处本机差异。
- 官方 CLI 核对身份与能力，`python3 -B -m tools.atomhouse.showcase verify` 核对现有私有应用、访问权限、表定义、33 篇内容、12 张知识卡、24 道题和函数版本 `22ac1b106dacddbdaf60` 通过。
- 04:49–04:52，先更新相关规格，再将隔离联测移出普通页面。增加 Debug 专用内容、账号偏好与年度点阵显示合并。沿用公开作者头像、详情和四个圈子，关注 9 人可见 32 条，夜跑和骑行各 8 条，球拍与力量各 9 条。原有 10 条推荐顺序不变。好友 8 位、带留言的申请 5 条。7 枚陈列徽章、首次打开之前 32 周内共 121 个点亮日。新增定向回归和私有版本工具，保留日记、成就及相机数据流。
- 04:53，`xcodebuild -scheme lymma -configuration Debug -destination 'platform=iOS,id=<真机>' build` 成功，普通包及嵌入 Watch `codesign --verify --deep --strict` 通过。核对应用标识、Watch 小组件、健康入口、5 段视频、10 张图及两个肌群文件。二进制包含新资料，不含 ShowcaseEntry、ShowcaseScreen、showcase.open、云端演示字样或测试插件。
- `python3 -B -m unittest discover -s tests -p test_repository_showcase.py` 5 项通过。`python3 -B -m tools.atomhouse.phone_catalogue check` 确认私有目标、角色与表，待追加 30 条。显式 `apply` 追加版本 `phone-d43c367572e2909f56d4` 并逐条回读一致。没有重部署函数、写入 events、向任何账号发消息或发送真实邀请。
- 04:53:35，独立执行 `python3 -B -m tools.atomhouse.phone_catalogue verify` 核对 30 条逐项一致。`python3 -B -m tools.atomhouse.showcase verify` 再次通过，原有 33 篇、知识、题库、云函数版本和访问边界不变。手机使用同源离线资料，不宣称实时同步。
- 04:53，在 iPhone 17 Pro Max（iOS 27.3）用 `xcodebuild test -scheme lymma` 定向执行 `builtInAccountKeepsItsLocalJournalAfterSigningInAgain`、`communityStoriesHaveDistinctCoversAndAuthors`、`circlesKeepMembershipAndNewSharesSeparate` 与 `profileDaysOnlyFillPastGapsWithoutChangingMeasuredIntensity`，4 项通过。隔离测试账号验证空训练日记、训练确认和重登、邮箱隔离、社交关系和请求状态保留、日历去重及缺测值。
- 04:54，`make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 返回 ABCEF，`make check BASE=origin/main` 通过 68 项，`git diff --check` 通过。未跑全量 CI、模拟器或界面自动化，未代本人操作训练或发送消息。
- 04:54:12，使用 `xcrun devicectl device install app` 将签名普通包原位安装到同一台 iPhone，不卸载、不清空容器、不代为启动普通包。04:54:18 再次用 `device info apps` 核对版本 0.1（1）和应用标识，安装路径已更新并匹配回执。Watch 无代码变化，回读原安装路径不变。界面最终观感、真机手表联动和拍摄由用户手测。
- 交付使用 `main` 单独暂存本轮 iPhone、工具、测试和文档，排除本机签名和 Watch 方案。执行 `git diff --cached --check` 后提交，快进推送 `origin/main`，经 `git ls-remote` 核对。完成后仅移除本轮临时构建及检查日志。
