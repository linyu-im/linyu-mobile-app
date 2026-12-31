# 自建音视频和后台通知

移动端复用林语登录凭据及设备类型。所有服务应使用设备可达的域名和有效证书。私有地址、密钥和厂商凭据均不应提交到客户端。部署前请核对[配套版本要求](verification.md#配套版本)。

## 音视频

1. 运行自建 LiveKit 服务，并将林语网关配置中的 `livekit.enabled` 设为 true。`livekit.host` 使用客户端和网关都可达的 WSS 信令地址。`livekit.key` 和 `livekit.secret` 只提供给网关，必须与媒体服务配置一致。
2. 除 HTTPS 和 WSS 反向代理外，按实际部署开放媒体端口，确保 LiveKit 通告的 IP 可达。限制服务端外部地址探测，配置自己的 ICE 服务。客户端显式提供 ICE 列表，未配置中继时传空列表，不使用公共 STUN 默认值。
3. 涉及蜂窝网络、企业防火墙或复杂 NAT 时，建议部署独立的 coturn，使用共享密钥模式。网关环境变量 `LINYU_TURN_URLS` 为逗号分隔的自建 `turn:` 或 `turns:` 地址，例如 `turns:turn.example.cn:5349?transport=tcp`。`LINYU_TURN_SECRET` 与 coturn 的共享密钥一致。网关针对已登录用户生成有效期两小时的临时凭据。不要将长期凭据写入 APK。
4. 客户端查询 `/api/voip/v1/livekit/info`，走现有 `av-call/{user|group}/invite` 和 `hangup`。使用邀请返回的 sessionId 请求对应的 LiveKit token。收到邀请后可以选择「仅接收」，此时不打开麦克风和相机。私聊记录沿用桌面端 `call_record`。已接通群聊的挂断只退出当前参与者。

对端采用 LiveKit Go SDK。模拟器接听私聊视频后，测试端收到了音视频 RTP 包，未写入音视频文件。反向使用静音 Opus 与合成 VP8 测试图，手机在仅接收模式显示动态图，也实测了群语音和免提切换。测试网段为本机虚拟网卡，不代表跨运营商连通性、真人双向通话音质、多方压力、蓝牙和网络切换已经验收。通话邀请使用应用内界面和普通通知，未集成系统电话界面。

## Android

在「我的 → 设置 → 通知」分别管理消息和通话提醒。系统需要允许通知及必要的后台运行权限。开启提醒后，前台服务显示常驻提示，保持林语 WebSocket 连接。退出账号或关闭两类提醒后停止消息服务，通话期间按媒体使用情况单独处理。

新消息通知按会话聚合，遵循免打扰设置。可选择显示发送人和内容、仅显示发送人，或同时隐藏两者。点击通知打开会话。应用内横幅、消息提示音、来电铃声与振动分别设置，后台通知的声音和振动由系统通知渠道控制。

该方式不需要 Google Play 服务。系统强制停止、进程回收、设备重启、厂商省电限制和深度休眠均可能中断投递。重新进入应用后通过服务端历史恢复。未集成华为、小米、OPPO、vivo 等厂商离线通道。若需要进程被回收后的送达能力，需由发布方提供相应的开发者应用、包名与签名配置并另行适配。Android 13 及以上的通知授权、Android 14 及以上的前台服务策略仍需真实设备验证。

## iOS

Runner 的 Bundle ID 为 `chat.linyu.mobile`。需在 Apple 开发者后台为对应 App ID 允许 Push Notifications，配置含相应权限的签名描述文件。Runner.entitlements 使用开发环境，分发归档时核对正式签名中的 aps-environment。远程消息采用 APNs alert，应用暂停期间的来电没有 PushKit 或 CallKit 保证。

| 网关变量 | 含义 |
| --- | --- |
| `LINYU_APNS_KEY_FILE` | 仅服务器可读的 .p8 签名密钥文件路径 |
| `LINYU_APNS_KEY_ID` | 密钥标识 |
| `LINYU_APNS_TEAM_ID` | Apple 团队标识 |
| `LINYU_APNS_TOPIC` | 当前应用的 Bundle ID |
| `LINYU_APNS_SANDBOX` | 开发签名填 1，正式分发不设置 |

通过鉴权的 `POST /api/im/v1/push/register` 和 `unregister` 管理设备令牌。网关复用 TLS 连接，通过独立队列发送无消息正文的通知，跳过自己和免打扰会话，清除返回 410 的失效令牌。队列在进程内，未做离线持久化重试。未配置密钥时 APNs 不启用。已使用本机 HTTP 测试端验证签名请求、载荷和令牌失效处理，尚未在 Xcode 或苹果设备上验收。
