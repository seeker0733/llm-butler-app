# llm-butler-app

llm-butler 的移动端 App（开发中）。连接部署在用户自有主机上的 llm-butler 私有服务，扫码绑定、对话、看状态、管设备。

- 主仓（服务端与 CLI）：<https://github.com/seeker0733/llm-butler>
- 许可：MIT

## 状态

开发中，尚未发布可用版本。当前进展与计划见主仓 README 与 releases。

## 版本适配

- 本 App 要求服务端版本 ≥ v0.3.0（接入协议 `protocol_version: 1`）。
- 协议要点：扫码绑定走一次性申请码 + owner 批准；设备凭 nonce 一次性领取令牌；控制面（状态/审批/踢人）不占模型槽位、与业务面故障域隔离。

## 项目结构

```
lib/
├── core/
│   ├── models/endpoint.dart        # 端点与多地址模型（用途名 / host_id / instance_id）
│   ├── protocol/connect_string.dart # llmbutler://connect? 连接串解析（直签 / 申请码）
│   ├── api/
│   │   ├── api_client.dart         # HTTP 接口封装（可注入传输，错误映射中文）
│   │   └── device_identity.dart    # /v1/me 响应解析（角色 / 身份块）
│   ├── binding/binding_flow.dart   # 绑定审批状态机：提交→轮询→一次性领取
│   ├── chat/
│   │   ├── chat_transport.dart     # SSE 流式传输（dart:io 实现 + 事件模型）
│   │   ├── think_splitter.dart     # 思考标签增量拆分（跨块边界处理）
│   │   └── chat_controller.dart    # 对话状态机：流式/停止/完整性判定/整条重试/持久化
│   ├── store/session_store.dart    # 会话加密存储（AES-256-GCM，密钥在安全存储）
│   ├── admin/
│   │   ├── admin_api.dart          # /admin/* 接口封装（设备/申请/审批/踢人/状态）
│   │   └── admin_controller.dart   # 管理状态 + 多主机聚合视图（按 host_id 分组）
│   ├── status/
│   │   ├── host_status.dart        # /v1/status 解析（结论层 + 技术指标 + 身份块）
│   │   └── connection_controller.dart # 连接状态中枢：端点/链路/主机/视觉能力
│   ├── secure/
│   │   ├── secure_store.dart       # Keychain / Keystore 安全存储抽象
│   │   └── token_vault.dart        # 设备令牌保险库（注册表不落明文）
│   └── network/
│       ├── link_type.dart          # 链路类型分类（局域网 / Tailscale / 备用）
│       ├── prober.dart             # 地址优先级探测，区分「连不上」与「主机拒绝」
│       ├── backoff.dart            # 1s→30s 指数退避
│       ├── link_monitor.dart       # 心跳监视器：RTT 采样、断线重试、立即重探
│       └── endpoint_store.dart     # 端点注册表持久化
├── features/
│   ├── home/home_page.dart         # 首页：状态卡片（双层渐进披露）+ 视觉门禁
│   ├── bind/bind_dialog.dart       # 绑定对话框（粘贴连接串，申请码走审批流）
│   ├── chat/chat_page.dart         # 对话页：流式渲染、思考折叠、停止/重试、元数据与操作条
│   └── admin/admin_page.dart       # 管理页：概览（多主机聚合）/ 待审批 / 设备（仅管理员可见入口）
└── main.dart
```

## 开发

```sh
flutter test     # 全量测试
flutter analyze  # 静态检查
```
