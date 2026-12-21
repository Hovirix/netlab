#!/usr/bin/env bash
set -euo pipefail

config_dir="${OVERLAY_DIR:?}/etc/config"

for config in network dhcp firewall wireless dropbear prometheus-node-exporter-ucode; do
  uci -c "$config_dir" -q show "$config" >/dev/null
done

test -s "$OVERLAY_DIR/etc/adguardhome/adguardhome.yaml"
test -s "$OVERLAY_DIR/etc/dropbear/authorized_keys"
test -x "$OVERLAY_DIR/etc/uci-defaults/99-service"
test -x "$OVERLAY_DIR/etc/uci-defaults/98-observability"
sh -n "$OVERLAY_DIR/etc/uci-defaults/98-observability"
test -x "$OVERLAY_DIR/etc/init.d/tailscale-enroll"
test -x "$OVERLAY_DIR/usr/libexec/tailscale-enroll"
sh -n "$OVERLAY_DIR/etc/init.d/tailscale-enroll"
sh -n "$OVERLAY_DIR/usr/libexec/tailscale-enroll"
test -x "$OVERLAY_DIR/usr/sbin/wan-mode"
sh -n "$OVERLAY_DIR/usr/sbin/wan-mode"
sh -n "$OVERLAY_DIR/etc/hotplug.d/iface/90-wan-map"
test -s "$OVERLAY_DIR/usr/share/ucode/node-exporter/lib/router.uc"
test -s "$OVERLAY_DIR/usr/share/ucode/node-exporter/lib/filesystem.uc"
