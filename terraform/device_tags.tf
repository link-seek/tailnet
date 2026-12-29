# 设备 tag 的声明式归属（官方 provider）。设备本身自注册；这里只声明“已存在设备应有的 tag”。
# 排除：ephemeral CI 设备（ci-*/ci-tn-* 自动回收）、个人手机（无稳定角色）。
locals {
  device_tags = {
    "ops-hw-cn9-cp1" = ["tag:hw"]
    "talos-ali-sz" = ["tag:oci"]
    "talos-dxp-hrb" = ["tag:oci"]
    "talos-edk-lpt" = ["tag:oci"]
    "talos-hw21" = ["tag:oci"]
    "talos-hw41" = ["tag:oci"]
    "talos-poc-cp" = ["tag:oci"]
    "talos-poc-worker" = ["tag:oci"]
    "mesh-xyc-pc" = ["tag:pc"]
    "mesh-yx-mac" = ["tag:pc"]
    "mesh-yx-wsl" = ["tag:pc"]
  }
}

data "tailscale_device" "devices" {
  for_each = local.device_tags

  hostname = each.key
  wait_for = "30s"
}

resource "tailscale_device_tags" "devices" {
  for_each = local.device_tags

  device_id = data.tailscale_device.devices[each.key].node_id
  tags      = each.value
}

# 路由：当前所有设备 advertised/enabled routes 均为空（routes-report run 51745659572），
# 因此不做声明。若以后有设备广播子网/exit node，再加：
# resource "tailscale_device_subnet_routes" "router" {
#   device_id = data.tailscale_device.devices["talos-poc-cp"].node_id
#   routes    = ["192.168.1.0/24"]
# }
