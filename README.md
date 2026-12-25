# link-seek/tailnet

Tailscale/tailnet 的**控制面唯一源**：ACL 正本 + 设备 tag/路由全部声明式；另有一个「删设备」命令式入口（官方没有声明式删除）。

## 边界

| 东西 | 归属 |
|---|---|
| ACL 正本 `acl/policy.hujson` | **本仓**（`tailscale_acl` 资源负责送到控制面） |
| 设备 tag、路由批准 | **本仓** `terraform/`（官方 `tailscale/tailscale` provider） |
| 删除设备 | **本仓** `delete-device.yml`（唯一命令式） |
| 每台节点的入网配置（hostname、extension、auth key） | 各自机器层仓（`talos-prod` / `talos-ops`） |
| CI 临时加入 tailnet | 各调用方仓直接用官方 `tailscale/github-action` + org `TS_OAUTH_CREDENTIALS`（本仓不再提供 action） |
| `infra` 仓的 `ts-*` 流程 | 有意保留（不动），见文末「例外」 |

## 怎么改东西（声明式）

改 `acl/policy.hujson` 或 `terraform/*.tf` → **PR**（自动 `terraform plan`，plan 阶段会连 API 校验 policy，含 `tests` 段）→ **合并** → push main 自动 `apply`（environment `tailnet-prod` 审批一次）。

- ACL 与设备 tag/路由在**同一个 plan/apply** 里收敛，一个 `plan` 看全部漂移。
- 控制台被旁路修改 → 下一次 `plan` 会显示 ACL drift，`apply` 以 git 为准收敛。
- 首次纳管已完成：`terraform import`（只读拉取现网 ACL 进 state），随后 `plan` = `No changes`。
- destroy 是 provider 的 no-op（不动 ACL），除非显式 `reset_acl_on_destroy = true`。
- 设备重装（同名新 node）会表现为 `tailscale_device_tags` 的 node_id 变化，apply 自动补 tag，不再需要「重装后手动 retag」。

## 工作流

| 文件 | 触发 | 用途 |
|---|---|---|
| `.github/workflows/tailnet.yml` | PR / push main / dispatch(`plan`\|`apply`) | **唯一声明式入口**：ACL + 设备 tag/路由 |
| `.github/workflows/delete-device.yml` | dispatch（environment `tailnet-prod` 审批 + `confirm=yes`） | **唯一命令式**：删除离线残留设备 |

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

2）CI 临时入网（在各调用方 job 内，用官方 action，ephemeral 自动回收）：

```yaml
- name: OAuth 凭据解析（org secret TS_OAUTH_CREDENTIALS 是 JSON{client_id,client_secret}）
  id: oauth
  env: {CRED: '${{ secrets.TS_OAUTH_CREDENTIALS }}'}
  run: |
    set -euo pipefail
    CID="$(CRED="$CRED" python3 -c 'import json,os;print(json.loads(os.environ["CRED"])["client_id"])')"
    SEC="$(CRED="$CRED" python3 -c 'import json,os;print(json.loads(os.environ["CRED"])["client_secret"])')"
    echo "::add-mask::$CID"; echo "::add-mask::$SEC"
    echo "cid=$CID" >> "$GITHUB_OUTPUT"; echo "sec=$SEC" >> "$GITHUB_OUTPUT"
- uses: tailscale/github-action@v4.4.0
  with:
    oauth-client-id: ${{ steps.oauth.outputs.cid }}
    oauth-secret: ${{ steps.oauth.outputs.sec }}
    tags: tag:github
    hostname: ci-${{ github.run_id }}
```

3）节点静态配置：不放这里，继续在各机器层仓（`talos/nodes.yaml`、`talos/patches/extension-tailscale.yaml`、`tailscale-auth.enc.yaml`）。

4）看设备现状（tags / advertised / enabled routes）：不需要单独 workflow，`tailnet.yml` 的 `plan` job 每次都会在日志里打印一份（`设备现状` 步骤）。本地持有 `TS_API_KEY` 时也可直接 `curl -u "$TS_API_KEY:" .../tailnet/-/devices`。

## 现状（2026-12）

- ACL 正本已纳管 Terraform：`tailscale_acl.policy` = `acl/policy.hujson`，纳管后 `plan` = `No changes`。
- 设备 tag 由 `terraform/device_tags.tf` 声明 10 台稳定设备（`tag:hw` ops / `tag:oci` A 集群节点 / `tag:pc` 个人设备）；ephemeral CI 设备与无稳定角色的手机会被排除。
- 路由：当前所有设备 `advertisedRoutes=[] / enabledRoutes=[]`，无 subnet router，故未声明；需要时加 `tailscale_device_subnet_routes`。
- 已退役（本仓内）：`acl-apply` / `acl-verify` / `devices` / `tailscale-acl` / `selftest-*` / `check` / `routes-report`（诊断并入 `tailnet.yml` 的 plan 输出），以及 composite `action.yml`（跨仓无调用方；CI 入网改官方 action）。
- 设备删除/清理的最佳实践见 `docs/cleanup.md`。

## 例外：`infra` 仓的 `ts-*` 暂不迁移

`infra` 的 `ts-acl-apply.yml` / `ts-mint.yml` / `ts-cleanup.yml` 有意保留不动（用户决定）。影响：

- `ts-acl-apply` 仍是**第二个 ACL 写入口**（手动 dispatch + confirm）。本仓 PR 的 `plan` 每次都会跑，因此旁路写入会以 drift 形式被看见，`apply` 即以 git 为准收敛。
- `ts-mint` 是第二个 key 签发入口（GPG 加密投递，一次一签），与官方 action 并存。
- `ts-cleanup` 只清 `ci-infra-*` / `img-*` 且默认 dry-run，与本仓 `delete-device` 不冲突。

## 待办

- 调用方切换（仅 `talos-prod` / `talos-ops`）：`talos-prod` 删 `talos/scripts/retag-tailnet.sh` 与 `talos-tailnet-list.yml`（tag 由 Terraform 收敛、routes 用上面的诊断命令）；`talos-ops` 删 `tailnet-device-gc.yml`（改本仓 `delete-device.yml`）。
