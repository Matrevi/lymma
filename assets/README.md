# 素材索引

项目资源直接放在根目录的 `assets/`，按文件名区分用途。宣讲稿、海报、演示录屏与产品图共用这一层。下表中只有可点击的文件名指向已收录素材，其余名称展示命名方式。

| 用途 | 文件 | 内容要求 |
| --- | --- | --- |
| 首页徽章 | [iOS](badge-ios.svg) · [watchOS](badge-watchos.svg) · [SwiftUI](badge-swiftui.svg) · [Xcode](badge-xcode.svg) | 五种语言共用本地 SVG。系统版本对应目标平台，工具名称对应技术栈 |
| 产品预览 | [training-preview.svg](training-preview.svg) | 对照手机计次、手表记录与训练复盘。示意图使用虚构读数，替换成实机图时移除个人信息 |
| Logo | `luckystar-logo-master.svg`、`luckystar-logo-icon.png` | 母版与独立图标。横版和竖版分别使用 horizontal、stacked |
| 宣讲 PPT | `luckystar-pitch.pptx` | 归档可编辑源稿与讲者备注。对外导出件沿用相同文件名主体 |
| 海报 | `luckystar-poster.pdf` | 记录活动名称、展示尺寸和获准使用的图片来源 |
| 演示 | `luckystar-demo.mp4` | 手机单端计次、手表离线记录、同步后回看。画面避开旁人、个人账户和真实健康样本 |
| 角色与服装 | `avatar-<角色>-<槽位>-<物品>.png` | 记录锚点、图层、兼容版本与缺失时的替代物。见 [衣柜与小队](../docs/modules/community.md) |
| 肌群示意 | `muscles-front.svg`、`muscles-back.svg` | 区域 ID 对应动作库，区分主练和辅助区域，提供文字说明。见 [动作与肌群](../docs/modules/coach.md) |
| 菜谱配图 | `recipe-<菜谱 ID>-cover.jpg` | 图片缺失时仍能查阅配方、份量和过敏原。见 [菜谱与排餐](../docs/modules/nutrition.md) |

## 宣讲顺序

1. 从独自训练时不方便拿手机计数的场景开始。
2. 用同一组深蹲说明相机怎样计次、手表怎样记时间、本人怎样纠正漏计。
3. 展示遮挡、拒绝相机和断网时保留训练记录的方式。
4. 从训练结果进入肌群、下一次计划、角色换装和备餐。
5. 区分示例值与真机结果，说明哪些信息仅本人可见。

## 引用和发布

每份外部素材登记来源、作者、许可、允许用途和版本。Logo 文件名使用小写英文与连字符，格式为 `<brand>-logo-<variant>.<ext>`。各应用和文档直接引用同一份源文件，独立发布包在构建或导出时复制所需版本。应用仅打包目标明确引用的资源，避免把 PPT、海报、录屏或整份资源目录带入安装包。
