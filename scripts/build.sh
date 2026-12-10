#!/usr/bin/env bash
set -euo pipefail

downloads_dir="${DOWNLOADS_DIR:?}"
imagebuilder_dir="${BUILD_DIR:?}/imagebuilder"
artifacts_dir="${ARTIFACTS_DIR:?}"
overlay_dir="${OVERLAY_DIR:?}"

config_datasource="config=config/router.yaml"

openwrt_version="$(gomplate --datasource "$config_datasource" --in '{{ (ds "config").build.openwrt_version }}')"
target="$(gomplate --datasource "$config_datasource" --in '{{ (ds "config").build.target }}')"
subtarget="$(gomplate --datasource "$config_datasource" --in '{{ (ds "config").build.subtarget }}')"
profile="$(gomplate --datasource "$config_datasource" --in '{{ (ds "config").build.profile }}')"
# shellcheck disable=SC2016 # $pkg belongs to Gomplate, not Bash.
packages="$(gomplate --datasource "$config_datasource" --in '{{ range $pkg := (ds "config").build.packages }}{{ $pkg }} {{ end }}')"
packages="${packages% }"
expected_hash="$(gomplate --datasource "$config_datasource" --in '{{ (ds "config").build.imagebuilder_hash }}')"

imagebuilder="openwrt-imagebuilder-$openwrt_version-$target-$subtarget.Linux-x86_64"
archive="$imagebuilder.tar.zst"
archive_url="releases/$openwrt_version/targets/$target/$subtarget/$archive"
archive_path="$downloads_dir/$archive"

artifact_name="openwrt-$openwrt_version-$target-$subtarget-$profile-squashfs-sysupgrade.bin"
artifact_path="$imagebuilder_dir/bin/targets/$target/$subtarget/$artifact_name"
manifest_path="${artifact_path%-squashfs-sysupgrade.bin}.manifest"

trap 'rm -f "$archive_path.tmp" "$BUILD_DIR/.rootfs" "$BUILD_DIR/.rootfs-list"' EXIT

fetch_archive() {
  printf 'Downloading ImageBuilder archive: %s\n' "$1"
  curl \
    --fail \
    --location \
    --silent \
    --show-error \
    --connect-timeout 10 \
    --max-time 90 \
    "$1" \
    --output "$archive_path.tmp"
}

download_archive() {
  rm -f "$archive_path.tmp"
  if ! fetch_archive "https://downloads.openwrt.org/$archive_url"; then
    printf 'OpenWrt download failed; trying the USTC mirror.\n' >&2
    rm -f "$archive_path.tmp"
    fetch_archive "https://mirrors.ustc.edu.cn/openwrt/$archive_url"
  fi

  local actual_hash
  actual_hash="$(nix hash file "$archive_path.tmp")"
  if [ "$actual_hash" != "$expected_hash" ]; then
    printf 'Error: ImageBuilder hash mismatch\nExpected: %s\nActual:   %s\n' \
      "$expected_hash" "$actual_hash" >&2
    return 1
  fi

  mv "$archive_path.tmp" "$archive_path"
}

verify_archive() {
  if [ ! -f "$archive_path" ]; then
    return 1
  fi

  [ "$(nix hash file "$archive_path")" = "$expected_hash" ]
}

verify_overlay() {
  for file in \
    etc/config/network \
    etc/config/dhcp \
    etc/config/firewall \
    etc/config/wireless \
    etc/config/dropbear \
    etc/config/prometheus-node-exporter-ucode \
    etc/dropbear/authorized_keys \
    etc/adguardhome/adguardhome.yaml \
    etc/init.d/tailscale-enroll \
    etc/rc.d/S81tailscale-enroll \
    etc/tailscale/auth.key \
    etc/uci-defaults/98-observability \
    etc/uci-defaults/99-service \
    usr/libexec/tailscale-enroll \
    usr/share/ucode/node-exporter/lib/router.uc \
    usr/share/ucode/node-exporter/lib/filesystem.uc; do

    if ! grep -Fxq "squashfs-root/$file" "$BUILD_DIR/.rootfs-list"; then
      printf 'Error: sysupgrade image is missing overlay file: %s\n' "$file" >&2
      exit 1
    fi
  done
}

if [ "${1:-}" != --download-only ] && [ ! -d "$overlay_dir" ]; then
  printf 'Error: rendered overlay not found: %s\n' "$overlay_dir" >&2
  exit 1
fi

mkdir -p "$downloads_dir"

if verify_archive; then
  printf 'Using verified ImageBuilder archive: %s\n' "$archive_path"
else
  rm -f "$archive_path"
  download_archive
fi

if [ "${1:-}" = --download-only ]; then
  exit 0
fi

rm -rf "$imagebuilder_dir"
mkdir -p "$imagebuilder_dir"

tar \
  --zstd \
  -xf "$archive_path" \
  --strip-components=1 \
  -C "$imagebuilder_dir"

make -C "$imagebuilder_dir" image \
  PROFILE="$profile" \
  PACKAGES="$packages" \
  FILES="$overlay_dir"

if [ ! -f "$artifact_path" ]; then
  printf 'Error: build completed but expected artifact was not produced: %s\n' \
    "$artifact_path" >&2
  exit 1
fi

if [ ! -s "$manifest_path" ]; then
  printf 'Error: build did not produce a nonempty package manifest: %s\n' \
    "$manifest_path" >&2
  exit 1
fi

if ! tar \
  -xOf "$artifact_path" \
  "sysupgrade-$profile/root" \
  >"$BUILD_DIR/.rootfs"; then

  printf 'Error: failed to extract root filesystem from: %s\n' \
    "$artifact_path" >&2
  exit 1
fi

unsquashfs="$imagebuilder_dir/staging_dir/host/bin/unsquashfs4"

if [ ! -x "$unsquashfs" ]; then
  printf 'Error: unsquashfs tool not found: %s\n' "$unsquashfs" >&2
  exit 1
fi

"$unsquashfs" -l "$BUILD_DIR/.rootfs" >"$BUILD_DIR/.rootfs-list"

verify_overlay

rm -rf "$artifacts_dir"
mkdir -p "$artifacts_dir"
chmod 700 "$artifacts_dir"

install \
  -m 600 \
  "$artifact_path" \
  "$artifacts_dir/$artifact_name"

install -m 600 "$manifest_path" "$artifacts_dir/${artifact_name%.bin}.manifest"

printf 'Build complete. Artifact: %s/%s\n' \
  "$artifacts_dir" "$artifact_name"
