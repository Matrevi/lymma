# 练伴 RepMate

面向独自做力量训练的人。把 iPhone 竖放在身侧，让它帮忙数深蹲。Apple Watch 记录整次训练，组间拿起手机确认次数，练完查看活动和各组记录。**练伴** 是项目暂名，仓库当前是产品规划和双端开发原型。

[产品体验与版本规划](docs/product.md) · [系统架构](docs/architecture.md) · [免费签名与 API 依据](docs/apple-platforms.md) · [验证清单](docs/verification.md) · [Gitee](https://gitee.com/huangyaozeng5201/test)

## 现在有哪些功能

| 方向 | 仓库里已有 | 后续开发 |
| --- | --- | --- |
| [日常与训练记录](docs/modules/recording.md) | iPhone 查询今日步数、步跑距离、活动能量、最近心率和传统力量训练。手表可开始、暂停、继续、结束训练，显示心率、能量和腕部角速度 | 两端组级关联、腕部节奏与相对幅度、异常中断恢复 |
| [动作与肌群](docs/modules/coach.md) | 前后摄像头可选，Vision 端侧侧身深蹲计数、机位提示、手动核对、本机保存、部位文字说明 | 按动作校准纠正提示、俯卧撑和弯举、肌群正背图、3D 骨架试验 |
| [形象与社群](docs/modules/community.md) | 衣柜、奖励和小队权限设计 | 本地 Q 版形象与换装，再做邀请制挑战 |
| [饮食](docs/modules/nutrition.md) | 一人份食谱示例与数据规范 | 禁忌筛选、份量换算、周排餐与采购单 |
| [计划与复盘](docs/modules/planning.md) | 今日深蹲汇总、逐组历史与删除 | 计划复用、组间倒计时、周训练量与自主恢复安排 |
| [可选云备份](services/sync/README.md) | 摘要类型、字段测试和接口设计。应用没有上传逻辑 | 个人服务端、同意与撤回、离线补传、换机恢复、删除对账 |

当前版本默认离线。系统训练通过 Apple 健康回看，手机核对的组数留在本机，两者尚未自动关联。**免费签名、配对同步、锁屏采样和真实动作准确度需要真机确认。** 不使用个人健康信息作社群排行榜或广告。动作提示仅辅助记录。

## 用 Xcode 开始

开发环境为 Mac、完整 Xcode 16 或更新版本、Swift 6 工具链，最低部署 iOS 17 和 watchOS 10。应用使用 SwiftUI 和系统公开框架，本地包使用 Swift Testing。无需安装外部包管理器。

1. 打开 [RepMate.xcodeproj](RepMate.xcodeproj)。用自己的 Apple Account 登录 Xcode，参照 [配置步骤](docs/apple-platforms.md) 选择 Personal Team。真机需要本地唯一 Bundle ID，两个目标使用同一团队。
2. 可在根目录创建被 Git 忽略的 `Local.xcconfig`。用实际值替换以下示例，团队 ID 从 Xcode 的签名设置获得。

```xcconfig
DEVELOPMENT_TEAM = YOURTEAMID
BUNDLE_PREFIX = com.yourname
```

3. 选择 RepMate 和 iPhone，运行后先进入「训练」，用加号填次数并保存，在「复盘」左滑可删。此路径不需要健康或相机权限。
4. 在「训练」选前置或后置，开始计数，站稳后侧身完成一组，点「结束并核对」，修正后保存。计数规则是实验初值。
5. 选择 RepMateWatch 和已配对的 Apple Watch，在表端开始并结束一次训练。手机「今日」点「连接 Apple 健康」，系统同步后刷新。两端可分别试用。

Apple 免费个人团队的描述文件有效期为 7 天，到期后需重新构建安装，适合本人开发测试。项目不依赖 CloudKit、远程推送或 TestFlight。参见 [Apple 账号说明](https://developer.apple.com/help/account/basics/about-your-developer-account)。

## 目录

```text
.
├── AGENTS.md / CLAUDE.md           协作规则，逐字同步
├── RepMate.xcodeproj/              共享工程与两个运行方案
├── Config.xcconfig                 签名与双端标识配置入口
├── apps/
│   ├── Phone/                      健康看板、相机、核对与日记
│   └── Watch/                      训练生命周期、实时读数、腕部信号
├── packages/RepCore/               Swift 计数算法、记录模型和测试
├── services/sync/                  可选私有备份接口契约
├── docs/                           产品、平台、架构、验证
│   └── modules/                    各功能模块的规格与验收
├── assets/                         Logo 唯一源文件位置
│   ├── avatar/                     角色与服装
│   ├── muscles/                    肌群区域示意
│   └── recipes/                    菜谱配图
├── marketing/
│   ├── pitch/                      宣讲 PPT
│   ├── posters/                    海报
│   └── demo/                       演示脚本
└── scripts/                        测试、仓库检查与未签名构建
```

[品牌资源](assets/README.md)、[宣讲 PPT](marketing/pitch/README.md)、[海报](marketing/posters/README.md) 和 [演示](marketing/demo/README.md) 仅用 Markdown 占位。后续按需添加源文件。

## 验证与协作

```sh
./scripts/check.sh     # 校验两份协作规则、文档链接、配置与共享包测试
./scripts/build.sh     # 未签名构建 iPhone 与嵌入的 Watch 应用，核对配对标识
```

开发前阅读 [AGENTS.md](AGENTS.md)。修改后同步 [CLAUDE.md](CLAUDE.md)。不提交本机签名、个人健康导出、原始录像或密钥。
