# 原生身份与合成数据落地计划

> **已退役的历史记录**。原平台命令、地址和交接步骤已停用，请使用 [Mac 局域网手册](mac-lan.md)。

跨网络测试请优先使用[独立的 Lymma Link 方案](network-qa.md)。以下流程仅适用于原生局域网网关。

[执行规格](../specs/native-training-gateway.md) · [历史预发布记录](cloud-rollout.md)

| 阶段 | 工作 | 交付条件 |
| --- | --- | --- |
| 1 数据边界 | 建立专用私有应用，核实仅应用内的服务身份与字段约束 | 无共享个人令牌、无公开访问，普通用户无法直接改数据库 |
| 2 接口 | 独立运行 Lymma 身份网关，校验当前会话和单次同意，按主体分区写入并回读 | 相同编号跨人隔离，同一用户重放一次生效，写后无回执不能报成功 |
| 3 手机 | 保留手表现有演练协议，手机持有自己的测试会话，服务器凭据不离开服务端 | 无需网页登录即可提交合成数据，正常训练不接入测试区 |
| 4 交付 | 合并主线、校验版本、最小接口验证、手动双端验收 | 给出可执行的真机操作和云端证据，列出未通过项 |
| 5 正式发布前 | 将 API 迁往常驻托管，明确区域和预算，完成账户恢复、撤销、保留与删除、隔离灾备、容量和网络切换验证 | 经真实数据授权和上线评审才能逐步开放，不能沿用合成区和本机开发配置 |

## 手动联测

1. Mac 保持登录、唤醒并联网，iPhone 与它连同一局域网。保持已配对的手表解锁，打开 Lymma 首页。不开始真实训练。
2. 在 17 Pro Max 上以 Debug 构建和启动参数 `-test-training-rehearsal` 打开 Lymma。用本机邮箱账号从「社交 → 个人中心」进入「云端联测 · 仅模拟数据」，点「接收手表样本」。核对编号和 0、4、8 三个采样点。手表不在前台时可能暂时不可达，重新点亮后再试。
3. 点「确认上传模拟样本」。首次访问如 iOS 提示局域网权限，允许本机连接。手机使用独立的 Lymma 合成账号，内部生成测试会话，不需要登录 AtomHouse。若 Mac 停止或网络断开，请停留在本页，恢复后用原编号重试。
4. 仅在出现「已从云端读回 1 组、8 次」和相同编号时判为通过。回读时检查账号、编号、摘要和副本。重复操作不会重复建组。退出该页结束本地演练，云端保留该合成样本供验收。普通训练、心率和健康记录都不上传。

## 服务与设备边界

手机 → 本机测试服务（仅当前无线网络地址的 HTTPS 18443）→ AtomHouse 私有应用 lymmanativeqa。运行期间本机是必要中间节点，睡眠、关机、退出登录和切换网络会中断服务。独立进程仅挂载以下接口，不开放社区、注册表单、管理控制台、文件上传或公开文档。正式包没有演练入口，旧网页仅保留为独立回归路径。

| 路径 | 行为 |
| --- | --- |
| GET /livez | 返回当前测试环境名称，无用户信息 |
| POST /v1/auth/activate | 仅消费一次设备邀请，有效期 24 小时。设备独立的合成身份，与本地用户账号分开 |
| POST /v1/auth/refresh、POST /v1/auth/logout | 使用已有 Lymma 续期与退出语义。Keychain 使用独立服务名 |
| PUT /v1/me/replays/{run} | 本人确认后，按会话绑定的用户 ID 和回放编号写入，云端校验后返回 201 或幂等的 200 |
| GET /v1/me/replays/{run} | 仅返回当前用户的固定样本。无令牌或过期返回 401，未找到返回 404，无法验证回读返回 503 |

AtomHouse 表 replays 只包含 owner_id、run_id、snapshot、replica 四列，前两列联合唯一。相同编号在不同用户下独立。同一行双副本仅用于一致性检测。区域、真实数据删除、定期异地备份、正式域名与生产服务均没有放行。原生联测不复用此前 lymmacoretest.training_log 的网页登录会话。

## 运维和回退

在受信任的 Mac 项目根目录执行。依赖使用已有的 build/community-tests 环境，首次需要安装服务依赖时运行 `make -C services/community test-ci`。测试机上给 TLS 签发本机专用证书，私钥、隔离 SQLite、应用服务凭据和运行时文件均在当前用户的「资源库 → Application Support → Lymma → NativeQA」。不提交此目录，不向手机发送服务端凭据，不上传整个数据库。服务不安装开机自启项。后台运行时独立安装在网关目录下的 gateway-venv，依赖按 services/runtime/requirements.lock 校验。启动完成必须看到 HTTPS 存活验证通过。开发服务保持当前登录期运行，使用完毕可按下文停止。

```sh
PYTHON=build/community-tests/bin/python
# 核对平台、应用、表和角色。只有首次建专用应用才显式运行 provision
"$PYTHON" -B -m tools.atomhouse.native_stage verify
# 当前登录期启动，已运行时不重复启动。要求本机 OpenSSL 3 和当前专用 Wi-Fi
"$PYTHON" -B -m tools.atomhouse.native_stage start
# 显式最小联测，新建两名合成用户，演练完按编号清理本轮数据
"$PYTHON" -B -m tools.atomhouse.native_smoke --run
# 首次或测试授权失效时，向指定的已安装开发版发放配置
"$PYTHON" -B -m tools.atomhouse.native_stage pair --device "$PHONE_DEVICE" --bundle "$PHONE_BUNDLE"
# 手动测试结束或发生异常时停止
"$PYTHON" -B -m tools.atomhouse.native_stage stop
```

手机的开发配对信息仅含本机地址、公开信任锚和一次性激活邀请。iOS 只在专用 URLSession 内验证该证书、目标主机和有效期，拒绝重定向。配置作为测试缓存可能被系统清理，重新配对即可。若服务端证书超过 29 天或本机地址变化，先停止服务并将原 server.json、root.pem、root.der、server.pem、server.key 移至独立受限归档，保留服务身份与数据库，再启动并重新下发配置。若网络环境不受信任、访问权限变化或响应内容异常，立即停服。回退用前一已验收的代码版本重新构建服务，保留云端表，不删除应用或真实用户数据。
