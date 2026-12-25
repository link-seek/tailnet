# ACL 也纳入 Terraform：`acl/policy.hujson` 是唯一正本（此资源只是把它送到控制面）。
#
# - 首次纳管：`terraform import`（只读拉取现网 ACL 进 state，不写控制面）
# - plan 会连 API 校验 policy（含 `tests` 段），坏 ACL 在 PR 阶段就被拦住
# - 控制台旁路修改会以 drift 形式出现在下次 plan（declarative 的兜底）
# - destroy 是 no-op（provider 默认不动 ACL），除非显式 reset_acl_on_destroy = true
resource "tailscale_acl" "policy" {
  acl = file("${path.module}/../acl/policy.hujson")
}
