# llm-butler-app

llm-butler 的移动端 App（开发中）。连接部署在用户自有主机上的 llm-butler 私有服务，扫码绑定、对话、看状态、管设备。

- 主仓（服务端与 CLI）：<https://github.com/seeker0733/llm-butler>
- 许可：MIT

## 状态

开发中，尚未发布可用版本。当前进展与计划见主仓 README 与 releases。

## 版本适配

- 本 App 要求服务端版本 ≥ v0.3.0（接入协议 `protocol_version: 1`）。
- 协议要点：扫码绑定走一次性申请码 + owner 批准；设备凭 nonce 一次性领取令牌；控制面（状态/审批/踢人）不占模型槽位、与业务面故障域隔离。
