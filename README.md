# AyhanX-Tunnel

Clean-room reverse tunnel panel implementation - GRE + FRP
Free, open, no license gating. No callbacks to pdnczone, no telemetry.

## What it does
- Creates a GRE (Layer 3) tunnel between an Iran public server and foreign servers
- Runs FRP reverse proxy to expose local services through the tunnel
- Web panel for status, restart, and configuration
- Systemd unit files for auto-start on boot

## Quick install
```bash
bash <(curl -fsSL https://raw.githubusercontent.com/AyhanMansur/ayhanx-tunnel/main/ayhanx-tunnel.sh) setup
```

## Components
| Component | Description |
|---|---|
| ayhanx-tunnel | Bash main script - setup, status, restart |
| ayhanx-panel | Python3 web panel (port 7777) - status dashboard, restart, login |
| frps | FRP server - runs on Iran side |
| frpc | FRP client - runs on foreign side |
| GRE | Layer 3 tunnel - endpoint linking |

## Roles
- Iran: runs frps (FRP server) + web panel + GRE interface
- Foreign: runs frpc (FRP client) + your services exposed through tunnel

## Features
- Interactive setup (ayhanx-tunnel setup) or non-interactive mode
- GRE tunnel up/down via systemctl
- Panel at http://<server-ip>:7777 (login with generated password)
- Restart tunnel: ayhanx-tunnel restart
- Status: ayhanx-tunnel status

## Design goals
- Zero telemetry, zero callbacks to external services
- Clean-room implementation; no copyrighted code from other projects
- Config-driven: edit /etc/ayhanx-tunnel/config.env for custom ports/tokens
- All software open source (Bash + Python stdlib + FRP MIT)
- Work on amd64 / arm64 Linux with systemd

## Docs
- /etc/ayhanx-tunnel/config.env - runtime config
- ayhanx-tunnel script - setup | status | restart | gre-up | gre-down | version
- Panel - login page; dashboard shows GRE, frps, frpc status

