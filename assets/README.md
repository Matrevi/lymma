# 素材索引

项目资源直接放在根目录的 `assets/`，按文件名区分用途。宣讲稿、海报、演示录屏与产品图共用这一层。下表中只有可点击的文件名指向已收录素材，其余名称展示命名方式。

| 用途 | 文件 | 内容要求 |
| --- | --- | --- |
| 首页徽章 | [iOS](badge-ios.svg) · [watchOS](badge-watchos.svg) · [SwiftUI](badge-swiftui.svg) · [Xcode](badge-xcode.svg) | 五种语言共用本地 SVG。系统版本对应目标平台，工具名称对应技术栈 |
| 产品预览 | [training-preview.svg](training-preview.svg) | 对照手机计次、手表记录与训练复盘。示意图使用虚构读数，替换成实机图时移除个人信息 |
| Logo | `luckystar-logo-master.svg`、`luckystar-logo-icon.png` | 母版与独立图标。横版和竖版分别使用 horizontal、stacked |
| 宣讲 PPT | `luckystar-pitch.pptx` | 归档可编辑源稿与讲者备注。常规导出件沿用相同文件名主体，参赛导出见下文 |
| 海报 | `luckystar-poster.pdf` | 记录活动名称、展示尺寸和获准使用的图片来源 |
| 演示 | `luckystar-demo.mp4` | 手机单端计次、手表离线记录、同步后回看。画面避开旁人、个人账户和真实健康样本 |
| 角色与服装 | `avatar-<角色>-<槽位>-<物品>.png` | 记录锚点、图层、兼容版本与缺失时的替代物。见 [衣柜与小队](../docs/modules/community.md) |
| 肌群示意 | `muscles-front.svg`、`muscles-back.svg` | 区域 ID 对应动作库，区分主练和辅助区域，提供文字说明。见 [动作与肌群](../docs/modules/coach.md) |
| 菜谱配图 | `recipe-<菜谱 ID>-cover.jpg` | 图片缺失时仍能查阅配方、份量和过敏原。见 [菜谱与排餐](../docs/modules/nutrition.md) |

## 角色资源交接

图层由美术提供，工程师负责 SwiftUI 的 `ZStack` 合成、缺图降级和动态字体说明。源件按本目录同层存放。PNG 按 @3x 透明画布 900 × 1200 像素交付，逻辑尺寸 300 × 400 pt。SVG 保持相同画布、原点和锚点，导入前验证目标工具链的转换结果。图层不得逐张裁去透明边缘。下表为逻辑标识，不代表已有图片。

| 顺序 | 图层与变体 | 驱动条件 |
| --- | --- | --- |
| 0 背景 `bg_aura` | `aura_depleted`、`aura_steady`、`aura_charged`、`aura_overfueled` | 能量外观。数据不足时关闭，分享预览隐藏 |
| 1 身体 `body_base` | `body_tier1` 至 `body_tier5`，男性、女性、中性基础外观可选 | 本人选择与成长等级。先验证基础轮廓 |
| 2 肌群 `muscle_overlay` | `chest`、`shoulders`、`back`、`abs`、`legs`、`arms` 独立透明层 | 适配基础体型，按负荷改变透明度、琥珀色或珊瑚色，另有纹理与文字 |
| 3 表情 `face_mood` | `mood_pumped`、`mood_focused`、`mood_sore`、`mood_lowfuel`、`mood_exhausted` | 角色状态，缺图回到基础表情 |
| 4 装备 `gear_badges` | 发带、腕带、水瓶、服装、等级与连续记录徽章 | 物品 ID、解锁与穿戴状态，遮挡冲突按槽位处理 |

每件登记版本、适用外观、头部与腕部锚点、遮挡关系和许可。验收至少覆盖各等级、正背面、最大文字、逐层缺失与无动画。旗舰动作循环示范另按动作 ID 登记机位、动作阶段、替代文字和授权。只使用有权公开的示范素材。

## 参赛导出

按队友[比赛清单](../docs/competition.md)准备的 `cover.jpg` 与 `deck.pdf` 是正式提交时放在默认分支根目录的导出件。可编辑源稿、Logo、海报、演示视频仍统一在本目录。未交付时只保留这份说明，不创建空图片或假 PDF。

## 宣讲顺序

1. 从独自训练时不方便拿手机计数的场景开始。
2. 展位用弯举或侧平举串起识别、手表计时和改数，保留深蹲示意作为对照。
3. 展示遮挡、拒绝相机和断网时保留训练记录的方式。
4. 从训练结果进入肌群、下一次计划、角色换装和备餐。
5. 区分示例值与真机结果，说明哪些信息仅本人可见。

## 引用和发布

每份外部素材登记来源、作者、许可、允许用途和版本。Logo 文件名使用小写英文与连字符，格式为 `<brand>-logo-<variant>.<ext>`。各应用和文档直接引用同一份源文件，独立发布包在构建或导出时复制所需版本。应用仅打包目标明确引用的资源，避免把 PPT、海报、录屏或整份资源目录带入安装包。
