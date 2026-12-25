# link-seek/tailnet

Tailscale/tailnet 的**控制面唯一源**：ACL 正本 + 设备 tag/路由全部声明式；另有一个「删设备」命令式入口（官方没有声明式删除）和一个 CI 临时入网 action。

## 边界

| 东西 | 归属 |
|---|---|
| ACL 正本 `acl/policy.hujson` | **本仓**（`tailscale_acl` 资源负责送到控制面） |
| 设备 tag、路由批准 | **本仓** `terraform/`（官方 `tailscale/tailscale` provider） |
| 删除设备 | **本仓** `delete-device.yml`（唯一命令式） |
| 每台节点的入网配置（hostname、extension、auth key） | 各自机器层仓（`talos-prod` / `talos-ops`） |
| CI 临时加入 tailnet | 本仓 `action.yml`（过渡，后续各仓换官方 `tailscale/github-action`） |

## 怎么改东西（声明式）

改 `acl/policy.hujson` 或 `terraform/*.tf` → **PR**（自动 `terraform plan`，plan 阶段会连 API 校验 policy，含 `tests` 段）→ **合并** → push main 自动 `apply`（environment `tailnet-prod` 审批一次）。

- ACL 与设备 tag/路由在**同一个 plan/apply** 里收敛，一个 `plan` 看全部漂移。
- 控制台被旁路修改 → 下一次 `plan` 会显示 ACL drift，`apply` 以 git 为准收敛。
- 首次纳管已完成：`terraform import`（只读拉取现网 ACL 进 state），随后 `plan` = `No changes`。
- destroy 是 provider 的 no-op（不动 ACL），除非显式 `reset_acl_on_destroy = true`。

## 工作流

| 文件 | 触发 | 用途 |
|---|---|---|
| `.github/workflows/tailnet.yml` | PR / push main / dispatch(`plan`\|`apply`) | **唯一声明式入口**：ACL + 设备 tag/路由 |
| `.github/workflows/delete-device.yml` | dispatch（environment `tailnet-prod` 审批 + `confirm=yes`） | **唯一命令式**：删除离线残留设备 |
| `.github/workflows/routes-report.yml` | dispatch | 只读诊断：每台设备的 tags / advertised / enabled routes |
| `action.yml` | 被其它仓 `uses:` 调用 | 现签 ephemeral key 并加入 tailnet（同一 job 后续 steps 可联网；过渡用） |

## 凭据

- org secrets（visibility=all）：`TS_API_KEY`（Terraform provider / 删设备）、`TS_OAUTH_CREDENTIALS`（CI OAuth 入网，JSON `{client_id,client_secret}`）
- Terraform state 在华为云 OBS（`iac/tailnet/terraform.tfstate`），凭据 `PROD_HCLOUD_AK/SK`
- 本仓不落地长期密钥到 git

## 其它仓怎么用

1）控制面（低频、写）：跨仓 dispatch（需人/AI 的 PAT，默认 `GITHUB_TOKEN` 不能跨仓）：

```bash
# 只读诊断（看 ACL/tag 漂移）
gh workflow run tailnet.yml --repo link-seek/tailnet -f action=plan
# 收敛控制台旁路漂移
gh workflow run tailnet.yml --repo link-seek/tailnet -f action=apply
# 删除离线残留设备（唯一命令式）
gh workflow run delete-device.yml --repo link-seek/tailnet -f ip=100.91.222.51 -f confirm=yes
```

2）临时入网（高频、在调用方 job 内）：

```yaml
- uses: link-seek/tailnet@main
  with:
    ts_api_key: ${{ secrets.TS_API_KEY }}
    hostname_prefix: ci-talos-prod
```

3）节点静态配置：不放这里，继续在各机器层仓（`talos/nodes.yaml`、`talos/patches/extension-tailscale.yaml`、`tailscale-auth.enc.yaml`）。

## 现状（2026-12）

- ACL 正本已纳管 Terraform：`tailscale_acl.policy` = `acl/policy.hujson`，纳管后 `plan` = `No changes`。
- 设备 tag 由 `terraform/device_tags.tf` 声明 10 台稳定设备（`tag:hw` ops / `tag:oci` A 集群节点 / `tag:pc` 个人设备）；ephemeral CI 设备与无稳定角色的手机会被排除。
- 路由：当前所有设备 `advertisedRoutes=[] / enabledRoutes=[]`，无 subnet router，故未声明；需要时加 `tailscale_device_subnet_routes`。
- 旧的 `acl-apply` / `acl-verify` / `devices` / `tailscale-acl` / `selftest-*` / `check` 已退役（官方组件 + 单一 Terraform 入口替代，避免双写入口）。
- 设备删除/清理的最佳实践见 `docs/cleanup.md`。
- 待办：把 `talos-prod` / `talos-ops` / `infra` 的调用方切到本仓（`retag-tailnet.sh`、删 `talos-tailnet-list.yml` 与 `tailnet-device-gc.yml`），最后退役 `infra` 的 ts-* 流程。
