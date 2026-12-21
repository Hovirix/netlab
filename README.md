<div align="center">

# HX Net Lab

**Network-as-code for a reproducible [OpenWrt](https://openwrt.org/) router firmware.**

[![Release](https://img.shields.io/github/v/release/Hovirix/netlab?label=release)](https://github.com/Hovirix/netlab/releases)
[![Check](https://github.com/Hovirix/netlab/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/Hovirix/netlab/actions/workflows/check.yml)
[![OpenWrt](https://img.shields.io/badge/OpenWrt-25.12.6-blue?logo=openwrt)](https://downloads.openwrt.org/releases/25.12.6/)

</div>

HX Net Lab defines the homelab network from a small declarative configuration. Network policy, services, and firmware are rendered from code, validated, and built into a reproducible OpenWrt image.

______________________________________________________________________

## Contents

- [Architecture](#architecture)
- [Design Principles](#design-principles)
- [Network](#network)
- [Configuration](#configuration)
- [Repository](#repository)
- [Operations](#operations)
- [Security](#security)
- [Recovery](#recovery)
- [License](#license)

## Architecture

```mermaid
flowchart LR
    config[config/router.yaml] --> render[Gomplate]
    secrets[config/secrets.sops.yaml] --> render

    render --> files[OpenWrt Configuration]
    files --> validate[Validation]
    validate --> builder[OpenWrt ImageBuilder]
    builder --> firmware[Firmware]
    firmware --> router[OpenWrt Router]
```

## Design Principles

| Principle | What it means here |
| ------------------------- | --------------------------------------------------------------------------------------- |
| Infrastructure as Code | Network configuration is versioned and reproducible. |
| Declarative Configuration | Desired network state is defined in YAML rather than configured manually. |
| Default Deny | Network access is blocked unless explicitly allowed. |
| Secrets Management | [SOPS](https://github.com/getsops/sops) keeps sensitive configuration encrypted in Git. |
| Automated Operations | [Task](https://taskfile.dev/) provides repeatable build and deployment workflows. |

## Network

| Layer | Technology | Role |
| ------------ | -------------------------------------------------------------- | --------------------------------- |
| Router | [OpenWrt](https://openwrt.org/) | Network control plane |
| Segmentation | VLANs | Network isolation |
| Firewall | OpenWrt Firewall | Routing policy and access control |
| Remote administration | [Tailscale](https://tailscale.com/) | Router and AdGuard Home access |
| DNS | [AdGuard Home](https://adguard.com/adguard-home/overview.html) | DNS and filtering |
| DHCP | [dnsmasq](https://thekelleys.org.uk/dnsmasq/doc.html) | Address allocation |
| Wireless | OpenWrt | Wi-Fi networks |

The complete topology, VLANs, firewall policy, DHCP, wireless configuration, and router services are declared in [`config/router.yaml`](config/router.yaml).

## Configuration

| Source | Purpose |
| ------------------------------------------------------ | ------------------------------------------------------------------------- |
| [`config/router.yaml`](config/router.yaml) | Network and firmware desired state |
| [`config/secrets.sops.yaml`](config/secrets.sops.yaml) | Encrypted runtime secrets |
| [`templates/`](templates/) | [Gomplate](https://docs.gomplate.ca/) templates for OpenWrt configuration |

The configuration model and encrypted secrets are rendered into an OpenWrt filesystem overlay, validated, and passed to [OpenWrt ImageBuilder](https://openwrt.org/docs/guide-user/additional-software/imagebuilder) to produce the firmware.

## Repository

```text
.
├── config/             # Network model and encrypted secrets
├── templates/          # OpenWrt configuration templates
├── scripts/            # Build and deployment implementation
├── keys/               # Public verification keys
├── .github/workflows/  # CI and update automation
├── Taskfile.yml        # Operational interface
├── flake.nix           # Development environment
└── AGENTS.md           # Architecture and agent context
```

Network state is declared as code rather than duplicated in static documentation. `AGENTS.md` and AI agent skills provide queryable architecture, operational, and recovery knowledge when needed.

## Operations

[Task](https://taskfile.dev/) is the primary operational interface.

```bash
task             # List available commands
task check       # Run static checks and lint
task build       # Render, validate, and build firmware
task deploy      # Build and flash the router
task update      # Update OpenWrt build metadata
task clean       # Remove generated build state
```

A reproducible development environment is provided through [Nix](https://nixos.org/):

```bash
nix develop
```

CI builds the image with `tests/fixtures/secrets.yaml` instead of SOPS secrets. Reproduce locally with `CI=true task build` inside the development shell. These images contain public test credentials: **never deploy them**. CI does not upload firmware.

Rendering, validation, firmware generation, deployment, and recovery are automated to keep changes and incident recovery fast and repeatable. AI agent context and domain-specific skills provide queryable knowledge to inspect network policy, diagnose incidents, and guide the appropriate recovery workflow.

### WAN travel mode

Run these commands on the router over SSH from management VLAN 10. Switching uplinks can interrupt Tailscale.

```sh
wan-mode travel   # Use untagged IPv4 DHCP on the WAN port
wan-mode home     # Restore Iliad DHCPv6 and MAP-E
wan-mode status   # Show the saved mode and live interface states
```

Home is the fresh-install default. The selected mode survives reboot, and you can select either mode before connecting the upstream Ethernet cable. In home mode, MAP-E starts once DHCPv6 provides a matching delegated prefix.

### Tailscale first boot

1. In your tailnet, create a router tag (for example `tag:openwrt`). Grant only your admins TCP ports `22`, `443`, and `3000` to that tag. Remove any broader grants that apply to it.
1. Generate a short-lived, non-ephemeral Tailscale auth key with that tag. If device approval is enabled, generate a pre-approved key. Run `sops edit config/secrets.sops.yaml` and save it as `tailscale.auth_key`. A production build requires this key.
1. Build and flash from wired management VLAN 10 with `task deploy`, or flash the image built with `task build`. On boot, `tailscale-enroll` uses the embedded key and retries if the network is unavailable. No login or command on the router is required.

Find the router's Tailscale IPv4 address in the tailnet Machines page and use port `3000` for AdGuard Home. Ordinary reboots keep the router enrolled. Each clean flash creates a new tailnet device and needs a valid key; use a fresh single-use key for each image, or a reusable key if you need to flash the same image more than once.

The auth key is readable from the firmware image even after the service removes it from the router's live filesystem. Keep production firmware and build artifacts private.

### Router filesystem metrics

The existing ucode exporter exposes `node_filesystem_size_bytes`, `node_filesystem_avail_bytes`, and `node_filesystem_readonly` for `/overlay` only. On the GL-MT6000 this is the writable F2FS filesystem on `/dev/loop0`; `/` is a duplicate overlay view, `/rom` is firmware, and `/tmp` and `/dev` are RAM.

The collector uses native `statvfs()` through an empty, read-only jail-mounted directory. Read-only status comes from the host mount table, not the jail's bind-mount flags. Missing storage or failed statistics make `node_scrape_collector_success{collector="filesystem"}` zero instead of reporting fabricated values.

After an approved deployment, compare size and available bytes against `df -k /overlay` (multiply its 1K-block values by 1024), and read-only status against `/proc/mounts`. Scrape the existing endpoint from an authorized monitoring host; no additional port or firewall rule is needed.

## Security

- Router input and inter-network forwarding follow a default-deny model.
- VLANs have internet access and local DNS but cannot forward traffic to each other. Use Tailscale on the destination devices for service access.
- Firewall access is declared with explicit source, destination, protocol, and port rules.
- The router's tailnet access is limited to SSH, HTTPS, and the AdGuard Home UI. It offers no tailnet DNS, subnet routes, or exit node.
- SSH password authentication is disabled.
- Secrets remain encrypted with SOPS in Git.
- CI operates without runtime secrets.
- Generated and decrypted build state remains outside version control.

## Recovery

- Network state is reproducible from Git.
- Encrypted secrets provide the runtime state required for a complete rebuild.
- `task build` recreates the router firmware from the declared configuration.
- `task deploy` flashes the generated firmware and reapplies the declared state.
- AI agent skills provide queryable recovery procedures instead of static runbooks.

## License

Distributed under the [MIT License](LICENSE).
