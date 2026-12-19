# Lymma 角色素材与社区头像

本目录包含 **12 个用户角色和 1 个主 IP「墨驰」**，共 56 张白底设计稿，另有墨驰的[可动母版](./mochi/mochi-stage-v1.blend)与[四向渲染](./mochi/mochi-stage-v1-turnaround.png)。每个用户角色的社区头像、高清头像、正面全身图与三视图共用同一编号。墨驰单独管理，不占用用户头像编号。

## 按用途取图

| 用途 | 相对位置 | 尺寸（像素） | 数量 |
| --- | --- | --- | ---: |
| 个人主页、社区动态与排行榜头像 | `avatar-community-<id>.png` | 256 × 256 | 12 |
| 高清头像原稿，供后续出图与重新导出 | `portraits/` · [查看样图](./portraits/character-01-portrait.png) | 1254 × 1254 | 12 |
| 用户角色正面全身参考 | `full-body/` · [查看样图](./full-body/character-01-front.png) | 1024 × 1536 | 12 |
| 用户角色三视图 | `turnarounds/` · [查看样图](./turnarounds/character-01-turnaround.png) | 3072 × 1536 | 12 |
| 墨驰的头像、全身、三视图、四视图与人设卡 | `mochi/` · [查看样图](./mochi/mochi-portrait.png) | 见下表 | 8 |

## 社区头像参考

编号 `01` 到 `12` 保留前导零。编号标识外观，不代表成长等级。更新造型时保留编号，同步核对四份图片。点击角色名可打开应用尺寸的 PNG。

| 编号 | 角色 | 设计体型 | 头像原稿 | 全身图 | 三视图 |
| --- | --- | --- | --- | --- | --- |
| 01 | [青柠](./avatar-community-01.png) | 男 · 匀称 | [头像](./portraits/character-01-portrait.png) | [全身](./full-body/character-01-front.png) | [三视图](./turnarounds/character-01-turnaround.png) |
| 02 | [布丁](./avatar-community-02.png) | 男 · 圆润 | [头像](./portraits/character-02-portrait.png) | [全身](./full-body/character-02-front.png) | [三视图](./turnarounds/character-02-turnaround.png) |
| 03 | [莓桃](./avatar-community-03.png) | 女 · 纤细 | [头像](./portraits/character-03-portrait.png) | [全身](./full-body/character-03-front.png) | [三视图](./turnarounds/character-03-turnaround.png) |
| 04 | [海盐](./avatar-community-04.png) | 女 · 健壮 | [头像](./portraits/character-04-portrait.png) | [全身](./full-body/character-04-front.png) | [三视图](./turnarounds/character-04-turnaround.png) |
| 05 | [云杉](./avatar-community-05.png) | 男 · 纤细 | [头像](./portraits/character-05-portrait.png) | [全身](./full-body/character-05-front.png) | [三视图](./turnarounds/character-05-turnaround.png) |
| 06 | [栗金](./avatar-community-06.png) | 男 · 健壮 | [头像](./portraits/character-06-portrait.png) | [全身](./full-body/character-06-front.png) | [三视图](./turnarounds/character-06-turnaround.png) |
| 07 | [轻羽](./avatar-community-07.png) | 女 · 纤细 | [头像](./portraits/character-07-portrait.png) | [全身](./full-body/character-07-front.png) | [三视图](./turnarounds/character-07-turnaround.png) |
| 08 | [芋圆](./avatar-community-08.png) | 女 · 圆润 | [头像](./portraits/character-08-portrait.png) | [全身](./full-body/character-08-front.png) | [三视图](./turnarounds/character-08-turnaround.png) |
| 09 | [霜刃](./avatar-community-09.png) | 男 · 精瘦 | [头像](./portraits/character-09-portrait.png) | [全身](./full-body/character-09-front.png) | [三视图](./turnarounds/character-09-turnaround.png) |
| 10 | [赤焰](./avatar-community-10.png) | 男 · 健壮 | [头像](./portraits/character-10-portrait.png) | [全身](./full-body/character-10-front.png) | [三视图](./turnarounds/character-10-turnaround.png) |
| 11 | [抹茶](./avatar-community-11.png) | 女 · 匀称 | [头像](./portraits/character-11-portrait.png) | [全身](./full-body/character-11-front.png) | [三视图](./turnarounds/character-11-turnaround.png) |
| 12 | [蓝莓](./avatar-community-12.png) | 女 · 圆润 | [头像](./portraits/character-12-portrait.png) | [全身](./full-body/character-12-front.png) | [三视图](./turnarounds/character-12-turnaround.png) |

头像按原规范导出为 256 × 256 px（@2x，对应 128 pt）。圆形显示时，建议在白色圆底内等比居中，图片宽高取圆直径的 84%，每侧留 8%。用 48 px 小图检查耳尖、发梢与肩部是否被裁掉。应用按需打包，高清原稿和建模参考无需随头像一起加载。

## 用户角色三视图

每个角色一张横向 PNG，存放在 `assets/avatars/turnarounds/`，文件名为 `character-<id>-turnaround.png`。从左到右依次为**正面、左侧面（鼻尖朝画面左侧）、背面**。每栏 1024 × 1536 px。正面沿用同编号的全身稿，侧面与背面据此补绘，供造型对照与建模参考。各角度的发束、衣褶和肢体比例可能略有差异，建模前需另行校准。

- **不对称发型**按角色自身左右区分。莓桃的侧马尾、海盐的头巾结和轻羽的蝴蝶结在角色左侧，抹茶的辫子在角色右侧。转到背面时，配饰应跟随角色转向。
- **闪电标志**固定在原有配饰或服装上。霜刃使用拉链头，赤焰使用发带，栗金使用耳罩。蓝莓的粉色发夹在右侧，左侧视图中被头部遮挡。
- **使用范围**包括设计复核、后续动作绘制和模型制作。应用展示社区头像时只需加载对应的 256 px 文件。

## 主 IP · 墨驰

当前 iPhone 使用[墨驰游戏风格图片](./mochi/frames/README.md)。[用户三视图](./mochi/frames/mochi-reference.png)确定肤色、投影、材质与比例。保留旧设计和建模稿便于核对。

以侧扫刘海、粗眉版为准。正面不露鬃辫，侧面保留左胸白色闪电，背面鬃辫居中收束，手臂按背面肌肉结构绘制。三视图用于造型对照，建模时需另行校准比例。

| 文件 | 用途 | 尺寸（像素） |
| --- | --- | --- |
| [正面头像](./mochi/mochi-portrait.png) | 五官与发型 | 1254 × 1254 |
| [正面全身](./mochi/mochi-front.png) | 体型与服装 | 1024 × 1536 |
| [左侧面](./mochi/mochi-left.png) | 口鼻轮廓、闪电与尾根 | 1024 × 1536 |
| [右侧面](./mochi/mochi-right.png) | 右鬓角与耳后发束，鼻尖朝右，右胸无闪电 | 1024 × 1536 |
| [四视图](./mochi/mochi-four-views.png) | 原三视图后追加右侧面 | 4096 × 1536 |
| [背面](./mochi/mochi-back.png) | 鬃辫、肩背与手臂 | 1024 × 1536 |
| [三视图](./mochi/mochi-turnaround.png) | 正、侧、背并排对照 | 3072 × 1536 |
| [人设卡](./mochi/mochi-sheet.png) | 头像、配色与三视图总览 | 2400 × 1280 |

「选择形象」的首位使用[墨驰头像手机版](../../apps/ios/Resources/Photography.xcassets/lymma-mochi-portrait.imageset/lymma-mochi-portrait.png)，由游戏风格正面裁取为 256 × 256 像素。绿色圆勾由界面绘制。编号 01–12 仍对应原来的社区头像。

### 墨驰 R94 · 黑白训练服

历史母版和渲染见提交 `2cb2af9` 的 `assets/avatars/mochi/mochi-r94.blend` 与 `mochi-r94-turnaround.png`。母版单体场景为 `Scene`。保留[静态展示包](./mochi/mochi-r94.usdz)用于对照，历史记录见[接入规格](../../docs/specs/pf-mochi.md)。

### 墨驰可动版 v1

[Blender 母版](./mochi/mochi-stage-v1.blend) · [同景四向渲染](./mochi/mochi-stage-v1-turnaround.png) · [导出参数、素材来源与挂点](./mochi/mochi-stage-v1.md) · [首页互动规格](../../docs/specs/pf-mochi-performance.md)

复核脸型时查看[左右 45° 材质对照](./mochi/mochi-stage-v1-oblique.png)和[相同机位素模](./mochi/mochi-stage-v1-clay.png)。两张图均为上排首次试装版，下排重塑版。小屋接入前的单体展示见[浅深色截图](./mochi/mochi-stage-v1-home.png)与[首页录屏](./mochi/mochi-stage-v1-demo.mp4)。

[首页小屋](./mochi/lymma-mochi-room.md)使用同一份带电脑桌的场景母版、三张固定背景和一张家具深度图。v1 的待机主体与问候片段已移回素材目录。个人页使用[新正面静帧](../../apps/ios/Resources/Photography.xcassets/lymma-mochi-front.imageset/lymma-mochi-front.png)，选择面板支持八向预览。正面作为刘海与嘴角偏向的依据，侧面用于校准轮廓。右侧补图不作为纹理投影。

## 版本与来源

| 素材范围 | 版本 | 设计与制作 | 来源与授权状态 |
| --- | --- | --- | --- |
| 01–12 的头像、原稿、全身图与三视图 | V3 融合版 | Lymma 项目设计稿，OpenAI 图像工具辅助生成 | 基于团队提供的玩偶马、卡通头像参考和历次角色稿。外部参考的原作者及许可尚待团队核验。 |
| [墨驰游戏风格图集](mochi/frames/README.md) | 图片版 | 用户提供的带光影三视图，内置图像工具辅助分角度与动作绘制 | 仅小尺寸切片放入应用，外发前核对母稿权利 |
| 墨驰 6 张图 | 侧扫粗眉版 | Lymma 项目设计稿，OpenAI 图像工具辅助生成与排版 | 基于团队提供的健身马玩偶参考和墨驰改稿。外部参考的原作者及许可尚待团队核验。 |
| 墨驰 Blender 母版与渲染图 | R94 | Codex 辅助建模，Blender Cycles 渲染 | 根据团队提供的墨驰三视图制作。参考图的原作者及许可尚待团队核验。 |
| 墨驰右侧、四视图与可动版 | v1 | OpenAI 图像工具辅助补右侧，Blender 5.2.6 LTS 制作与渲染 | 团队三视图与 R94 派生，外部参考许可沿用原状态。未打包系统配音。 |

本批 PNG 未附独立开源授权。对外发布前请补齐作者、来源链接、版本和适用许可记录。二维图片的挂载锚点、肌群材质名均不适用。资产更新时同步维护本页链接与来源记录。

## 3D 桌宠角色资产与社区头像规范

以下为后续模型交付约定。按[数字角色模块](../../docs/modules/community.md)的设计，iOS 18+ 使用原生 RealityKit 的 `RealityView` 加载 `.usdz`。桌宠代表用户本人，反映长期成长、当日肌群负荷与精力状态，支持鼓励气泡与换装互动。标准健身动作示范另行提供，桌宠不依赖 WKWebView 或 Three.js。

### 3D 角色结构与命名

模型按 `avatar-tier<1..5>-<外观>.usdz` 命名，或采用单份绑定骨骼网格配合装备子实体。支持 360° 拖拽旋转与五级成长切换。

1. **基础体型**（`physiqueTier`）覆盖 `avatar-tier1` 至 `avatar-tier5`，可提供男性、女性或中性外观。单模型建议不超过 15 MB、30,000 个三角面，PBR 贴图不超过 2K。
2. **肌群材质**（`muscleLoad`）使用 `mat_chest`、`mat_shoulders`、`mat_back`、`mat_abs`、`mat_legs`、`mat_arms`。用 `PhysicallyBasedMaterial` 调整自发光色相与强度，区分中性、琥珀恢复参考与珊瑚较高负荷，并配合页面文字。
3. **状态动画**（`postureMood`）使用骨骼动画或 BlendShapes，保留 `anim_focused`、`anim_pumped`、`anim_recovering`、`anim_lowfuel`、`anim_exhausted`。开启「减弱动态效果」后暂停循环，保留静态状态切换。
4. **光环与装备**（`energyAura`、`badges`）预留光环 `anchor_aura`、发带或头饰 `anchor_head`、腕带或装备 `anchor_wrist`、等级与连续打卡徽章 `anchor_badge`。光环支持 `depleted`、`steady`、`charged`、`overfueled` 四态或程序化着色器。

### 开源许可与交付验收

- 按项目约定，提交到公开仓库的模型须为团队原创或已核验的 CC0 模型。不得把 Adobe Mixamo 的 `.fbx` 或 `.usdz` 资产提交到公开仓库。
- 每件模型登记版本、适用外观、挂载锚点、肌群材质名与许可来源。
- 首页加载失败时依次显示同源静帧和角色名，关闭形象时移除窗口。衣柜缺少配件时保留基础外观或文字状态列表。
- 导出 1170 × 1920 px 分享战报卡时，先采集 RealityKit 快照 `CGImage`，再与不透明背景、徽章和文案合成。不要用 `ImageRenderer` 直接光栅化实时 Metal `RealityView`。
- 验收覆盖五级切换、逐个缺失回退、减弱动态效果和快照导出。
