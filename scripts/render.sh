#!/usr/bin/env bash
set -euo pipefail

rm -rf "${BUILD_DIR:?}/generated" "${OVERLAY_DIR:?}"
install -d -m 700 "$BUILD_DIR" "$OVERLAY_DIR/etc/tailscale"

gomplate \
  --datasource config=config/router.yaml \
  --datasource secrets=stdin:///secrets.yaml \
  --input-dir templates \
  --output-map '{{ env.Getenv "OVERLAY_DIR" }}/{{ strings.TrimSuffix ".tmpl" .in }}'

key_file="$OVERLAY_DIR/etc/tailscale/auth.key"
if [ ! -s "$key_file" ]; then
  printf 'Error: set tailscale.auth_key in the SOPS secrets to a Tailscale pre-auth key.\n' >&2
  exit 1
fi
chmod 600 "$key_file"

chmod 700 "$OVERLAY_DIR/etc/uci-defaults/98-observability" "$OVERLAY_DIR/etc/uci-defaults/99-service"
chmod 755 "$OVERLAY_DIR/etc/init.d/tailscale-enroll" "$OVERLAY_DIR/usr/libexec/tailscale-enroll"
chmod 755 "$OVERLAY_DIR/usr/sbin/wan-mode"
