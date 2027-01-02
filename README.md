# llm-butler-app

> 本地私有大模型的移动端 App：**扫码绑定、随时对话、端侧表格分析。**

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Platform: iOS | Android](https://img.shields.io/badge/Platform-iOS%20%7C%20Android-blue.svg)](#)
[![Flutter: 3.50+](https://img.shields.io/badge/Flutter-3.50%2B-02569B.svg?logo=flutter&logoColor=white)](#)
[![Tests](https://github.com/seeker0733/llm-butler-app/actions/workflows/tests.yml/badge.svg)](https://github.com/seeker0733/llm-butler-app/actions/workflows/tests.yml)
[![Status: P2a MVP](https://img.shields.io/badge/Status-P2a%20MVP-orange.svg)](https://github.com/seeker0733/llm-butler/releases)

`llm-butler-app` 连接部署在你自有主机上的 `llm-butler` 私有服务：扫码绑定、流式对话、端侧表格分析、管理员面板与系统分享。明细数据留在手机与自有主机之间，不经过第三方云。

- 主仓（服务端与 CLI）：<https://github.com/seeker0733/llm-butler>

---

## 状态

P2a MVP 开发中，尚未发布 App 版本。当前进展与计划见主仓 README 与 releases。

## 版本适配

- 本 App 要求服务端版本 ≥ v0.3.0（接入协议 `protocol_version: 1`）。
- 协议要点：扫码绑定走一次性申请码 + owner 批准；设备凭 nonce 一次性领取令牌；控制面（状态/审批/踢人）不占模型槽位、与业务面故障域隔离。

## 端侧表格

- 支持格式：CSV / TSV / XLSX / ODS（纯 Dart 解析）；**不支持旧版 `.xls`**，选择前明示并提示另存为 `.xlsx` 或 `.csv`。
- 单表上限：**2 万行 × 50 列**，超出即截断并在页面与回执中标注；上限在选文件前告知。
- 流程：解析与概览 → 输入自然语言需求 → 只把「表头 + 需求」发给主机模型生成受限 JSON 计划 → 端侧白名单校验（仅允许筛选/分组/聚合/排序/截断，拒绝未知字段与编造列名）→ Dart 确定性执行（语义对齐服务端 `table.py` 的 `query()`）→ 结果表与完成回执。
- 完成回执：扫描行数、命中行数、返回行数、是否触达 2 万行 / 50 列上限、是否按 limit 截断、执行耗时（毫秒）；完成与否由端侧工具判定，不由模型自述。
- 明细数据不出手机；导出新表、OCR 拍表属 P2b。

## 系统分享

- 对话回答（仅正文，不含思考过程）与表格统计结果（Markdown 表格 + 说明 + 完成回执）可经系统分享面板外发（iOS 分享面板 / Android Intent）。
- 只调用系统分享面板，把内容发给用户指定的联系人或应用；不经接入层与任何自有服务器，不内置第三方云存储或公有 AI 通道。
- 首次分享前弹一次中文轻提示（说明去向），确认后不再重复提示（本地记录，不上传）；取消则不分享且下次仍提示。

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
│   ├── table/
│   │   ├── table_limits.dart       # 上限（2 万行 / 50 列）、格式识别、中文异常
│   │   ├── table_sheet.dart        # 工作表模型与读取结果（含上限触达标记）
│   │   ├── csv_parser.dart         # CSV/TSV 解析（引号/换行/分隔符嗅探）
│   │   ├── sheet_builder.dart      # 表头去重补齐、尾随空行裁剪、上限截断
│   │   ├── xlsx_reader.dart        # XLSX 纯 Dart 解析（archive + xml）
│   │   ├── ods_reader.dart         # ODS 纯 Dart 解析（重复行列展开）
│   │   ├── table_reader.dart       # 按扩展名分派读取入口
│   │   ├── table_math.dart         # 数值解析与格式化
│   │   ├── table_overview.dart     # 概览：规模 / 预览 / 列统计
│   │   ├── table_plan.dart         # 受限计划模型与白名单校验
│   │   ├── table_executor.dart     # 确定性执行（筛选/分组/聚合/排序/截断）
│   │   ├── table_receipt.dart      # 完成回执
│   │   ├── table_plan_generator.dart # 表头+需求 → 主机模型生成计划
│   │   ├── table_controller.dart   # 表格流程状态机
│   │   └── table_share.dart        # 表格结果分享文本（Markdown + 回执）
│   ├── share/share_service.dart    # 系统分享服务（share_plus 适配、首次提示标记）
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
│   ├── shell/                      # 主框架：对话优先 + ☰ 抽屉 + 顶栏状态点 + 品牌标记
│   ├── home/home_page.dart         # 旧状态页：状态卡片（双层渐进披露）+ 视觉门禁
│   ├── bind/bind_dialog.dart       # 绑定对话框（粘贴连接串，申请码走审批流）
│   ├── chat/chat_page.dart         # 对话页：流式渲染、Markdown、思考折叠、停止/重试、分享
│   ├── theme/theme_page.dart       # 外观与主题：跟随系统 + 三套主题
│   ├── admin/admin_page.dart       # 管理页：概览（多主机聚合）/ 待审批 / 设备（仅管理员可见入口）
│   ├── table/table_page.dart       # 表格页：须知、概览、需求输入、计划、结果与回执
│   └── share/share_notice.dart     # 首次分享中文轻提示与统一分享入口
└── main.dart
```

## 开发

```sh
flutter test     # 全量测试
flutter analyze  # 静态检查
```

## License

MIT，见 [LICENSE](LICENSE)。
