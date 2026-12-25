# 实验分支：把 ACL 也纳入 Terraform，验证 plan/apply 是否稳定（无 perpetual diff）。
# 内容与 acl/policy.hujson 完全一致；destroy 行为由 provider 保证为 no-op（默认 reset_acl_on_destroy=false）。
resource "tailscale_acl" "policy" {
  acl                        = file("${path.module}/../acl/policy.hujson")
  overwrite_existing_content = true
}
