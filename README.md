<p align="center">
  <img src="./assets/paper/linyu-mark.png" width="94" alt="林语" />
</p>

<h1 align="center">林语 · Linyu Mobile</h1>

<p align="center">适用于 Android 和 iOS 的开源即时通讯客户端，支持自托管，与林语桌面端互通。</p>

<p align="center">
  <a href="./pubspec.yaml"><img src="https://img.shields.io/badge/Flutter-3.47.1-1676D2?logo=flutter&amp;logoColor=white" alt="Flutter 3.47.1" /></a>
  <a href="./pubspec.yaml"><img src="https://img.shields.io/badge/Dart-3-0175C2?logo=dart&amp;logoColor=white" alt="Dart 3" /></a>
  <a href="./pubspec.yaml"><img src="https://img.shields.io/badge/version-2.0.0-2582F5" alt="版本 2.0.0" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-516579" alt="Apache 2.0" /></a>
</p>

<p align="center">
  <a href="#界面预览">界面预览</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="https://github.com/linyu-im/linyu-server">服务端</a> ·
  <a href="https://github.com/linyu-im/linyu-client">桌面端</a> ·
  <a href="https://linyu.chat">官网</a>
</p>

## 界面预览

在电脑上和朋友约好行程，出门后用手机打开群里的路线图。回来后，把照片发到「过往」，把原图存进云盘。点击截图可查看大图。

<p align="center">
  <a href="./.preview/login.png"><img src="./.preview/login.png" width="31%" alt="登录林语" /></a>
  <a href="./.preview/messages.png"><img src="./.preview/messages.png" width="31%" alt="消息列表、置顶与未读提醒" /></a>
  <a href="./.preview/chat.png"><img src="./.preview/chat.png" width="31%" alt="私聊中的图片与引用回复" /></a>
</p>
<p align="center">登录 · 消息列表 · 私聊</p>

<p align="center">
  <a href="./.preview/moments.png"><img src="./.preview/moments.png" width="31%" alt="过往动态、点赞与评论" /></a>
  <a href="./.preview/drive.png"><img src="./.preview/drive.png" width="31%" alt="云盘分类、空间用量与最近访问" /></a>
  <a href="./.preview/profile.png"><img src="./.preview/profile.png" width="31%" alt="个人主页、心情和过往相册" /></a>
</p>
<p align="center">过往 · 云盘 · 我的</p>

<details>
<summary>查看深色模式下的群聊、联系人和通知设置</summary>

<p align="center">
  <a href="./.preview/group-dark.png"><img src="./.preview/group-dark.png" width="31%" alt="深色模式下的群聊、文件与表情" /></a>
  <a href="./.preview/contacts-dark.png"><img src="./.preview/contacts-dark.png" width="31%" alt="深色模式下的联系人分组" /></a>
  <a href="./.preview/notifications-dark.png"><img src="./.preview/notifications-dark.png" width="31%" alt="深色模式下的通知与声音设置" /></a>
</p>

</details>

截图由移动端界面使用演示数据渲染。安装后请登录自己的账号，截图中的聊天记录和文件不会随应用安装。

## 主要功能

| 功能 | 支持的操作 |
| --- | --- |
| 消息 | 私聊与群聊、语音、图片、文件、表情、名片、引用回复与转发。按日期或消息类型查找聊天记录，定位到原消息 |
| 多端同步 | 桌面和手机同时在线，支持离线消息补拉、已读状态、会话置顶和免打扰同步 |
| 联系人 | 好友申请、备注与标签、群成员管理、入群审批和群公告 |
| 音视频 | 个人与群组语音、视频通话，支持仅接收、静音、免提与切换摄像头 |
| 过往 | 发布文字或最多九张图片，设置可见范围，浏览个人时间线，查看点赞和评论 |
| 云盘 | 文件分类、搜索、分片上传、断点续传、分享与转存、回收站还原和清空 |
| 个人设置 | 头像、签名、心情、过往封面、浅色与深色模式、通知预览、缓存清理与服务器切换 |

## 快速开始

### 1. 准备环境

本仓库使用 Flutter 3.47.1 stable 和 Dart 3.13.1。Android 构建需要 Android SDK 和 JDK 17，iOS 构建需要 macOS 和 Xcode。先运行 `flutter doctor -v` 检查环境。

### 2. 安装依赖并运行

在仓库根目录执行以下命令。首次运行或修改数据模型后，需要用 `build_runner` 生成序列化与数据库代码。

```sh
flutter pub get --enforce-lockfile
dart run build_runner build
flutter run
```

### 3. 连接服务端

默认服务地址为 `https://api.linyu.chat`。如果使用自建的 [林语服务端](https://github.com/linyu-im/linyu-server)，请确认手机能访问网关和文件存储，并核对[配套版本](./docs/verification.md#配套版本)。

- **首次登录**时，点击登录页右上角的齿轮，填写 HTTPS 地址。应用会自动追加 `/api`。
- **已登录**时，前往「我的 → 设置 → 服务器设置」。确认切换会退出当前账号。
- **开发调试**时，可在启动时指定默认服务。将示例域名换成你的网关地址。

```sh
flutter run --dart-define=LINYU_URL=https://im.example.org
```

音视频通话需要部署 LiveKit。Android 使用长连接与前台服务接收后台消息，系统回收进程后可能中断提醒。iOS 后台通知需要配置 APNs。详见[通话和通知部署说明](./docs/calls-and-notifications.md)。

## 开发与测试

项目使用 Riverpod 管理状态，GoRouter 负责导航，Dio 与 WebSocket 负责通信，Drift 和 SQLite 保存本地数据。Android 和 iOS 的应用标识均为 `chat.linyu.mobile`。

```sh
flutter analyze --no-pub --fatal-infos --fatal-warnings
flutter test --no-pub
flutter build apk --debug --no-pub
```

常规测试使用本地数据，自动跳过需要独立网关的用例。要验证好友申请、跨端收发和文件续传，请参考[隔离网关联调与设备验收](./docs/verification.md#回归测试)。

| 文档 | 内容 |
| --- | --- |
| [架构说明](./docs/architecture.md) | 消息收发、会话同步、缓存与数据隔离 |
| [界面规范](./docs/design-system.md) | 主题、图标、排版、手势与输入体验 |
| [开发规范](./docs/development.md) | 代码风格、数据库迁移、测试与版本发布 |
| [贡献指南](./CONTRIBUTING.md) | 提交变更、问题反馈与素材要求 |
| [安全报告](./SECURITY.md) | 私下报告账号、权限或隐私问题 |

---

## 开源说明

林语移动端与[桌面客户端](https://github.com/linyu-im/linyu-client)、[服务端](https://github.com/linyu-im/linyu-server)均采用 [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0)。完整许可文本见本仓库的 [LICENSE](./LICENSE)。

在遵守许可条款的前提下，你可以使用、修改和分发项目代码，也可以将其用于商业项目。分发源码或安装包时，请随附许可证副本，在修改过的文件中显著标明改动，并按协议要求保留相关版权、专利、商标和署名声明。如原作品附有 `NOTICE` 文件，请一并保留其中适用的署名信息。

第三方依赖、字体、图片与音频等素材适用各自的许可。重新打包或上架前，请核对[资源清单](./assets/README.md)和[字体说明](./assets/typography/README.txt)。除说明项目来源等协议允许的情形外，代码许可不授予使用林语商标的权利。

---

## 免责声明

> [!CAUTION]
> 请仅将林语用于合法、合规的用途。请勿未经授权访问他人账号、读取聊天记录、录制通话或传播他人的私人文件。

### 1. 基本声明

林语移动端按「现状」提供。除适用法律另有要求或双方另有书面约定外，林语团队及贡献者不对软件作出明示或默示的保证。

### 2. 使用风险

消息送达、后台通知、音视频通话和文件同步会受到网络状况、设备权限、操作系统及服务端配置的影响。请根据实际使用环境验证这些功能，并在迁移服务、清理数据或升级前备份重要记录和文件。

### 3. 责任限制

在适用法律允许的范围内，除另有书面约定外，林语团队及贡献者不对因使用或无法使用本软件而造成的数据丢失、服务中断、业务损失或其他损害承担责任。具体范围见 [LICENSE 第 7、8 条](./LICENSE)。

### 4. 用户与运营者义务

使用、修改或分发本软件时，请遵守适用法律法规，尊重他人的隐私和知识产权。自建服务或发布衍生应用的运营者应向用户说明由谁提供服务、如何处理个人信息，以及如何申请删除数据，并妥善管理设备权限、访问控制和数据安全。

### 5. 项目维护

林语团队可能更新功能、调整兼容范围或停止维护某个版本。自行部署时，请在升级前确认移动端、桌面端与服务端的[版本兼容性](./docs/verification.md#配套版本)。

### 6. 开源贡献

提交代码、截图或其他素材前，请确认你有权提供这些内容，并依照[贡献指南](./CONTRIBUTING.md)移除个人信息、密钥和私密通信内容。发现安全问题时，请通过[安全报告流程](./SECURITY.md)私下反馈。

### 7. 其他

本说明不改变 [Apache License 2.0](./LICENSE) 授予的权利或规定的义务。依法不能免除的责任仍由相关方承担。如本声明中的个别条款无效，其余条款在法律允许的范围内继续适用。
