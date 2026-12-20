# Lymma 局域网联测手册

使用[局域网后端规格](../specs/mac-lan-backend.md)和[实施记录](../superpowers/plans/2026-12-20-mac-lan-backend.md)核对范围。只有一台 Mac 持有共享数据。测试成员只使用合成内容。不会导入旧账号、对话或个人健康数据。Watch 通过配对 iPhone 参加固定演练。

## 首次启动

Mac 安装完整 Xcode、Homebrew Python 3.14 和 OpenSSL 3。在仓库根目录运行以下命令。前两行准备锁定的服务测试环境。所有检查默认使用替身和独立临时库。

```sh
make -C services/inference test-ci
make -C services/community test-ci
make -C services/sync test-ci
make lan-smoke
make lan-doctor
make lan-start
make lan-status
```

- `make lan-start` 将最少的 Python 源文件复制到当前用户的独立运行目录，安装用户登录项 `org.lymma.lan` 并启动。Mac 用户登录后自动启动，异常退出后由系统重试。可用 `launchctl print gui/$(id -u)/org.lymma.lan` 查看。前台调试可用 `make lan-serve`，按 Control-C 结束。两个入口不可同时运行。更新服务先 `make lan-stop` 再 `make lan-start`。停止只移除本项目的登录任务及其自启配置，遇到未知端口占用先核对，勿强制终止。
- 默认使用 `en0` 的私网 IPv4 和 HTTPS 18443。切换网卡时给上述命令统一追加 `INTERFACE=en1` 等实际参数。只在可信局域网运行。不要配置端口转发。系统防火墙需允许此 Python 进程接收入站连接。Mac 休眠或接入点隔离会断开手机。
- `~/Library/Application Support/Lymma/LAN/` 权限为 0700。目录中 `server.json` 标识实例与地址，`server.key` 仅在 Mac 使用。TLS 证书有效期 29 天。换址或过期时先停服，将该目录中的 `server.json`、`server.key`、`server.pem`、`root.pem` 和 `root.der` 一并移到受保护的归档目录，保留 `data/`，再启动并重新配对。不要在系统中安装根证书。
- `data/` 下分别保存社区与身份、Agent 和回放三个数据库。存活探测只核对服务与协议版本。配对后访问 `/readyz` 核对数据和模型配置。数据库缺失或损坏先停服，保留原目录及 WAL，使用同一时间点的完整离线副本恢复。不要删除初始化标记或单独创建空库冒充恢复。降级时手机仍可离线使用。清除对话和清除独立记忆须分别操作。历史只显示最近 24 轮，服务端保留至明确清除。去重所需的旧请求标识单独保留。
- `service.log` 用于核对请求编号、端点、状态及耗时。禁止开启包含凭据、正文或图片的调试日志。任何数据、配置和签名文件均不得放入版本库。

## 模型设置

默认使用 Mac 规则。若需启用通义千问，通过本机凭据管理工具将用户授权使用的配置写入上述私有目录的 `provider.json`，文件权限 0600。使用 JSON 对象，字段名如下。前台启动也支持这些环境变量。不要把密钥填在终端命令、App、配对文件或测试中。

| 字段 | 设置 |
| --- | --- |
| `LYMMA_LLM_BASE_URL` | `https://dashscope.aliyuncs.com/compatible-mode/v1` |
| `LYMMA_LLM_TEXT_MODEL` | `qwen4-max` |
| `LYMMA_LLM_API_KEY` | 仅在 Mac 使用的凭据 |
| `LYMMA_LLM_VISION_MODEL` | 暂不设置，未设置时拒绝图片 |

用户主动提问后，服务将文字、脱敏摘要和相关记忆交给通义千问。普通在线问答使用仅含 `reply` 的 `json_schema`。可能要求训练草案时，通义千问在同一轮结构化回复中判断是否出卡，可选 `none`。训练卡与排餐卡分别使用独立的严格 `json_schema`。明确要求某天三餐时，服务只在早午晚都能匹配手机筛选过的菜谱时提供完整草案。普通饮食咨询只回答问题。这些请求均关闭思考模式。新版墨驰在线回答可中止，模型预算最多 8 秒，手机等待上限为 10 秒。旧客户端沿用 3.6 秒与 4.5 秒。模型未返回有效结果时查看“规则回复”。未收到 Mac 回执时先刷新核对，本机不会自动重发问题。配置可用标志只能表示已提供参数，真实调用另验。

## 安装和登录

1. 先用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations` 查找手机。手表方案为 `lymma-watch`。使用原签名覆盖安装无测试组件的普通包，保留原有日记。
2. 服务端管理员在首次部署时运行下面的命令。后续原地升级使用原配置，不重复开通。必须指定目标手机和已安装的 Bundle ID。普通用户无需输入地址、令牌或邀请。Debug 和 Release 使用相同的自动会话逻辑。旧联测邀请无法充当新安装的身份。

```sh
make lan-configure DEVICE="$PHONE_DEVICE" BUNDLE="$PHONE_BUNDLE"
```

3. 用户照常登录 Lymma。若 iOS 提示使用本地网络，请允许。服务端只接受已授权安装的开通请求，每次安装独立，最多 16 个本机账号。安装授权有效期 29 天，受服务证书有效期限制。手机使用 Keychain 独立保存授权、账号凭据和轮换令牌。服务端按安装与账号识别成员，不接收本地登录密码或邮箱。同一安装换号时不继承对话。换机、重装、换证或重发配置会形成新身份，本轮未提供跨安装合并功能。
4. 在「运动 → 写消息」直接提问。默认在线回答，覆盖安装后旧版关闭值不生效。打开对话只同步历史，不自动提交问题。首页和对话窗口按住说完松手，或点按开始再点按结束，自动发送本次完整转写。明确的“开始训练”“开始跑步”由手机本地执行，提问和计划不启动运动。不会自动上传本机旧聊天或训练记录。卡片仅在本人确认后写入。无法建立会话时保留草稿，可稍后重新发送。
5. Debug 下通过「更多 → 更多服务」分别打开社区、推理和合成回放。各用途独立操作。手表只通过配对手机转发合成回放，真实训练备份保持关闭。

## 独立真机验收

这条路径只用合成数据。先核对目标设备，保留签名，准备带测试的构建。保持手机解锁并允许本地网络。

```sh
xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug \
  -destination "platform=iOS,id=$PHONE_DEVICE" -derivedDataPath build/PhoneLAN build-for-testing
make lan-probe DEVICE="$PHONE_DEVICE" BUNDLE="$PHONE_BUNDLE"
```

在 `build/PhoneLAN/Build/Products/` 下复制本次生成的 `lymma_*.xctestrun` 为同目录的 `probe.xctestrun`。在副本的 `PhoneTests.EnvironmentVariables` 加入字符串 `LYMMA_LAN_DEVICE_CHECK=1`。仅在获准真实调用时同时加入 `LYMMA_LAN_MODEL_CHECK=1`。普通用例不外发。每次运行都需要新的独立邀请。

```sh
xcodebuild test-without-building -xctestrun build/PhoneLAN/Build/Products/probe.xctestrun \
  -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO \
  -only-testing:PhoneTests/LANConnectionTests
```

检查 `pairedDeviceRoundTrip` 已实际执行。独立邀请使用 `lymma-lan-probe.json`，用例检查初始历史为空、七天草案、可选的模型回答和历史回读，成功后清除合成对话并退出。独立授权检查使用 `tools.lan.pair.configure(..., probe_only=True)` 和 `LYMMA_API_DEVICE_CHECK=1`。只在明确同意调用外部模型时叠加 `LYMMA_LAN_MODEL_CHECK=1`。若要专测训练排表意图，在自动会话模式额外设置 `LYMMA_INTENT_CHECK=1`，选 `PhoneTests/LANConnectionTests/automaticLoginAndRestore()`。用例依次询问星期分配是否合理、要求按前文排表、询问日历入口，仅第二轮应有待确认卡，验证结束清除合成对话。完成后覆盖安装普通包。
