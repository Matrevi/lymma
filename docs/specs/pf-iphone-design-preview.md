# Lymma · iPhone 界面评审稿

涉及范围 `repo`

## 需求与边界

[离线评审页](../../assets/previews/lymma-iphone/index.html)用于核对五个入口和关键转场。[首页效果图](../../assets/previews/lymma-iphone/lymma-home-stage-design.png)先由 ImageGen 同时生成浅深色。实际布局以 SwiftUI 模拟器截图为准，使用隔离日记、合成数值和虚构人物。见[生成提示词](../../assets/previews/lymma-iphone/prompts.md)、[摄影来源](../../assets/previews/lymma-iphone/photography.md)与[当前规格](pf-multisport-home.md)。

[Liquid Glass 评审](pf-iphone-liquid-glass.md)使用[首页与运动对照稿](../../assets/previews/lymma-iphone/lymma-glass-design.png)。离线评审页前两行展示五个入口，先浅后深，其余截图按训练、饮食、社群、我的和设置分组。训练展示有氧筛选、计划车末行、计次与核对。后续可对照帖子详情、关注列表与约跑、圈子目录与圈内分享、[徽章库和单枚大图](pf-profile-showcase.md)。社群见[三分区规格](pf-community-feed.md#关注推荐与圈子)及[效果图](../../assets/previews/lymma-iphone/lymma-community-circles-design.png)。统一使用同一款模拟器的运行截图。

[首期成就资源](../../assets/badges/achievements/README.md)随主线同步。核对 13 张单枚图和总览图与主线的内容一致，说明文档使用原图链接。首期图鉴已接入[角色徽章](pf-profile-showcase.md)，[浅深色构图](../../assets/previews/lymma-iphone/lymma-achievements-design.png)用于对照原图、灰度与解锁条件。

[饮食浅深色概念稿](../../assets/previews/lymma-iphone/lymma-nutrition-design.png)展示「首页、运动、饮食、社群、我的」五项底栏。记餐、分时推荐与排餐的分工见[饮食设计规格](pf-nutrition-design.md)。评审页将概念稿和模拟器界面分开，实际饮食页省略重复页名，并附文字与附图、饮水计划、核对、菜谱、排餐和采购截图。

[设置概念稿](../../assets/previews/lymma-iphone/lymma-settings-design.png)展示三组七个入口与外观选择器。[设置区](../../assets/previews/lymma-iphone/index.html#settings)按总览、外观、通用、训练、饮食、社群、隐私与关于排列，每个页面各含浅深色实测截图，详见[分级设置](pf-settings.md)。

## 行为与异常

界面顶部以[最新首行对照稿](../../assets/previews/lymma-iphone/lymma-first-row-design.png)和[首屏与返回规则](pf-iphone-liquid-glass.md#首屏与返回)为准。早期概念稿保留作对照。一级页省去与底栏重复的页名，首页保留标志。二级页标题与返回键同排。

| 入口 | 复核重点 |
| --- | --- |
| 首页 | 页头显示组合标、日期和星期。通栏窗口随屏幕高度伸展，显示[墨驰的小屋](pf-mochi-room.md)。触摸背景不改变取景。点家具切换活动，从墨驰身上横拖转身，轻点回正和问候。小屋分组展示伸展、电脑前的背向坐姿、跳绳、哑铃和望窗。形象选择只在「我的」。消耗刻度、天气、今日训练、七天记录与饮水提示集中在下方的面板内。面板内仅训练入口响应点按。 |
| 运动 | 先看[日历与趋势](pf-sport-calendar.md)，对照[四屏稿](../../assets/previews/lymma-iphone/lymma-sport-calendar-design.png)检查年月切换、排课和趋势读数。动作库保留多运动图片、筛选与计划车。 |
| 相机与手记 | 选择具体项目后，标题与画面一致。高抬腿演示多人暂停和恢复，单臂划船验证切换动作。手记预览核对次数，不写入日记。支持保存的原有项目单独验证重试与数据恢复。 |
| 饮食 | 今日摄入、目标和三项营养素共用一块内容区。核对饮水计划、文字与选图共用的记录入口。区别已记餐食与晚餐推荐，验证排餐和采购清单。 |
| 社群 | 推荐初始选中。可切换关注或圈子，进入运动员和运动项目圈。点帖核对照片、全文与关注状态。详情底部共用一条玻璃操作栏。取消发布不改变列表。 |
| 我的 | 右上角设置。昵称下左侧显示墨驰正面，点开后首位头像带绿勾，另有 12 个头像可预览。右侧叠放最多三枚已获得徽章，默认星级最高的居中。图鉴和[我的空间](../../assets/previews/lymma-iphone/lymma-profile-space-design.png)的「展示」可改为自选并排序。点头像查看全屏大图，可拍照、从相册选择或保存。个人空间可换封面、写签名。点进图鉴再点单枚查看，关闭后回到原位置。[年度点阵](../../assets/previews/lymma-iphone/lymma-training-year-design.png)显示自律天数和本机日记的相对训练量。昵称和装扮只影响本次会话。 |

底栏使用系统 TabView，各入口独立维护导航。玻璃只用于导航和操作，正文使用实底。旧系统和降低透明度时保留按钮功能。辅助大字允许卡片增高。首页角色可用读屏旋转与回正，「我的」形象窗口朗读标题与角色名，天气没有按钮或滑杆。照片与文字分开排版。

## 验收条件

小屋评审增加同一机位的日照时序对照和从垫子走到床边的往返演示。注明模拟时区与日期，区分渲染采样与直接录屏，核对窗口内太阳和抬脚姿势。

小屋组展示登录后的完整房间，检查左后床铺、左前电脑与右侧健身区的相对位置。按时段重拍各张运行截图，在评审页提供本地行走录像入口。登录态按[本机登录](pf-phone-login-session.md)验收。

- 所有评审图可离线读取，支持放大、前后切换与关闭。分开标明效果图和真实界面。
- 对照浅深色、系统大字、五个入口和相机状态。不同场景展示不同运动。训练照片不进入首页，示意数据不计入真实训练结果。
- 不提交个人照片、设备信息、日记文件或签名材料。

## 执行记录

### 2026-12-19 · 日照和跨区域行走

集成 V3 后从[专项测试](pf-mochi-room.md#执行记录)用 xcrun xcresulttool export attachments 更新 7 张 1206 × 2622 的 iPhone 17 模拟器首页截图。小屋调试日期统一为 2026 年 3 月 20 日，时区 Asia/Shanghai。用 SwiftUI ImageRenderer 取同一机位的[日照推演](../../assets/previews/lymma-iphone/lymma-mochi-room-daylight.mp4)与[步态采样](../../assets/previews/lymma-iphone/lymma-mochi-room-steps.mp4)，前者压缩晨昏与白天，后者逐帧推进实际运动时钟。用 xcrun simctl io recordVideo 录制[夜间操作](../../assets/previews/lymma-iphone/lymma-mochi-room-walk.mp4)，裁到房间区域。

ffprobe 核对两段采样均为 720 × 720、24 fps，分别 144 帧与 219 帧。夜间实录为 760 × 816、30 fps，共 585 帧，19.5 秒。抽查开头、结尾及途中的遮挡和动作，均无系统桌面。HTMLParser 检查评审页的 93 个图像元素和 107 处本地引用，文件均存在。上述视频仅展示运动和构图，不能用于判断真机帧率。

### 2026-12-19 · 同一小屋内的活动与遮挡（上版）

按[手机专项测试](pf-mochi-room.md#执行记录)用 iPhone 17 模拟器重拍 7 幅 1206 × 2622 首页图，覆盖床铺、垫上待机、伸展、电脑桌、哑铃、望窗和跳绳。以 `xcrun simctl io` 录下夜间活动，在本地裁切小屋区域，当时的实录为 18.9 秒，后续已由新版覆盖。用 `ffprobe` 验证 760 × 816、30 fps，共 567 帧。检查评审页的 93 个图像元素和 105 处本地引用，资源均存在。上述图像与视频来自模拟器，真机验收范围见小屋记录。

### 2026-12-19 · 固定小屋与电竞房（上一版）

用 iPhone 17 模拟器的隔离日记更新七幅小屋截图，新增跳绳，娱乐改为电竞房。静态解析评审页，93 个 img 元素和 104 个本地资源引用均能找到文件。转身、背景横拖与活动切换的实测结果见[小屋记录](pf-mochi-room.md)。

### 2026-12-19 · 墨驰小屋初版

保留原有概念图和旧版归档。浅深色首页改用[垫上](../../assets/previews/lymma-iphone/lymma-mochi-room-mat.jpg)与[熟睡](../../assets/previews/lymma-iphone/lymma-mochi-room-sleep.jpg)，[小屋分组](../../assets/previews/lymma-iphone/index.html#mochi-room)补齐伸展、掌机、哑铃和望窗。iPhone 17 模拟器截图为 1206 × 2622 像素。静态解析检查 91 张运行截图的替代文本、说明和源文件，以及 12 个本地链接，均可解析。详细验证见[小屋规格](pf-mochi-room.md#执行记录)。

### 五栏与饮食复核

2026-12-19，iPhone 17e 模拟器。五个主页按实际底栏顺序展示，首屏使用隔离日记和合成场景。更新检查点涵盖[饮食主页](../../assets/previews/lymma-iphone/index.html#nutrition)、[核对、菜谱、排餐和采购](../../assets/previews/lymma-iphone/index.html#meals)、[圈子](../../assets/previews/lymma-iphone/index.html#circles)与[设置](../../assets/previews/lymma-iphone/index.html#settings)。

- 用 `xcodebuild test-without-building` 采集实际界面。浅色 10 项界面测试和深色 8 项界面测试通过。只替换受影响的实测截图，旧版 ImageGen 设计稿保留作对照。
- 通过 WebKit 在 1100、390 和 320 pt 宽度离线加载，确认每行分别为 5、2 和 1 张主页图。58 张运行截图均可放大、前进、后退和关闭。逐一核对截图尺寸 1170 × 2532 px、替代文本及另 7 个本地链接。
- 数字在辅助字号下的单独复测见[饮食规格](pf-nutrition-design.md#第二阶段原生实现)。模拟器截图只核对 UI，未用真实相册或个人日记。

### 关注、推荐与圈子复核

2026-12-19，通过 `xcrun xcresulttool export attachments` 从 iPhone 17e（iOS 27.3）的隔离测试导出 18 张浅深色截图。更新推荐、关注、三篇详情、设置总览与社群设置，增加[圈子目录](../../assets/previews/lymma-iphone/index.html#circles)和[短跑圈](../../assets/previews/lymma-iphone/lymma-circle-feed-dark.png)。WebKit 逐一核对 44 张实测图的加载、打开、前后切换与关闭。全部为 1170 × 2532，七个参考链接也能离线打开。ImageGen 概念稿与实测截图单独展示。交互结果见[三分区验证](pf-community-feed.md#三分区验证)。

### 首页与操作层复核

2026-12-18，原静态分镜由[多运动首页](pf-multisport-home.md#执行记录)的浅深色概念稿和隔离模拟器截图替代。图集来源与项目边界已同步到素材说明。

### Liquid Glass 复核

iPhone 17e（iOS 27.3）实际截图共 12 张，四入口浅深色各一组，另含筛选、加车、计次、核对。使用 WebKit 加载本地评审页，逐张确认图像宽度、放大、下一张、上一张和关闭，全部通过。原生控件、深色照片与辅助大字的复验见[操作层执行记录](pf-iphone-liquid-glass.md#执行记录)。

### 社群训练分享复核

2026-12-19，更新社群两张截图，增加[浅色详情](../../assets/previews/lymma-iphone/lymma-post.png)、[深色详情](../../assets/previews/lymma-iphone/lymma-post-dark.png)、原发现分区与[晨跑分享](../../assets/previews/lymma-iphone/lymma-post-run.png)。这六张来自 iPhone 17e（iOS 27.3）模拟器的 XCTest 附件。WebKit 离线核对 16 张图片、放大、前后切换与关闭均通过。社群详细结果见[首版执行记录](pf-community-feed.md#执行记录)。

### 好友与社区复核

2026-12-19，替换原分区截图。iPhone 17e（iOS 27.3）模拟器采集了社区、好友、窗边训练、江边晨跑、好友约跑五个画面的浅深色版本。将[好友](../../assets/previews/lymma-iphone/lymma-friends.png)与[社区](../../assets/previews/lymma-iphone/lymma-community.png)并排核对，标题位置和首图起点一致。深色的[好友动态](../../assets/previews/lymma-iphone/lymma-friends-dark.png)与[约跑详情](../../assets/previews/lymma-iphone/lymma-friends-story-dark.png)保留照片原色。WebKit 离线逐张验证 20 个入口，加载、放大、上一张、下一张与关闭均通过。

### 我的与徽章库复核

2026-12-19，以[四屏效果图](../../assets/previews/lymma-iphone/lymma-profile-design.png)为参照，更新 iPhone 17e（iOS 27.3）模拟器的[浅色个人页](../../assets/previews/lymma-iphone/lymma-profile.png)与[深色个人页](../../assets/previews/lymma-iphone/lymma-profile-dark.png)。补充徽章库和单枚大图的浅深色截图，来源为 `FrontendTests.testProfileShowcase` 的 XCTest 附件。WebKit 离线加载全部 24 张截图，逐张核对放大、前后切换和关闭均通过。详细范围见[我的形象与徽章库](pf-profile-showcase.md)。

### 设置复核

2026-12-19，使用 iPhone 17e（iOS 27.3）的 XCTest 截图，增加[设置总览](../../assets/previews/lymma-iphone/lymma-settings.png)、[外观选择](../../assets/previews/lymma-iphone/lymma-appearance.png)及另外六个分类的浅深色版本。WebKit 离线打开全部 40 张截图，核对放大、前后切换和关闭。与 ImageGen 对照稿分开呈现。布局与跨页操作见[设置验证](pf-settings.md#可复核检查)。

### 首行布局复核

2026-12-19，在 iPhone 17e（iOS 27.3，系统默认字号）以 `xcrun xcresulttool export attachments` 导出 XCTest 附件。[离线评审页](../../assets/previews/lymma-iphone/index.html)替换了 26 张运行截图，包含运动、社区、好友、我的、设置八页的两种外观，另有有氧筛选与计划车末行。首页标志和日期保持原样。WebKit 验证 40 张截图全部可打开、切换与关闭。

对照 `ae0f55b`，在同一分辨率的截图中匹配未改动的缩略图、封面、头像或首组图标，按这台模拟器的 3 倍比例换算。浅色与深色测得的位移一致。下表仅记录此设备上的布局变化，非固定间距或点击范围。

| 观察位置 | 上移 |
| --- | ---: |
| [运动首项](../../assets/previews/lymma-iphone/lymma-library.png) | 54 pt |
| [社区](../../assets/previews/lymma-iphone/lymma-community-dark.png)与[好友](../../assets/previews/lymma-iphone/lymma-friends.png)首张照片 | 35 pt |
| [我的头像](../../assets/previews/lymma-iphone/lymma-profile.png) | 54 pt |
| [设置首组](../../assets/previews/lymma-iphone/lymma-settings-dark.png) | 44 pt |

### 品牌与仓库首页

2026-12-19，接入[小马图标与组合标](pf-iphone-brand.md)后，在 iPhone 17e 模拟器重新采集五个主页和关于页，浅深各一套。原始 PNG 同时用于[离线图集](../../assets/previews/lymma-iphone/index.html)和[仓库首页排版](../../assets/previews/lymma-iphone/showcase.html)。图集保留 58 张运行截图，采集和检查方法见[仓库首页规格](lymma-readme.md#执行记录)。

### 2026-12-19 · 形象窗口与指标面板

先输出[浅深色概念稿](../../assets/previews/lymma-iphone/lymma-home-stage-design.png)，再采集 [SwiftUI 浅色](../../assets/previews/lymma-iphone/lymma-home-light.png)和[深色](../../assets/previews/lymma-iphone/lymma-home-dark.png)实图。将加高的角色预留区、并列的消耗与天气、计划、周进度逐项与[首页规格](pf-home-overview.md)对照。饮水和关注入口以运行图为准，瞬时效果见[模拟器操作实录](../../assets/media/lymma-iphone-interactions.mp4)。增加[饮水计划浅色](../../assets/previews/lymma-iphone/lymma-water-schedule.png)和[深色](../../assets/previews/lymma-iphone/lymma-water-schedule-dark.png)后，图集共 60 张实际运行截图。WebKit 在 1100、390、320 三种宽度下逐张验证图片加载、放大、前后切换和关闭，并核对 7 个本地链接。

### 2026-12-19 · 墨驰与个人空间

使用 `xcrun xcresulttool export attachments` 导出首页正面、侧面与背面、头像、空间、图鉴、自选与解锁条件。iPhone 17e 的主页与图鉴使用隔离日记，iPhone SE 的[年度点阵浅色](../../assets/previews/lymma-iphone/lymma-year.png)与[深色](../../assets/previews/lymma-iphone/lymma-year-dark.png)用临时副本传入 86 天合成记录。个人头像和封面为内置素材。用 WebKit 更新 `showcase.html` 横版与窄版浅深图。在 320、390、1100 pt 宽度核对 76 张图片可开关、前后切换和页面无横向溢出。

### 2026-12-19 · 角色选择

使用新版本复拍首页与「我的」，补充[选择形象](../../assets/previews/lymma-iphone/lymma-characters.png)及[候选预览](../../assets/previews/lymma-iphone/lymma-character-preview-dark.png)的两种外观。检查常规屏与小屏候选顺序、色彩、高亮和返回。刷新窄版与桌面五入口概览。用 WebKit 在 320、390、1100 pt 宽度逐个打开全部 80 张截图并切换、关闭，无缺图与横向溢出。

补入[墨驰头像](pf-mochi.md#形象选择)后，使用 iPhone 17e 模拟器复拍四张「选择形象」与「角色预览」浅深色截图。首位墨驰显示绿色勾选，点蓝莓后出现黄色预览圈。WebKit 在 320、390、1100 pt 下重新检查全部 80 张图和放大、切换、关闭操作，均通过。

### 2026-12-19 · 运动日历与趋势

[四屏设计稿](../../assets/previews/lymma-iphone/lymma-sport-calendar-design.png)与[运行图集](../../assets/previews/lymma-iphone/index.html#training)分别展示。iPhone 17e（iOS 27.3，隔离日记）实测截图替换两张运动首屏、有氧筛选和动作库末行，新增浅深色月历、月份选择、编辑、智能排期与两张趋势图。新增和替换的 11 张均为 1170 × 2532 px。图集现在共 87 张。使用 WebKit 以 320、390、1100 pt 三种宽度离线检查，图片、放大、前后切换、关闭和页面宽度通过。数据来源和复测范围见[训练日历规格](pf-sport-calendar.md#执行记录)。
