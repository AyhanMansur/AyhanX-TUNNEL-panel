#!/usr/bin/env bash
# AyhanX-Tunnel Installer
# Usage: bash install.sh [iran|foreign]
set -euo pipefail

VERSION="1.1.0"
INSTALL_DIR="/usr/local/bin"
CONFIG_DIR="/etc/ayhanx-tunnel"
LOG_DIR="/var/log/ayhanx-tunnel"
FRP_VERSION="0.71.0"

CYAN='\033[0;36m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'
NC='\033[0m'; BOLD='\033[1m'

die()   { echo -e "${RED}Error:${NC} $*" >&2; exit 1; }
info()  { echo -e "${CYAN}[*]${NC} $*"; }
ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
warn()  { echo -e "${YELLOW}[!]${NC} $*"; }
need_root() { [[ ${EUID:-$(id -u)} -eq 0 ]] || die "Run as root (sudo)."; }

show_banner() {
    cat <<'BANNER'

                               ▄▄▄▀▀▀█                                                     ▄▄▄▀▀▀█                                                             ▄▄▄▀▀▀█
                               █   █                                                       █   █                                                               █   █ 
  ▄▀▀▒▀▀▄█▄▄▄▄▄   ▀▄█   ▄▄▀    █ ░ █            ▄▀▀▒▀▀▄█▄▄▄▄▄   ▀▄▄▄▄▄▄▄▀   ▄▄▄▀    ▀▄▄▄   █ ░ █▄▄▄    ▀▄▄▄ ▄▄▄▀     ▀▄▄▄▄▄▄▄▀     ▀▄▄▄▄▄▄▄▀     ▄▀▀█▀▀█▀▄▄    █ ░ █ 
 █ ░ █   ░█▓██   ██▓█   ███▄▄  █░▒░█           █ ░ █   ░█▓██   ██▓██▀██▓██  ██▓██  ██▓██   █░▒░▀▓█▀▀  ██▓██ ██▓██   ██▓██▀██▓██   ██▓██▀██▓██   █ ░▒█  ▒█▓█░   █░▒░█ 
█░▒░█    █▓▒▓█  █▓▒▓     ▓▒▓█  █▒▓▒▄▀▀▓▄▄▄■▄  █░▒░█    █▓▒▓█  █▓▒▓     ▓▒▓█   ▓▒▓▌▐▓▒▓     █▒▓▒██░█  █▓▒▓     ▓▒▓█ █▓▒▓     ▓▒▓█ █▓▒▓     ▓▒▓█ █▒░▒░   ░▓▀▀▀   █▒▓▒█ 
█▒▓▒█    █▒░▒░  █▒░▒▓   ▓▒░▒█  █▓█▓░  ▐▐░▓█▌▌ █▒▓▒█    █▒░▒░  █▒░▒▓   ▓▒░▒█   ▀░▒░▀▒░▀     █▓█▓░▒▀   █▒░▒▓   ▓▒░▒█ █▒░▒▓   ▓▒░▒█ █▒░▒▓   ▓▒░▒█ █▒▓▒█▀■▀▀▀      █▓█▓░ 
█▓█▓█    █░ ░▒  █░ ░▓   ▓░ ░█  █ ░ ▒   █▓▒▓█░ █▓█▓█    █░ ░▒  █░ ░▓   ▓░ ░█  ▓░ ░▌▐░ ░▓    █ ░ ▒░    █░ ░▓   ▓░ ░█ █░ ░▓   ▓░ ░█ █░ ░▓   ▓░ ░█ █▓█▓░    ▄▄■▄   █ ░ ▒ 
 █░▒░ ▄ ▄█ ░ ▓   █ ░▒ ▄ ▒░ ██  █░▒░▓   █▒░░▒▒  █░▒░ ▄ ▄█ ░ ▓  ██ ░░   ░░ ██ ▄▒░ ■  ■ ░▒▄   █░▒░▓▓▄■▄  █ ░▒▄ ▄▒░ █  ██ ░░   ░░ ██ ██ ░░   ░░ ██  █ ░▒▄ ▄▒░░▒▓▌  █░▒░▓ 
   ▀▀▀▀▀  ▀■▄█▄   ▀▄▄▄■▄■░█░█  █▀▀▀    █░▄▄▄▓    ▀▀▀▀▀  ▀■▄█▄ ▄▄▀▄▄   ▄▄▀▄▄ ▄▄▄▀    ▀▄▄▄▄  ■▀▀▀▄▀▀▀▀   ▀▄▄▄▄▄▄▄▀   ▄▄▀▄▄   ▄▄▀▄▄ ▄▄▀▄▄   ▄▄▀▄▄    ▀▄▄▄▄▀▀▀▀    █▀▀▀  
                    ▄▄  █▒█▒█ ▀▀     ■▀▀▀                                                 ▀▀                                                                  ▀▀     
                  ▄▄▀▀▄▄▄▓▄▀█                                                                                                                                        
                   ▀  ▀▀▀▀▀▀
                    AyhanX-Tunnel v${VERSION} — Installer
                    Free · Open · No License Gating · No Telemetry

BANNER
}

TOTAL_STEPS=7
CURRENT_STEP=0

show_progress() {
    local current=$1 total=$2 label="$3"
    local pct=$((current * 100 / total))
    local width=40
    local filled=$((width * current / total))
    local empty=$((width - filled))
    printf "\r${CYAN}[*]${NC} %s [" "$label"
    if [[ $filled -gt 0 ]]; then printf "%0.s#" $(seq 1 "$filled"); fi
    if [[ $empty -gt 0 ]]; then printf "%0.s-" $(seq 1 "$empty"); fi
    printf "${NC}] %d%%" "$pct"
}

step() {
    CURRENT_STEP=$((CURRENT_STEP + 1))
    show_progress "$CURRENT_STEP" "$TOTAL_STEPS" "$1"
    echo
}

save_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/config.env" <<ENVEOF
# AyhanX-Tunnel configuration (generated)
AX_ROLE="${AX_ROLE}"
AX_PUBLIC_IP="${AX_PUBLIC_IP}"
AX_PEER_IP="${AX_PEER_IP}"
AX_GRE_LOCAL="${AX_GRE_LOCAL}"
AX_GRE_PEER="${AX_GRE_PEER}"
AX_IFACE="${AX_IFACE}"
AX_FRP_TOKEN="${AX_FRP_TOKEN}"
AX_FRPS_BIND_PORT="${AX_FRPS_BIND_PORT}"
AX_FRPC_SERVER_ADDR="${AX_FRPC_SERVER_ADDR}"
AX_FRPC_LOCAL_PORT="${AX_FRPC_LOCAL_PORT}"
AX_FRPC_REMOTE_PORT="${AX_FRPC_REMOTE_PORT}"
AX_TUNNEL_NAME="${AX_TUNNEL_NAME}"
AX_PANEL_PORT="${AX_PANEL_PORT}"
AX_PANEL_PASSWORD="${AX_PANEL_PASSWORD}"
ENVEOF
    chmod 600 "$CONFIG_DIR/config.env"
}

detect_arch() {
    case "$(uname -m)" in
        x86_64) echo amd64 ;;
        aarch64|arm64) echo arm64 ;;
        *) die "Unsupported architecture: $(uname -m)" ;;
    esac
}

gen_secret() { head -c 32 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 24; }

fetch_frp() {
    local arch ver tarball tmp dir
    if command -v frps >/dev/null 2>&1 && command -v frpc >/dev/null 2>&1; then
        ok "FRP already installed."; return 0
    fi
    arch=$(detect_arch); ver="$FRP_VERSION"
    tarball="frp_${ver}_linux_${arch}.tar.gz"
    tmp=$(mktemp -d)
    info "Downloading FRP v${ver} (${arch})..."
    curl -fsSL --connect-timeout 15 --max-time 300 "https://github.com/fatedier/frp/releases/download/v${ver}/${tarball}" -o "${tmp}/frp.tar.gz" \
        || die "Download failed. Check internet access to github.com."
    tar -xzf "${tmp}/frp.tar.gz" -C "${tmp}"
    dir="${tmp}/frp_${ver}_linux_${arch}"
    install -m 0755 "${dir}/frps" "${INSTALL_DIR}/frps"
    install -m 0755 "${dir}/frpc" "${INSTALL_DIR}/frpc"
    rm -rf "${tmp}"
    ok "FRP ${ver} installed."
}

write_frps_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/frps.toml" <<FRPEOF
bindPort = ${AX_FRPS_BIND_PORT}
auth.method = "token"
auth.token = "${AX_FRP_TOKEN}"
FRPEOF
    chmod 600 "$CONFIG_DIR/frps.toml"
}

write_frpc_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/frpc.toml" <<FRPEOF
serverAddr = "${AX_FRPC_SERVER_ADDR}"
serverPort = ${AX_FRPS_BIND_PORT}
auth.method = "token"
auth.token = "${AX_FRP_TOKEN}"

[[proxies]]
name = "${AX_TUNNEL_NAME}"
type = "tcp"
localIP = "${AX_FRPC_LOCAL_IP:-127.0.0.1}"
localPort = ${AX_FRPC_LOCAL_PORT}
remotePort = ${AX_FRPC_REMOTE_PORT}
FRPEOF
    chmod 600 "$CONFIG_DIR/frpc.toml"
}

setup_gre() {
    info "Setting up GRE interface ${AX_IFACE}..."
    if ! ip link show dev "${AX_IFACE}" >/dev/null 2>&1; then
        ip tunnel add "${AX_IFACE}" mode gre remote "${AX_PEER_IP}" local "${AX_PUBLIC_IP}" ttl 255
    fi
    ip addr replace "${AX_GRE_LOCAL}/30" dev "${AX_IFACE}" 2>/dev/null || true
    ip link set dev "${AX_IFACE}" mtu 1476 up
    ok "GRE interface ${AX_IFACE} up."
}

write_units() {
    mkdir -p /etc/systemd/system
    cat > /etc/systemd/system/ayhanx-gre.service <<'GREEOF'
[Unit]
Description=AyhanX-Tunnel GRE link
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/ayhanx-tunnel gre-up
ExecStop=/usr/local/bin/ayhanx-tunnel gre-down

[Install]
WantedBy=multi-user.target
GREEOF
    cat > /etc/systemd/system/ayhanx-frps.service <<'FRPEOF'
[Unit]
Description=AyhanX-Tunnel FRP server
After=network-online.target ayhanx-gre.service
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/frps -c /etc/ayhanx-tunnel/frps.toml
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
FRPEOF
    cat > /etc/systemd/system/ayhanx-frpc.service <<'FRPEOF'
[Unit]
Description=AyhanX-Tunnel FRP client
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/frpc -c /etc/ayhanx-tunnel/frpc.toml
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
FRPEOF
    cat > /etc/systemd/system/ayhanx-panel.service <<'PANEOF'
[Unit]
Description=AyhanX-Tunnel web panel
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/bin/env python3 /etc/ayhanx-tunnel/panel.py
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
PANEOF
    systemctl daemon-reload
}

install_panel_script() {
    mkdir -p "$CONFIG_DIR"
    local self_dir
    self_dir="$(dirname "$(readlink -f "$0")")"
    if [[ -f "$self_dir/panel.py" ]]; then
        cp -f "$self_dir/panel.py" "$CONFIG_DIR/panel.py"
        chmod 755 "$CONFIG_DIR/panel.py"
    else
        warn "panel.py not found next to install.sh; panel skipped."
    fi
}

main() {
    need_root

    if [[ $# -lt 1 ]]; then
        show_banner
        echo "Usage: $0 [iran|foreign]"
        exit 1
    fi

    case "$1" in
        iran) ROLE=iran ;;
        foreign) ROLE=foreign ;;
        *) die "Expected iran or foreign, got: $1" ;;
    esac

    show_banner
    echo

    AX_ROLE="$ROLE"

    step "Gathering configuration"
    AX_PUBLIC_IP=$(curl -fsSL --max-time 8 https://api.ipify.org 2>/dev/null || echo "")
    read -r -p "This server's public IP [${AX_PUBLIC_IP}]: " ip_in
    AX_PUBLIC_IP="${ip_in:-${AX_PUBLIC_IP}}"
    read -r -p "Other server's public IP: " AX_PEER_IP
    [[ -n "${AX_PEER_IP}" ]] || die "Peer IP is required."

    if [[ "$AX_ROLE" == iran ]]; then
        AX_GRE_LOCAL="10.10.10.1"; AX_GRE_PEER="10.10.10.2"
        AX_IFACE="axgre1"
        read -r -p "frps bind port [7000]: " p
        AX_FRPS_BIND_PORT="${p:-7000}"
        AX_FRPC_SERVER_ADDR=""; AX_FRPC_LOCAL_PORT=""; AX_FRPC_REMOTE_PORT=""
    else
        AX_GRE_LOCAL="10.10.10.2"; AX_GRE_PEER="10.10.10.1"
        AX_IFACE="axgre2"
        read -r -p "frps bind port on the Iran server [7000]: " p
        AX_FRPS_BIND_PORT="${p:-7000}"
        AX_FRPC_SERVER_ADDR="${AX_PEER_IP}"
        read -r -p "Local service port to expose [22]: " l
        AX_FRPC_LOCAL_PORT="${l:-22}"
        read -r -p "Public port on the Iran server [2222]: " r
        AX_FRPC_REMOTE_PORT="${r:-2222}"
    fi

    AX_TUNNEL_NAME="ax-${AX_ROLE}"
    read -r -p "FRP auth token (empty = generate): " t
    AX_FRP_TOKEN="${t:-$(gen_secret)}"
    read -r -p "Web panel port [7777]: " pp
    AX_PANEL_PORT="${pp:-7777}"
    AX_PANEL_PASSWORD="${AX_PANEL_PASSWORD:-$(gen_secret)}"

    save_config

    step "Installing FRP binaries"
    fetch_frp

    step "Writing FRP config"
    if [[ "$AX_ROLE" == iran ]]; then write_frps_config; fi
    if [[ "$AX_ROLE" == foreign ]]; then write_frpc_config; fi

    step "Installing web panel"
    install_panel_script

    step "Writing systemd units"
    install -m 0755 "$0" "${INSTALL_DIR}/ayhanx-tunnel"
    write_units

    step "Starting services"
    systemctl enable --now ayhanx-gre.service
    systemctl enable --now ayhanx-panel.service 2>/dev/null || true
    [[ "$AX_ROLE" == iran ]] && systemctl enable --now ayhanx-frps.service
    [[ "$AX_ROLE" == foreign ]] && systemctl enable --now ayhanx-frpc.service

    step "Done"
    echo
    ok "Installation complete (role: ${AX_ROLE})."
    echo "  Panel:      http://${AX_PUBLIC_IP}:${AX_PANEL_PORT}  (password: ${AX_PANEL_PASSWORD})"
    [[ "$AX_ROLE" == foreign ]] && echo "  Exposed:    ${AX_PEER_IP}:${AX_FRPC_REMOTE_PORT} -> local port ${AX_FRPC_LOCAL_PORT}"
    echo "  Config:     ${CONFIG_DIR}/config.env"
    echo
    echo "  Usage: ayhanx-tunnel {setup|status|restart|gre-up|gre-down|version}"
}

main "$@"

