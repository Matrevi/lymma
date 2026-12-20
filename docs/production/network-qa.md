# Lymma 团队跨网络联测与发布

> **已退役的历史记录**。原平台命令、地址和交接步骤已停用，请使用 [Mac 局域网手册](mac-lan.md)。

[打开私有联测站点](https://hbi2cm7g-lymmalink.web.atomhouse.cn/) · [规格及验收](../specs/atomhouse-network-qa.md) · 统一脚本（已移除） · [原有 Mac 网关](native-training-gateway.md)

## 两个人现在怎么测

1. 各自在 iPhone 的 Safari 或 Mac 浏览器打开上方地址。工作区是 `hbi2cm7g`，应用是 Lymma Link。分别用本人的 AtomHouse 账号完成官方登录，核对目标应用，点「允许进入」。一人可以用 Wi-Fi，另一人可用蜂窝网络。测试时无需保持任何 Mac 在线，也无需转发端口、复制证书或配置 VPN。
2. 两人确认页首的「成员」短编号不同。甲点「发跑步动态」，等到「操作已核对」。乙点「刷新」，在这篇动态点「评论『一起坚持』」和「收藏」。甲刷新后应看到评论，甲的「看收藏」中不应因此出现这篇动态。乙可点「加队友」，甲刷新后在「队友」接受，双方再验证预设短语。最后由甲撤回该动态，乙刷新确认消失。页面采用手动刷新，事件序号用于核对进度。
3. 切换到「训练」，各自点「同意写入并回读」，应出现「训练写入和回读一致」及本次批号。此路径由网页生成 0、4、8 的固定样本。页面不读取手表、相册或健康数据。另可在「学习」测试签到和答题。
4. 在同一台机器更换测试人前退出原平台会话，使用各自独立浏览器配置。切换账号后重新进入，确认成员编号。勿在群里分享登录链接中的授权参数、验证码或密钥。

仅用站点的两个人无需拉取代码、安装 CLI 或各自部署。工作区所有者在「成员 → 对方的管理应用权限」里核对 Lymma Link。新增应用后请重新查看，无需重复邀请。工作区角色和每个应用的授权分开管理。管理员具备查看底层表和更改部署的能力，页面按当前登录人过滤个人结果。仅限合成数据。默认应用 member 也可能直接读写表，不要把此权限当作终端用户权限。未来只负责测试的普通成员，在落实单独的受限权限和直连表隔离验收前不要授予管理权或默认应用角色。

## 用 Xcode 测试当前代码

- 两台 Mac 各自拉取已验证的 main，按[手机配置](../../apps/ios/README.md)设置自己的本地开发签名。个人 Team 和 Bundle ID 放在忽略提交的 `apps/Config/Local.xcconfig`。打开 `apps/lymma.xcodeproj`，选择共享方案 **lymma-link** 和本人的 iPhone，运行 Debug。点「打开私有站点」，在系统浏览器中完成上述同一套验证。网页和云函数的版本以已部署内容为准。拉取或编译 Swift 代码不会自动替换团队云端。
- 可选手表验证。本人 iPhone 应与本人手表已配对，手表运行配套 Debug 版 Lymma 并停在首页。无需开始运动。在手机联测首页点「接收手表样本」，看到手表提供的批号及 0 → 4 → 8 次后点「发送样本并打开确认页」。系统网页可能要求重新登录。核对页面上的同一批号，点「同意写入并回读」。确认一致后点「返回 Lymma」。手机应显示收到匹配回执。中断时保留原批号，用同一个账号重试。网页回执只用于这项合成联测。
- 返回普通使用时选择 **lymma** 方案。正式页面、本地账号、真实训练、原生自动同步均没有接到这个测试站点。旧参数 `-test-training-rehearsal` 和 `-test-cloud-read` 沿用原 Mac 专用配对流程。跨网络联测不使用这两个参数。Release 无联测入口。

## 首次在自己的 Mac 上配置发布

只在要更新共享预发布环境时执行。需要 Python 3.9 以上、近期 Node.js、curl 和 AtomHouse 官方技能中的 CLI。可从 AtomHouse 获取官方技能安装包或按其安装说明运行 `npx atomhouse-skill add`。脚本默认寻找下方路径，安装位置不同可用 `ATOMHOUSE_CLI` 指向本机的官方文件。

~~~sh
export ATOMHOUSE_CLI="$HOME/.codex/skills/atomhouse/scripts/atomhouse.mjs"
export LYMMA_ATOMHOUSE_ACCOUNT="lymma-team"
unset ATOMHOUSE_TOKEN
node "$ATOMHOUSE_CLI" login --account "$LYMMA_ATOMHOUSE_ACCOUNT" --base-url https://atomhouse.cn
~~~

在本机浏览器打开命令打印的官方授权地址，确认当前登录的是自己。按提示把本次短码填入下方命令，审批与领取使用同一出口网络。这个要求仅影响这台 Mac 的首次 CLI 授权。

~~~sh
node "$ATOMHOUSE_CLI" claim '<本次短码>' --account "$LYMMA_ATOMHOUSE_ACCOUNT" --base-url https://atomhouse.cn --wait
node "$ATOMHOUSE_CLI" whoami --account "$LYMMA_ATOMHOUSE_ACCOUNT" --no-upgrade
~~~

核对输出中的本人 `account.atom_id` 和目标工作区角色。配置名是本机标签，与平台原子 ID 分开。可在不同 Mac 使用相同标签，每台 Mac 只读取自己的本地授权。已登录的默认配置可直接用 `default`，无需重做授权。不要复制他人的 CLI 配置、会话或原网关机器凭据。

## 日常发布与核验

在仓库根目录运行。每次只安排一位管理员更新同一环境，先确认手头提交与约定版本一致。联测可以多人同时进行。普通开发和拉取代码不会触发部署。

~~~sh
export LYMMA_ATOMHOUSE_ACCOUNT="lymma-team"
export LYMMA_ATOMHOUSE_EXPECT="<本人 whoami 返回的 atom_id>"
python3 -B -m tools.atomhouse.release
python3 -B -m tools.atomhouse.release --apply
python3 -B -m tools.atomhouse.release --verify
~~~

第一条 Python 命令预检。确认版本以后用第二条发布，用第三条独立回读。也可单次指定 `--account lymma-team --expect-atom-id <本人原子ID>`。账号名默认 default，指定预期 ID 可防止选错个人配置。命令行参数仅传非密钥标识。脚本拦截会覆盖个人账号的 ATOMHOUSE_TOKEN、错误平台、错误工作区、普通成员和只读角色。常规发布需要可写 owner 或 admin，还要能访问全部目标应用并具备相应的应用操作权限。预检会报告缺少的应用。脚本不会在拉取或启动时自行创建应用或变更成员。

| 目标 | 统一脚本的处理范围 |
| --- | --- |
| lymmastage | 知识函数和匿名拒绝 |
| lymmacoretest | 四个预发布函数、权限与 lymmadevice 私有页面 |
| lymmashowcase | 社交函数、33 篇故事和 30 条手机资料 |
| lymmanativeqa | 只核对表、主键、角色和无站点约束，不接管任何人的本机服务 |
| lymmalink | 另一份独立的 33 篇合成故事、relay、私有页面和登录边界，保留现有事件与训练 |

## 故障与恢复

- 看到无权访问时先核对登录账号和工作区。能进工作区不等于能发布。平台拒绝某一步时保留拒绝结果，按权限处理，勿借用同事的登录。
- 看不到对方刚发的内容时，两人先核对网址和成员编号，再点刷新。普通社交页的本地内容和旧网关事件不会出现在这里。若站点版本已变化，重新加载，并核对上一次操作再决定是否重试。
- 写入超时点「重试原操作」，继续使用原编号。关闭页面会丢失未确认的内存队列。已确认写入会保存在云端。联测事件限制为 500 条，达到上限会拒绝新事件。由管理员核对、归档并另行安排扩容或新环境，勿直接清表。
- 初次创建已完成，勿重复运行 provision。单独核验可用 `python3 -B -m tools.atomhouse.network verify`。发布中断时从同一份代码只读核对，确认差异后再执行 apply。回退使用包含 lymmalink 且兼容现有表和事件的已验证提交重新发布并 verify。跨应用更新没有全局事务，若存在不可兼容变化先暂停写入。不可用时保留本机记录。
