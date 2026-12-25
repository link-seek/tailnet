# Tailscale 设备删除与清理（官方 + 社区最佳实践）

## 官方事实

- 设备是**自注册**的，没有“声明式设备清单”；官方 Terraform provider **没有删除设备资源**（只有 tag/路由/设备审批/key expiry 等属性资源）。删除天然是命令式。
- CI/临时负载应使用 **ephemeral node**（auth key/tailscale up `--ephemeral`，或官方 `tailscale/github-action` 默认）：节点断开后自动从 tailnet 消失，无需人工删。
- 常规节点建议开启 **key expiry**（`tailscale_device_key` 资源可控制），避免长期不用的设备一直有效。
- 删除设备两种官方入口：admin console → Machines → Remove；API `DELETE /api/v2/device/{deviceID}`。
- 删除**在线**设备会立刻断开它；重装/重签后才能回来（新 node key = 新设备）。
- 设备 tag 最好在**入网时**由 tagged auth key 带上（`tailscale up --authkey=<tagged key>`）；入网后再改 tag 是补救手段。

## 社区清理模式（常见且安全）

1. 先列出设备（含 offline），带 `lastSeen/connectedToControl/tags`；**默认 dry-run**。
2. 只筛可删候选：hostname 前缀白名单（`ci-*`/`img-*`/一次性 `*-1`）+ **离线超过 N 天** + 精确 IP 唯一匹配；在线设备一律拒绝。
3. 绝不删除带稳定 tag 的节点（`tag:hw/oci/pc/...`）与个人设备；删除前确认该 IP 不是在用节点（能连管理 API）。
4. 一次只删一台/一小批，删后回读确认 GONE；删除动作走审批 + confirm 文本。
5. 长期做法：CI 用 ephemeral（自动回收），节点重装前先 `tailscale logout` 或接受旧设备残留并按季度清理。

## 本仓现状

- `acl-apply mode=delete-device` 就是上述模式：按 tailnet IP、只允许 offline 且唯一匹配、confirm=yes、environment 审批、删后回读。
- CI 临时入网应使用官方 `tailscale/github-action`（ephemeral，自动回收）；节点重装后的 `*-1` 残留用 `delete-device` 清。
- 定期建议：每季度人工跑一次“列设备 → 选离线旧 CI/重装残留 → delete-device”，不需要定时自动删。
