# 项目架构规范

[项目首页](../README.md) · [UI 设计](design-system.md) · [开发规范](development.md)

**一个 Flutter 应用，按业务组织代码。** 每项改动应能从一个业务目录开始查找。首期保持单一 Dart 包。出现独立消费者、清晰接口或独立发布需求时，再评估拆包。

## 当前实现

AccountGate 从系统安全存储恢复账号并向服务端验证。登录成功后为每个账号创建独立的 ProviderScope。WorkspaceController 通过 contacts、messaging、content 三个扩展协调界面操作和服务响应。im/session.dart 负责 HTTP、WebSocket、消息合并和待确认发送。im/mapper.dart 与 im/media.dart 负责协议转换与附件。SQLite 缓存按服务地址、账号与会话分区。

写入操作等待服务响应。每个会话保留一个待确认请求及其原始 clientMsgId 和消息负载，避免重试重复发送。WebSocket 消息写入缓存后才 ACK。推送、前台恢复和定时刷新共用串行队列。聊天列表移除、清除本机记录和解除好友关系各有独立路径。

以下章节是长期演进目标。当前可用功能和验收方式以[版本说明](verification.md)为准。

## 1. 代码地图

下表是目标结构。首次提交相应实现时创建目录，避免预建空文件和只做转发的类。

| 路径 | 放什么 | 边界 |
| --- | --- | --- |
| `lib/main.dart`、`lib/app/` | 入口、启动、环境、登录守卫、路由、Provider 装配 | 唯一跨模块装配点。入口只处理启动和错误边界 |
| `lib/core/` | 网络传输、数据库连接与迁移、时钟、日志、账号作用域 | 只处理通用能力。业务路径、消息规则归相应模块 |
| `lib/platform/` | 推送、通话系统界面、音频焦点、文件选择、凭据存储适配器 | 向外暴露 Dart 接口和事件。平台回调不直接导航 |
| `lib/ui/` | 主题、设计值、图标、通用组件 | 只接收展示数据和回调。不了解账号、消息协议或仓库 |
| `lib/im/` | 消息模型、收发、同步、去重、发送状态、会话预览和未读 | 一个账号一个运行实例。无页面、导航和 BuildContext |
| `lib/features/` | auth、chats、contacts、moments、drive、profile、calls | 页面、交互状态及本功能的 API 和存储实现。聊天页消费 im 的公开接口 |
| `test/`、`integration_test/` | 与 lib 路径对应的单元和组件测试、跨模块旅程 | 通用假实现和合成数据集中到 test/support，禁止真实聊天记录 |

新功能先选归属。群公告属于 contacts，聊天页只负责提供入口。网盘分享消息的解码属于 im，文件访问权限与预览属于 drive。通话信令通过账号事件流交给 calls，普通聊天只处理已落库的通话记录。

## 2. 依赖与数据流

```mermaid
flowchart TD
  A[app 装配与路由] --> V[功能页面]
  A --> R[仓库实现]
  V --> N[Riverpod 控制器]
  V --> UI[通用 UI]
  N --> I[领域接口与模型]
  R --> I
  R --> D[API 与本地数据源]
  D --> C[core 与平台适配器]
```

箭头表示源码依赖。运行时，页面发出意图，控制器调用仓库，仓库合并数据，页面订阅新状态。由 app 将实现绑定到接口，在测试中替换为假实现。

- **页面**处理布局、焦点、手势与局部动画。读取使用 `ref.watch`，操作在事件回调触发。一次性提示与跳转通过监听处理，禁止在 build 中发请求或写库。
- **控制器**使用 Notifier 或 AsyncNotifier 暴露不可变状态，组织加载、重试与提交。简单查询可以直接订阅 Provider。只有多个动作复用同一业务规则或需要编排多个仓库时提取用例。
- **领域**保存业务模型、状态转换和仓库契约。只依赖 Dart 和必要的纯 Dart 包。网络 DTO、Drift 行、平台异常均在数据层转换。
- **数据层**封装端点、序列化、数据库访问、缓存和错误映射。每类数据由一个仓库负责写入，其他模块通过契约访问。
- **跨模块**只导入明确公开的模型与接口。避免从其他功能直接导入页面、控制器、数据库表和实现类。跨页导航由 app 传入回调或注册路由，路由携带稳定 ID。禁止模块循环依赖。
- **共享代码**从已有用例提取。一个页面专用的组件留在该功能目录。避免无边界的 common、utils、base 目录和全应用可变单例。

结构参考 [Flutter 官方架构建议](https://docs.flutter.dev/app-architecture/recommendations)。在林语中，控制器承担视图模型职责，复杂同步逻辑单独归 im。

### 示例 · 为群公告增加编辑能力

```text
lib/features/contacts/announcements/
  domain/announcement.dart
  domain/announcement_repository.dart
  data/announcement_api.dart
  data/announcement_repository_impl.dart
  presentation/announcement_list_page.dart
  presentation/announcement_editor_page.dart
  presentation/announcement_editor_controller.dart
test/features/contacts/announcements/
  data/announcement_repository_impl_test.dart
  presentation/announcement_editor_controller_test.dart
  presentation/announcement_editor_page_test.dart
```

列表按公告 ID 展示多条记录。编辑器接收群 ID 与公告 ID，新建时省略公告 ID。保存期间禁止重复提交。权限被收回时保留草稿并提示刷新权限。保存成功后更新对应记录，重新核对置顶顺序。测试必须证明编辑第二条时第一条内容不变，取消编辑不写库。

## 3. 生命周期与隔离

| 生命周期 | 拥有的资源 | 释放条件 |
| --- | --- | --- |
| 应用进程 | 主题、语言、根路由、平台事件入口 | 应用销毁，平台事件只注册一次 |
| 服务地址与账号 | 认证、数据库、连接、发送队列、增量任务、私有文件缓存 | 切换服务或账号、退出登录、凭据失效 |
| 页面或实体 | 编辑草稿视图、搜索任务、分页和滚动位置 | 页面移出或实体 ID 改变，按需持久化草稿 |
| 单个控件 | 焦点、输入、滚动及动画控制器 | 控件销毁 |

切换账号时先让旧会话失效，阻止新写入，再取消订阅和在途任务，关闭连接、数据库并释放旧 Provider 作用域。每个异步回调核对启动时的账号与会话代次。即使快速从 A 切到 B 再切回 A，旧请求也不能修改新会话。通知和图片缓存同样按服务地址与账号隔离。

底部五个入口各自保留滚动位置。聊天、资料、图片和过往详情使用根路由。通知冷启动须先完成身份恢复与目标权限校验。无权限或目标已删除时回到安全页面并解释原因。

## 4. 消息一致性

**聊天界面始终读取本地库。** 本地任务、HTTP 回应、WebSocket 推送和历史补拉共用一条合并路径。所有消息 ID 保持字符串类型。发送前为一条逻辑消息生成一个 clientMsgId。

| 场景 | 处理 | 必须验证 |
| --- | --- | --- |
| 离线发送 | 在同一事务保存消息和发送任务。尚未投递的任务联网后由单一执行者取出 | 杀进程再启动，任务可恢复 |
| 请求已发出但超时 | 状态转为待确认。通过 sessionId 和 clientMsgId 查询，网络失败不计作查空 | 已经送达的消息不会被盲目重发或误标失败 |
| 回显先于 HTTP | 按账号、会话、发送者及非空 clientMsgId 合并，服务端 ID 建唯一约束 | 只有一个气泡，列表键不变 |
| 收到重复推送 | 事务写入消息、预览和未读，成功或确认已持久化后回 ack。写入失败不回 ack | 重投不重复记未读。传输确认与用户已读各自处理 |
| 断线补拉 | 按会话串行补齐，每批数据与补拉游标一起提交。实时事件不能跳过未拉取的区间 | 实时先到、历史后到，无漏消息，预览不回退 |
| 手动重试 | 确认失败后重试同一正文沿用 clientMsgId，改写正文作为新消息 | 区分重试和新发。失败原因保留且可解释 |

### 与现有服务对接

- 登录体带 `platform`（android 或 ios）和整数 `versionCode`。HTTP 与 WebSocket 均使用 `device: mobile`，鉴权头沿用 Authorization。现有服务按账号和设备类型维护连接。桌面与手机可共存，两台手机会竞争同一 mobile 连接。
- 发送使用 `POST /api/basic/v1/message/send`。结果核对与增量同步分别用 `/api/basic/v1/message/list` 的 clientMsgId 与 sinceMsgId。向前翻页走 `/api/basic/v1/message/page`。两种分页参数不可混用。
- `/api/ws` 按实例和拨号序号过滤过期连接。首个心跳后恢复活跃会话。call 交给通话模块，apply 和 notify 刷新联系人提醒。仅长连接中断时在前台退避补拉，重连或退后台后结束临时轮询。
- 回前台重新校验凭据并核对缺口。推送用于提醒和定位，不能替代历史同步。LiveKit 管理媒体，系统来电、邀请和多端接听冲突由 calls 协调。

## 5. 长期演进

接口、存储格式、跨模块依赖或平台范围发生重大变化时，在 `docs/decisions/` 新增一份简短决策记录。写明背景、候选方案、选择理由、影响、验证方式与撤回路径。新决策引用旧记录并标记替代关系。普通页面改动在 PR 说明即可。

数据库迁移、生成文件、兼容性检查和发布规则见[开发规范](development.md)。
