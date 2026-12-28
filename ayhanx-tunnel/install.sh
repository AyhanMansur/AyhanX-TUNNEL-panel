#!/usr/bin/env bash
# AyhanX-Tunnel Unified Installer
set -euo pipefail

VERSION="1.1.0"
INSTALL_DIR="/usr/local/bin"
CONFIG_DIR="/etc/ayhanx-tunnel"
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

█████████              █████                           █████ █████            ███████████                                           ████ 
  ███▒▒▒▒▒███            ▒▒███                           ▒▒███ ▒▒███            ▒█▒▒▒███▒▒▒█                                          ▒▒███ 
 ▒███    ▒███  █████ ████ ▒███████    ██████   ████████   ▒▒███ ███             ▒   ▒███  ▒  █████ ████ ████████   ████████    ██████  ▒███ 
 ▒███████████ ▒▒███ ▒███  ▒███▒▒███  ▒▒▒▒▒███ ▒▒███▒▒███   ▒▒█████    ██████████    ▒███    ▒▒███ ▒███ ▒▒███▒▒███ ▒▒███▒▒███  ███▒▒███ ▒███ 
 ▒███▒▒▒▒▒███  ▒███ ▒███  ▒███ ▒███   ███████  ▒███ ▒███    ███▒███  ▒▒▒▒▒▒▒▒▒▒     ▒███     ▒███ ▒███  ▒███ ▒███  ▒███ ▒███ ▒███████  ▒███ 
 ▒███    ▒███  ▒███ ▒███  ▒███ ▒███  ███▒▒███  ▒███ ▒███   ███ ▒▒███                ▒███     ▒███ ▒███  ▒███ ▒███  ▒███ ▒███ ▒███▒▒▒   ▒███ 
 █████   █████ ▒▒███████  ████ █████▒▒████████ ████ █████ █████ █████               █████    ▒▒████████ ████ █████ ████ █████▒▒██████  █████
▒▒▒▒▒   ▒▒▒▒▒   ▒▒▒▒▒███ ▒▒▒▒ ▒▒▒▒▒  ▒▒▒▒▒▒▒▒ ▒▒▒▒ ▒▒▒▒▒ ▒▒▒▒▒ ▒▒▒▒▒               ▒▒▒▒▒      ▒▒▒▒▒▒▒▒ ▒▒▒▒ ▒▒▒▒▒ ▒▒▒▒ ▒▒▒▒▒  ▒▒▒▒▒▒  ▒▒▒▒▒ 
                ███ ▒███                                                                                                                    
               ▒▒██████                                                                                                                     
                ▒▒▒▒▒▒                                                                                                                     
                    AyhanX-Tunnel v${VERSION} - Installer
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

gen_secret() { head -c 32 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 24; }

detect_arch() {
    case "$(uname -m)" in
        x86_64) echo amd64 ;;
        aarch64|arm64) echo arm64 ;;
        *) die "Unsupported architecture: $(uname -m)" ;;
    esac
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
AX_PANEL_SSL="${AX_PANEL_SSL:-false}"
AX_TLS_CERT_PATH="${AX_TLS_CERT_PATH:-}"
AX_TLS_KEY_PATH="${AX_TLS_KEY_PATH:-}"
AX_DOMAIN="${AX_DOMAIN:-}"
ENVEOF
    chmod 600 "$CONFIG_DIR/config.env"
}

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

# -------------------------------------------------------
# --- Auto‑fetch Python scripts from GitHub (NEW) ---
# -------------------------------------------------------
fetch_panel_scripts() {
    PANEL_URL="https://raw.githubusercontent.com/AyhanMansur/AyhanX-TUNNEL-panel/main/ayhanx-tunnel/panel.py"
    FEAT_URL="https://raw.githubusercontent.com/AyhanMansur/AyhanX-TUNNEL-panel/main/ayhanx-tunnel/panel_features.py"

    mkdir -p "$CONFIG_DIR"

    info "Downloading panel.py from GitHub..."
    if curl -fsSL "$PANEL_URL" -o "$CONFIG_DIR/panel.py" 2>/dev/null; then
        chmod 755 "$CONFIG_DIR/panel.py"
        ok "panel.py downloaded."
    else
        warn "Could not download panel.py from GitHub."
    fi

    info "Downloading panel_features.py from GitHub..."
    if curl -fsSL "$FEAT_URL" -o "$CONFIG_DIR/panel_features.py" 2>/dev/null; then
        chmod 755 "$CONFIG_DIR/panel_features.py"
        ok "panel_features.py downloaded."
    else
        warn "Could not download panel_features.py from GitHub."
    fi
}

write_frps_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/frps.toml" <<FRPEOF
bindPort = ${AX_FRPS_BIND_PORT}
auth.method = "token"
auth.token = "${AX_FRP_TOKEN}"
webServer.server.port = 7500
webServer.user = "admin"
webServer.password = "${AX_FRP_TOKEN}"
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

setup_ssl() {
    info "SSL / HTTPS setup"
    read -r -p "Enable HTTPS for the panel? (y/n) [n]: " ssl_ans
    AX_PANEL_SSL="false"
    if [[ "${ssl_ans:-n}" == "y" || "${ssl_ans:-n}" == "Y" ]]; then
        AX_PANEL_SSL="true"
        read -r -p "Domain (blank = IP-based self-signed): " AX_DOMAIN
        mkdir -p "$CONFIG_DIR/ssl"
        AX_TLS_CERT_PATH="$CONFIG_DIR/ssl/ayhanx-cert.pem"
        AX_TLS_KEY_PATH="$CONFIG_DIR/ssl/ayhanx-key.pem"
        openssl req -x509 -newkey rsa:2048 -keyout "$AX_TLS_KEY_PATH" -out "$AX_TLS_CERT_PATH" \
            -days 365 -nodes -subj "/CN=${AX_DOMAIN:-${AX_PUBLIC_IP}}" >/dev/null 2>&1 \
            || warn "openssl failed; you can configure SSL later in the web panel."
        chmod 600 "$AX_TLS_KEY_PATH" "$AX_TLS_CERT_PATH" 2>/dev/null || true
        ok "SSL certificate ready (${AX_DOMAIN:-${AX_PUBLIC_IP}})."
    fi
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
Environment=AX_CONFIG_DIR=/etc/ayhanx-tunnel
ExecStart=/usr/bin/env python3 /etc/ayhanx-tunnel/panel.py
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
PANEOF
    systemctl daemon-reload
}

install_panel() {
    mkdir -p "$CONFIG_DIR"
    # Python scripts are now fetched by fetch_panel_scripts() above
    ok "Web‑panel scripts will be downloaded (see fetch_panel_scripts)."
}

write_ayhanx_tunnel_sh() {
    mkdir -p "$INSTALL_DIR"
    cat > "$INSTALL_DIR/ayhanx-tunnel" <<'TUNNELEOF'
#!/usr/bin/env bash
# AyhanX‑Tunnel CLI (GRE + FRP)
set -euo pipefail
VERSION="1.1.0"
INSTALL_DIR="/usr/local/bin"
CONFIG_DIR="/etc/ayhanx-tunnel"
LOG_DIR="/var/log/ayhanx-tunnel"
FRP_VERSION="0.71.0"

die()   { echo -e "${RED}Error:${NC} $*" >&2; exit 1; }
info()  { echo -e "${CYAN}[*]${NC} $*"; }
ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
warn()  { echo -e "${YELLOW}[!]${NC} $*"; }
need_root() { [[ ${EUID:-$(id -u)} -eq 0 ]] || die "Run as root (sudo)."; }

load_config() {
    [[ -f "$CONFIG_DIR/config.env" ]] && { set -a; source "$CONFIG_DIR/config.env"; set +a; } || true
}

save_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/config.env" <<EOF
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
AX_PANEL_SSL="${AX_PANEL_SSL:-false}"
AX_TLS_CERT_PATH="${AX_TLS_CERT_PATH:-}"
AX_TLS_KEY_PATH="${AX_TLS_KEY_PATH:-}"
AX_DOMAIN="${AX_DOMAIN:-}"
EOF
    chmod 600 "$CONFIG_DIR/config.env"
}

detect_arch() {
    case "$(uname -m)" in
        x86_64) echo amd64 ;;
        aarch64|arm64) echo arm64 ;;
        *) die "Unsupported architecture: $(uname -m)" ;;
    esac
}

fetch_frp() {
    local arch ver tarball tmp dir
    if command -v frps >/dev/null 2>&1 && command -v frpc >/dev/null 2>&1; then
        ok "FRP already installed."; return 0
    fi
    arch=$(detect_arch); ver="${FRP_VERSION}"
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
    ok "FRP ${ver} installed (frps + frpc)."
}

write_frps_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/frps.toml" <<EOF
bindPort = ${AX_FRPS_BIND_PORT}
auth.method = "token"
auth.token = "${AX_FRP_TOKEN}"
webServer.server.port = 7500
webServer.user = "admin"
webServer.password = "${AX_FRP_TOKEN}"
EOF
    chmod 600 "$CONFIG_DIR/frps.toml"
}

write_frpc_config() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/frpc.toml" <<EOF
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
EOF
    chmod 600 "$CONFIG_DIR/frpc.toml"
}

setup_gre() {
    info "Setting up GRE interface ${AX_IFACE}..."
    if ! ip link show dev "${AX_IFACE}" >/dev/null 2>&1; then
        ip tunnel add "${AX_IFACE}" mode gre remote "${AX_PEER_IP}" local "${AX_PUBLIC_IP}" ttl 255
    fi
    ip addr replace "${AX_GRE_LOCAL}/30" dev "${AX_IFACE}" 2>/dev/null || true
    ip link set dev "${AX_IFACE}" mtu 1476 up
    ok "GRE interface ${AX_IFACE} up (local ${AX_GRE_LOCAL})."
}

teardown_gre() {
    ip tunnel del "${AX_IFACE}" 2>/dev/null && ok "GRE interface removed." || warn "No GRE interface to remove."
}

write_units() {
    mkdir -p /etc/systemd/system
    cat > /etc/systemd/system/ayhanx-gre.service <<EOF
[Unit]
Description=AyhanX-Tunnel GRE link
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=${INSTALL_DIR}/ayhanx-tunnel gre-up
ExecStop=${INSTALL_DIR}/ayhanx-tunnel gre-down

[Install]
WantedBy=multi-user.target
EOF
    cat > /etc/systemd/system/ayhanx-frps.service <<EOF
[Unit]
Description=AyhanX-Tunnel FRP server
After=network-online.target ayhanx-gre.service
Wants=network-online.target

[Service]
ExecStart=${INSTALL_DIR}/frps -c ${CONFIG_DIR}/frps.toml
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
    cat > /etc/systemd/system/ayhanx-frpc.service <<EOF
[Unit]
Description=AyhanX-Tunnel FRP client
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=${INSTALL_DIR}/frpc -c ${CONFIG_DIR}/frpc.toml
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
    cat > /etc/systemd/system/ayhanx-panel.service <<EOF
[Unit]
Description=AyhanX-Tunnel web panel
After=network-online.target
Wants=network-online.target

[Service]
Environment=AX_CONFIG_DIR=/etc/ayhanx-tunnel
ExecStart=/usr/bin/env python3 ${CONFIG_DIR}/panel.py
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
}

gen_secret() { head -c 32 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 24; }

cmd_setup() {
    need_root
    load_config
    echo -e "${BOLD}AyhanX-Tunnel v${VERSION} — Setup${NC}"
    echo
    echo "This server is:"
    echo "  1) Iran (public side, runs frps + panel)"
    echo "  2) Foreign (runs your services + frpc)"
    local role
    read -r -p "Choose [1/2]: " role
    case "${role:-1}" in
        1) AX_ROLE=iran ;;
        2) AX_ROLE=foreign ;;
        *) die "Invalid choice." ;;
    esac

    AX_PUBLIC_IP=$(curl -fsSL --max-time 8 https://api.ipify.org 2>/dev/null || echo "")
    read -r -p "This server's public IP [${AX_PUBLIC_IP}]: " ip_in
    AX_PUBLIC_IP="${ip_in:-$AX_PUBLIC_IP}"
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
    fetch_frp

    if [[ "$AX_ROLE" == iran ]]; then write_frps_config; fi
    if [[ "$AX_ROLE" == foreign ]]; then write_frpc_config; fi

    mkdir -p "$CONFIG_DIR"
    if [[ -f "$CONFIG_DIR/panel.py" ]]; then
        ok "panel.py already installed."
    fi
    install -m 0755 "$0" "${INSTALL_DIR}/ayhanx-tunnel"
    write_units

    systemctl enable --now ayhanx-gre.service
    systemctl enable --now ayhanx-panel.service 2>/dev/null || true
    [[ "$AX_ROLE" == iran ]] && systemctl enable --now ayhanx-frps.service
    [[ "$AX_ROLE" == foreign ]] && systemctl enable --now ayhanx-frpc.service

    echo
    ok "Setup complete (role: ${AX_ROLE})."
    echo "  Panel:      http://${AX_PUBLIC_IP}:${AX_PANEL_PORT}  (password: ${AX_PANEL_PASSWORD})"
    [[ "$AX_ROLE" == foreign ]] && echo "  Exposed:    ${AX_PEER_IP}:${AX_FRPC_REMOTE_PORT} -> local port ${AX_FRPC_LOCAL_PORT}"
    echo "  Config:     ${CONFIG_DIR}/config.env"
}

cmd_status() {
    load_config
    echo "AyhanX-Tunnel v${VERSION} — role: ${AX_ROLE:-unset}"
    for s in ayhanx-gre ayhanx-frps ayhanx-frpc ayhanx-panel; do
        printf '  %-14s %s\n' "${s}:" "$(systemctl is-active "${s}.service" 2>/dev/null || echo inactive)"
    done
    if [[ -n "${AX_IFACE:-}" ]]; then
        if ip link show dev "${AX_IFACE}" >/dev/null 2>&1; then
            ping -c1 -W2 "${AX_GRE_PEER}" >/dev/null 2>&1 && ok "GRE link ${AX_IFACE} up, peer reachable." \
                || warn "GRE interface exists but peer ${AX_GRE_PEER} is not answering."
        else
            warn "GRE interface ${AX_IFACE} missing."
        fi
    fi
}

cmd_restart() {
    need_root; load_config
    [[ "$AX_ROLE" == iran ]] && systemctl restart ayhanx-frps.service
    [[ "$AX_ROLE" == foreign ]] && systemctl restart ayhanx-frpc.service
    systemctl restart ayhanx-gre.service 2>/dev/null || true
    systemctl restart ayhanx-panel.service 2>/dev/null || true
    ok "Restarted."
}

case "${1:-setup}" in
    setup|menu) cmd_setup ;;
    status) cmd_status ;;
    restart) cmd_restart ;;
    gre-up) load_config; setup_gre ;;
    gre-down) load_config; teardown_gre ;;
    version) echo "AyhanX-Tunnel ${VERSION}" ;;
    help|-h|--help)
        echo "AyhanX-Tunnel ${VERSION}"
        echo "Commands: setup | status | restart | gre-up | gre-down | version"
        ;;
    *) die "Unknown command: $1 (try: ayhanx-tunnel help)" ;;
esac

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

    fetch_panel_scripts   # <-- NEW: download panel.py & panel_features.py

    save_config

    step "Installing FRP binaries"
    fetch_frp

    step "Writing FRP config"
    if [[ "$AX_ROLE" == iran ]]; then write_frps_config; fi
    if [[ "$AX_ROLE" == foreign ]]; then write_frpc_config; fi

    step "Installing web panel (panel.py)"
    install_panel

    step "Writing systemd units"
    write_units

    step "Starting services"
    systemctl enable --now ayhanx-gre.service
    systemctl enable --now ayhanx-panel.service 2>/dev/null || true
    [[ "$AX_ROLE" == iran ]] && systemctl enable --now ayhanx-frps.service
    [[ "$AX_ROLE" == foreign ]] && systemctl enable --now ayhanx-frpc.service

    step "Done"
    echo
    ok "Installation complete (role: ${AX_ROLE})."
    proto="http"
    [[ "$AX_PANEL_SSL" == "true" ]] && proto="https"
    echo "  Panel:      ${proto}://${AX_PUBLIC_IP}:${AX_PANEL_PORT}  (password: ${AX_PANEL_PASSWORD})"
    [[ "$AX_ROLE" == foreign ]] && echo "  Exposed:    ${AX_PEER_IP}:${AX_FRPC_REMOTE_PORT} -> local port ${AX_FRPC_LOCAL_PORT}"
    echo "  Config:     ${CONFIG_DIR}/config.env"
    echo
    echo "  Usage: ayhanx-tunnel {setup|status|restart|gre-up|gre-down|version}"
    echo "  VPS config & SSL: available inside the web panel (VPS Config, SSL / TLS)"
}

main "$@"