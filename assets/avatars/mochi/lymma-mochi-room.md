# 墨驰的小屋 · 房间资产交接

[交互规格](../../../docs/specs/pf-mochi-room.md) · [睡眠与热身概念图](../../previews/lymma-iphone/lymma-mochi-room-design.png) · [角色资源](../README.md#主-ip--墨驰)

## 设计与来源

概念稿使用内置 ImageGen，以团队[墨驰正面原画](mochi-front.png)为人物参考。画面左右分别是同一间房的清晨和白天，App 每次只显示一个场景。房间模型按该构图在 Blender 5.2.6 LTS 中单独搭建，木纹、布面、天空、树丛、云朵和灯光均在场景内制作。新版在主机、跑步机和龙门架使用[项目图标](../../lymma-logo-icon-dark.png)。标志使用母版内嵌贴图，按源文件原比例贴在面板上。全部角色单独合成，场景不含相册图像和第三方模型。

概念图生成提示的关键内容如下。

> 两张等宽画面并排，固定正交镜头略向下，拍同一个温暖的迷你健身公寓。保留墨驰的黑色鬃毛、杏色脸、黑色运动服、白色闪电和蹄子。左图清晨熟睡，侧脸靠枕，露出双耳，窗外蓝紫色。右图白天在浅绿色运动垫上拉伸。窗下低床、床头圆灯、右侧哑铃架、壶铃、弹力带、黄毛巾、前景黄色懒人沙发和掌机。原木、象牙白、鼠尾草绿和少量金黄。柔软织物、圆角、接触阴影。画面中不用文字、按钮和手机外框。

## 首页实测图

[小屋全景](frames/mochi-room-overview.png) · [坐姿与键鼠位置](frames/mochi-room-seated.png) · [经过显示器后方](frames/mochi-room-behind-desk.png) · [窗外日照推演](../../previews/lymma-iphone/lymma-mochi-room-daylight.mp4) · [步态采样](../../previews/lymma-iphone/lymma-mochi-room-steps.mp4) · [夜间活动实录](../../previews/lymma-iphone/lymma-mochi-room-walk.mp4)

以下为 iPhone 17 模拟器截图，1206 × 2622 像素。用隔离日记和合成数据运行，通过测试入口登录，指定小屋时段。小屋时钟单独固定为 2026 年 3 月 20 日，时区 Asia/Shanghai。日照推演、步态采样来自 SwiftUI 逐帧渲染，夜间实录来自模拟器录屏。可在[离线评审页](../../previews/lymma-iphone/index.html#mochi-room)放大查看。评审图片留在素材目录，不进入应用包。

| 模拟时段 | 实测截图 | 复核重点 |
| --- | --- | --- |
| 23 时 | [睡眠](../../previews/lymma-iphone/lymma-mochi-room-sleep.jpg) | 头靠枕头，月亮、星星与床头灯，深色外观 |
| 07 时 | [伸展](../../previews/lymma-iphone/lymma-mochi-room-morning.jpg) | 手臂和双耳完整，日光与浅色外观 |
| 10 时 | [垫上](../../previews/lymma-iphone/lymma-mochi-room-mat.jpg) | 站姿占窗口约 41%，脚下有阴影 |
| 12 时 | [电脑前](../../previews/lymma-iphone/lymma-mochi-room-game.jpg) | 同一间小屋内背对镜头坐下，屏幕准星和双风扇主机可见 |
| 18 时 | [哑铃](../../previews/lymma-iphone/lymma-mochi-room-weights.jpg) | 两侧手持器材，背景为晚霞 |
| 19 时 | [望窗](../../previews/lymma-iphone/lymma-mochi-room-window.jpg) | 角色面向窗户，窗外已入夜 |
| 手动 | [跳绳](../../previews/lymma-iphone/lymma-mochi-room-skip.jpg) | 点跑步机旁柜面绳圈，绳索绕过头顶与双脚 |

## 文件与光照

| 文件 | 字节 | 使用方式 |
| --- | ---: | --- |
| [小屋母版](lymma-mochi-room.blend) | 2,727,424 | 时间线 1、2、3 帧对应日光、晚霞、夜色。电脑与训练器材在同一机位下渲染 |
| [日光](../../../apps/ios/Resources/lymma-mochi-room-day.jpg) | 446,803 | 训练区与窗光 |
| [晚霞](../../../apps/ios/Resources/lymma-mochi-room-sunset.jpg) | 427,878 | 暖色斜光 |
| [夜色](../../../apps/ios/Resources/lymma-mochi-room-night.jpg) | 390,922 | 月光与床头灯 |
| [家具深度](../../../apps/ios/Resources/lymma-mochi-room-depth.png) | 80,121 | 三个时段共用，遮挡与点按逐像素读取 |
| [窗外天空](../../../apps/ios/Resources/lymma-mochi-room-sky.png) | 8,443 | 与家具深度同机位，裁切太阳和光晕 |
| [时区代表点](../../../apps/ios/Resources/lymma-mochi-zones.tsv) | 14,853 | 从 IANA tzdb 2026f 的公共领域 zone.tab 提取 418 条记录 |

背景、深度、天空及代表点合计 1,369,020 字节。手机用 SwiftUI 合成图片，无房间或人物网格。只在离线制作时使用 Blender，Cycles 18 采样、降噪、AgX 与 Medium High Contrast，导出质量 95 的 1536 × 1536 JPEG。母版共 911 个对象，嵌入的[图标](../../lymma-logo-icon-dark.png)和[显示器贴图](mochi-arena.png)均已和源文件逐字节核对。更换标志时先更新根目录的源图，再在母版重新载入、打包，一次导出三个时段。屏幕是自制的射击游戏静帧，灯光和反射随小屋光照变化，App 不播放闪光特效。保留[首版小屋](lymma-mochi-room-v1.blend)、[移动端网格](lymma-mochi-room-v1.usdz)、[旧电竞房母版](lymma-mochi-arcade.blend)和[旧截图](frames/mochi-room-before.png)供对照。

## 摆放与通道

沿窗户方向布置床、桌子和浅绿地垫，床头灯靠枕头，桌上保留一台电脑和键鼠。右墙的龙门架和卧推凳排在同一条中线上，跑步机与它们平行，三者共用深绿训练垫。哑铃放在壁架，跳绳和水壶放到跑步机旁的矮柜上，走道保持净空。浅色地垫四边都留出木地板。

## 镜头与坐标

1. 正交机位方位角 38°、俯角 30°。画幅宽 8.19 米，中心正方形宽 6.30 米，四周各多留中心宽度的 15%。以画面左上角为原点，向右、向下为正。
2. [取景与点按](../../../apps/ios/Features/Today/MochiRoom/MochiRoomMoment.swift)共享尺寸变换。背景居中等比裁切，物件和[角色脚底](../../../apps/ios/Features/Today/MochiRoom/MochiRoomPoses.swift)以中心正方形归一化。对照任一素材时用 `(单位坐标 + 0.15) / 1.3 × 图片边长`。拖动不能改变裁切和落点。
3. [走路](../../../apps/ios/Features/Today/MochiRoom/RoomWalk.swift)的路线经过桌角两侧的过道。按地面纵坐标 y 计算站姿相对垫上的比例 `1 / (1 + 2.65 × (0.819 − y))`，限制在 0.64–1.04。床边约为 72.2%。抬脚、床高、跳绳与呼吸只改变离地高度。坐姿以脚轮、桌面与屏幕中心校准，睡姿以床面和枕头校准。
4. [表演与场景](../../../apps/ios/Features/Today/MochiRoom/MochiViewer.swift)共用[深度图](../../../apps/ios/Features/Today/MochiRoom/RoomDepth.swift)。人物和阴影在桌后被近处家具挡住，走到前面又能挡住桌沿。跳绳的握柄包含在人物帧中，绳弧在身前和身后交替绘制。减弱动态后直接就位。
5. 跑步机、龙门架、卧推凳和哑铃架共用力量练习区域，点击这组设备时墨驰举哑铃。布景不生成训练记录。

## 窗外光照

保持小屋第 1 帧的机位与遮挡。关闭灯光，世界背景设为黑色。给 Sky 赋白色自发光，Cloud 前缀的云层亮度设为 0.19，其余物体使用黑色自发光。按下文深度图的 Raw 设置单独渲染 1024 × 1024 的灰度遮罩。相机、窗框、树丛或云朵变化后重新导出，核对光晕不穿墙。在 [RoomBackdrop](../../../apps/ios/Features/Today/MochiRoom/RoomBackdrop.swift) 内按亮度转为透明度，只遮罩太阳和光晕。

[日照计算](../../../apps/ios/Features/Today/MochiRoom/RoomSolar.swift)参考 [NOAA 的太阳位置公式](https://gml.noaa.gov/grad/solcalc/solareqns.PDF)。更新代表点时，从 [IANA zone.tab](https://data.iana.org/time-zones/tzdb/zone.tab) 取第 3 列标识符及第 2 列带符号的纬度、经度，将度分秒换成十进制度，保留五位小数，按标识符排序，以制表符分隔。时区规则由系统处理，表中不保存时差。窗外只表达大致日照，不代表精确位置。

## 重新导出深度图

移动家具或改变机位后，需要同步更新深度图和点按区域。保持同一机位，隐藏墙、地板、窗外远景、床边地毯、两块地垫和灯，将世界背景设为黑色。给家具统一覆盖自发光材质。使用几何节点输出的世界位置 X、Y（米）计算亮度，忽略 Z，这样桌腿和同一竖直线上的桌面具有相同的前后距离。

```text
d = (−sin(38°) × X − cos(38°) × Y) × sin(30°)
gray = clamp(2 × (d − 0.48) / 6.30, 0, 1)
```

用 Raw、无抖动、4 采样、无降噪和零反弹单独导出 1024 × 1024 的 8 位灰度 PNG。此通道黑色为地面或远景。灰度值大于等于 `floor((y − 0.5) × 510) + 2` 的像素挡住墨驰，预留一个灰阶的接触误差。用 [MochiRoomTests](../../../apps/ios/Tests/Features/MochiRoomTests.swift) 检查同一点在桌子前后的遮挡与[行走帧](frames/mochi-room-behind-desk.png)。仅改变光照或屏幕图案可复用原深度图。
