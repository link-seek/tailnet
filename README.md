# link-seek/tailnet

Tailscale/tailnet 的**控制面唯一源**：ACL 正本、设备/路由/tag 操作、CI 临时入网 action。

## 边界

| 东西 | 归属 |
|---|---|
| ACL 正本 `acl/policy.hujson`、设备 tag、路由审批、设备清理 | **本仓**（唯一写入口） |
| 每台节点的入网配置（hostname、extension、encrypted auth key） | 各自机器层仓（`talos-prod` / `talos-ops`） |
| 消费式“临时加入 tailnet”（GitHub Actions job） | 调用本仓的 composite action `action.yml` |

## 凭据

- 用 org secrets（visibility=all）：`TS_API_KEY`；需要 OAuth 换 token 的场景用 `TS_OAUTH_CREDENTIALS`
- 本仓不落地长期密钥到 git

## 工作流

| 文件 | 触发 | 用途 |
|---|---|---|
| `.github/workflows/acl-verify.yml` | dispatch | 只读：控制台 ACL vs `acl/policy.hujson` 比对 + 设备 tag 列表 |
| `.github/workflows/acl-apply.yml` | dispatch（environment `tailnet-prod` 审批 + `confirm=yes`） | 写：`apply` / `tag-device` / `delete-device` / `approve-routes` |
| `.github/workflows/check.yml` | PR / push main | ACL 可解析 + 脚本语法 |
| `action.yml` | 被其它仓 `uses:` 调用 | 现签 ephemeral key 并加入 tailnet（同一 job 后续 steps 可联网） |

业务逻辑在 `acl/run-mode.sh`（无网络依赖的纯逻辑在 `acl/ts-acl.py`，可在本地跑）。

## 其它仓怎么用

1）控制面（低频、写）：跨仓 dispatch（需人/AI 的 PAT，默认 `GITHUB_TOKEN` 不能跨仓）：

```bash
gh workflow run acl-verify.yml --repo link-seek/tailnet
gh workflow run acl-apply.yml --repo link-seek/tailnet \
  -f mode=tag-device -f device=talos-abc -f tags=tag:oci -f confirm=yes
```

2）临时入网（高频、在调用方 job 内）：

```yaml
- uses: link-seek/tailnet@main
  with:
    ts_api_key: ${{ secrets.TS_API_KEY }}
    hostname_prefix: ci-talos-prod
```
（composite action 不借用被调用仓 secrets；调用方用自己的 org secret 或传入）

3）节点静态配置：不放这里，继续在各机器层仓（`talos/nodes.yaml`、`talos/patches/extension-tailscale.yaml`、`tailscale-auth.enc.yaml`）。

## 迁移状态（2026-12）

- ✅ routes-report（run 51745659572）：当前所有设备 `advertisedRoutes=[] / enabledRoutes=[]`，无 subnet router；因此暂无路由需要声明（之后如有广播路由，再用官方 Terraform `tailscale_device_subnet_routes` 声明）

- ✅ 2026-12-25 `acl-verify` run 51722394021：**仓里的 policy.hujson 与控制台一致（in sync）**；实际 tag 现状 = `tag:pc`（个人设备）/ `tag:hw`（ops）/ `tag:oci`（A 集群节点）；`talos-prod/docs/tailnet-naming.md` 里的 `kb-node/lifeboat/infra` 是过期文档

- 本仓的 `acl/policy.hujson` 从 `link-seek/infra` 复制，当前先只用作 **verify**；`acl-apply` 在 `infra/ts-acl-apply` 退役前不要对生产 ACL 执行（避免两个写入口）。
- 计划：verify 确认一致 → 其它仓改指向本仓（`talos-prod/talos/scripts/retag-tailnet.sh`、删除 talos-ops 的 `tailnet-device-gc.yml`、删 `talos-prod/talos-tailnet-list.yml`）→ 最后退役 `infra` 的 ts-* 流程。
- TODO：`acl/policy.hujson` 的 tag 口径（hw/ali/oci/github/pc）与 `talos-prod/docs/tailnet-naming.md`（kb-node/lifeboat/infra）不一致，需用 verify 结果决定以哪边为准。
