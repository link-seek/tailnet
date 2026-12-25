#!/usr/bin/env bash
# 唯一命令式操作：删除 tailnet 设备（官方 Terraform provider 没有删除资源）。
#
# 安全策略（fail-closed）：
#   1) confirm=yes
#   2) tailnet IP 精确匹配且唯一
#   3) 设备必须 offline（connectedToControl is False）
#   4) 删除后回读，必须 GONE
set -euo pipefail
API="https://api.tailscale.com/api/v2"
IP="${DEVICE_IP:-}"
[ "${CONFIRM:-}" = "yes" ] || { echo "拒绝：需要 confirm=yes"; exit 1; }
[ -n "$IP" ] || { echo "拒绝：需要 DEVICE_IP（tailnet IP）"; exit 1; }
echo "::add-mask::${TS_API_KEY:-}"
api_out() { curl -sS -m 30 -o /tmp/out.json -w '%{http_code}' -H 'Accept: application/json' -u "$TS_API_KEY:" -H 'Content-Type: application/json' "$@"; }

CODE="$(api_out "$API/tailnet/-/devices")"
[ "$CODE" = 200 ] || { echo "GET devices HTTP $CODE: $(head -c 300 /tmp/out.json)"; exit 1; }

echo "--- 命中的设备（精确 IP） ---"
IP="$IP" python3 - <<'PY'
import json, os
devs = (json.load(open("/tmp/out.json")).get("devices") or [])
ip = os.environ["IP"]
for d in devs:
    if ip in (d.get("addresses") or []):
        print(f"{d.get('hostname')}  {','.join(d.get('addresses') or [])}  tags={','.join(d.get('tags') or []) or '-'}  online={bool(d.get('connectedToControl'))}")
PY

DID="$(IP="$IP" python3 - <<'PY'
import json, os, sys
devs = (json.load(open("/tmp/out.json")).get("devices") or [])
ip = os.environ["IP"]
hit = [d for d in devs if ip in (d.get("addresses") or [])]
if len(hit) != 1:
    sys.exit(f"拒绝：ip={ip} 匹配到 {len(hit)} 台（要求唯一）")
if hit[0].get("connectedToControl") is not False:
    sys.exit(f"拒绝：{hit[0].get('hostname')} 在线或状态未知，不删在线设备")
print(hit[0]["id"])
PY
)"

echo "删除设备 id=$DID（ip=$IP）..."
CODE="$(curl -sS -m 30 -o /tmp/out.json -w '%{http_code}' -H 'Accept: application/json' -u "$TS_API_KEY:" -X DELETE "$API/device/$DID")"
echo "DELETE HTTP: $CODE  body: $(head -c 300 /tmp/out.json)"
[ "$CODE" = 200 ] || { echo "FAIL: DELETE 未成功"; exit 1; }

echo "--- 删除后回读 ---"
CODE="$(api_out "$API/tailnet/-/devices")"
[ "$CODE" = 200 ] || { echo "GET devices HTTP $CODE"; exit 1; }
IP="$IP" python3 - <<'PY' > /tmp/del-check.txt
import json, os, sys
devs = json.load(open("/tmp/out.json")).get("devices")
assert isinstance(devs, list), "取数异常（devices 非 list）"
ip = os.environ["IP"]
print("STILL" if [d for d in devs if ip in (d.get("addresses") or [])] else "GONE")
PY
grep -qx GONE /tmp/del-check.txt && echo "DELETED-OK: $IP 已清" || { echo "FAIL: 设备仍在"; exit 1; }
