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
    cat > "$CONFIG_DIR/panel.py" <<'PANEL_PY_EOF'
#!/usr/bin/env python3
"""AyhanX-Tunnel web panel v4. Stdlib only. No telemetry, no license checks.
Features: dashboard stats, tunnel status, Iran/Foreign VPS config, SSL/TLS
for IP or domain, nodes, backups, logs, diagnostics, watchdog, settings."""
import hashlib
import html
import json
import os
import re
import secrets
import subprocess
import sys
import time
from http import cookies
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import panel_features

CONFIG_DIR = os.environ.get("AX_CONFIG_DIR", "/etc/ayhanx-tunnel")
CONFIG_FILE = os.path.join(CONFIG_DIR, "config.env")
SESSIONS = {}
SESSION_TTL = 8 * 3600
PORT = int(os.environ.get("AX_PANEL_PORT", "7777"))
BIND = os.environ.get("AX_PANEL_BIND", "0.0.0.0")
SALT_FILE = os.path.join(CONFIG_DIR, "panel.salt")
PW_FILE = os.path.join(CONFIG_DIR, "panel.hash")
NODES_FILE = os.path.join(CONFIG_DIR, "nodes.json")
BACKUP_DIR = os.environ.get("AX_BACKUP_DIR", "/var/backups/ayhanx-tunnel")
MAX_BODY = 10 * 1024

def cfg_value(cfg, key, default=""):
    v = cfg.get(key, default)
    return v if v is not None else default

def ssl_state(cfg):
    return cfg_value(cfg, "AX_PANEL_SSL", "false").lower() == "true"

STYLE = """
:root{--bg:#0b0d12;--surface:#141821;--surface2:#1c2230;--primary:#7c5cff;
--text:#f4f5f7;--muted:#9299a8;--ok:#34d399;--warn:#fbbf24;--bad:#f87171;
--radius:14px;--space:16px}
*{box-sizing:border-box;margin:0;padding:0}
body{background:var(--bg);color:var(--text);font:15px/1.6 system-ui,-apple-system,Segoe UI,sans-serif;min-height:100vh}
a{color:var(--primary);text-decoration:none}
.wrap{max-width:960px;margin:0 auto;padding:var(--space)}
.topbar{display:flex;align-items:center;justify-content:space-between;padding:12px var(--space);background:var(--surface);border-bottom:1px solid #232b3d}
.brand{font-weight:700;font-size:17px;display:flex;gap:10px;align-items:center}
.brand .dot{width:10px;height:10px;border-radius:50%;background:var(--primary);box-shadow:0 0 12px var(--primary)}
.card{background:var(--surface);border:1px solid #232b3d;border-radius:var(--radius);padding:var(--space);margin-bottom:var(--space)}
.card h2{font-size:15px;margin-bottom:12px;color:var(--muted);text-transform:uppercase;letter-spacing:.5px}
.grid{display:grid;gap:var(--space)}
@media(min-width:720px){.grid{grid-template-columns:1fr 1fr}}
.stat{display:flex;flex-direction:column;gap:4px}
.stat .k{color:var(--muted);font-size:13px}
.stat .v{font-size:20px;font-weight:600}
.pill{display:inline-block;padding:2px 10px;border-radius:999px;font-size:13px;font-weight:600}
.pill.ok{background:rgba(52,211,153,.15);color:var(--ok)}
.pill.warn{background:rgba(251,191,36,.15);color:var(--warn)}
.pill.bad{background:rgba(248,113,113,.15);color:var(--bad)}
table{width:100%;border-collapse:collapse;font-size:14px}
th,td{text-align:left;padding:8px 6px;border-bottom:1px solid #232b3d}
th{color:var(--muted);font-weight:500;font-size:13px}
.btn{display:inline-block;background:var(--primary);color:#fff;border:0;border-radius:10px;padding:9px 16px;font-size:14px;font-weight:600;cursor:pointer}
.btn:active{transform:translateY(1px)}
.btn.ghost{background:transparent;border:1px solid #232b3d;color:var(--text)}
.btn.danger{background:var(--bad)}
.login{display:flex;align-items:center;justify-content:center;min-height:80vh}
.login .box{background:var(--surface);border:1px solid #232b3d;border-radius:18px;padding:32px;width:min(380px,90vw)}
input[type=password],input[type=text],input[type=number]{width:100%;background:var(--surface2);border:1px solid #232b3d;color:var(--text);border-radius:10px;padding:10px 12px;font-size:15px;margin:8px 0 16px}
select{width:100%;background:var(--surface2);border:1px solid #232b3d;color:var(--text);border-radius:10px;padding:10px 12px;font-size:15px;margin:8px 0 16px}
.err{color:var(--bad);font-size:13px;margin-bottom:10px}
.msg{color:var(--ok);font-size:13px;margin-bottom:10px}
.muted{color:var(--muted);font-size:13px}
form{margin:0}
nav{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:16px}
.ssl-badge{display:inline-block;padding:4px 10px;border-radius:999px;font-size:12px;font-weight:600;margin-left:8px}
.ssl-badge.on{background:rgba(52,211,153,.15);color:var(--ok)}
.ssl-badge.off{background:rgba(248,113,113,.15);color:var(--bad)}
logbox{background:var(--surface2);border:1px solid #232b3d;border-radius:10px;padding:12px;font-family:monospace;font-size:13px;white-space:pre-wrap;max-height:400px;overflow:auto}
"""

def read_env(path):
    cfg = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                m = re.match(r'^([A-Z0-9_]+)="?([^"]*)"?$', line)
                if m and not line.startswith("#"):
                    cfg[m.group(1)] = m.group(2)
    except FileNotFoundError:
        pass
    return cfg

CFG_KEYS = ["AX_ROLE", "AX_PUBLIC_IP", "AX_PEER_IP", "AX_GRE_LOCAL", "AX_GRE_PEER",
            "AX_IFACE", "AX_FRP_TOKEN", "AX_FRPS_BIND_PORT", "AX_FRPC_SERVER_ADDR",
            "AX_FRPC_LOCAL_PORT", "AX_FRPC_REMOTE_PORT", "AX_TUNNEL_NAME",
            "AX_PANEL_PORT", "AX_PANEL_PASSWORD", "AX_PANEL_SSL", "AX_TLS_CERT_PATH",
            "AX_TLS_KEY_PATH", "AX_DOMAIN"]

def write_env(cfg):
    lines = ["# AyhanX-Tunnel configuration (updated by web panel)"]
    for k in CFG_KEYS:
        v = str(cfg.get(k, "")).replace('"', "")
        lines.append(f'{k}="{v}"')
    os.makedirs(os.path.dirname(CONFIG_FILE), exist_ok=True)
    fd = os.open(CONFIG_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.write(fd, ("\n".join(lines) + "\n").encode())
    os.close(fd)

def run(cmd, timeout=8):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return (p.returncode == 0), (p.stdout or p.stderr).strip()
    except Exception:
        return False, ""

def load_secret(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().strip()
    except FileNotFoundError:
        return None

def store_secret(path, value):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.write(fd, value.encode())
    os.close(fd)

def hash_pw(salt, pw):
    return hashlib.pbkdf2_hmac("sha256", pw.encode(), salt.encode(), 200_000).hex()

def init_auth():
    cfg = read_env(CONFIG_FILE)
    generated = None
    salt = load_secret(SALT_FILE) or secrets.token_hex(16)
    store_secret(SALT_FILE, salt)
    if not load_secret(PW_FILE):
        pw = cfg.get("AX_PANEL_PASSWORD") or secrets.token_urlsafe(12)
        generated = pw
        store_secret(PW_FILE, hash_pw(salt, pw))
    return generated

def svc_status(name):
    ok, out = run(["systemctl", "is-active", name])
    return out.strip() or "unknown"

def gre_info():
    cfg = read_env(CONFIG_FILE)
    iface = cfg.get("AX_IFACE", "")
    info = {"exists": False, "peer": cfg.get("AX_GRE_PEER", ""), "latency_ms": None}
    if iface:
        ok, _ = run(["ip", "link", "show", "dev", iface])
        info["exists"] = ok
        if ok and info["peer"]:
            tok, out = run(["ping", "-c", "1", "-W", "2", info["peer"]])
            m = re.search(r"time=([\d.]+)\s*ms", out)
            if m:
                info["latency_ms"] = float(m.group(1))
    return info

def public_ip():
    ok, out = run(["curl", "-fsSL", "--max-time", "5", "https://api.ipify.org"])
    return out if ok and out else "unknown"

SHELL = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title><style>{style}</style></head>
<body>
<div class="topbar"><div class="brand"><span class="dot"></span>AyhanX-Tunnel
<span class="ssl-badge {ssl_cls}">{ssl_text}</span></div>
<div><form method="post" action="/logout"><button class="btn ghost">Sign out</button></form></div></div>
<div class="wrap">
<div class="nav">
<a class="btn ghost" href="/">Dashboard</a>
<a class="btn ghost" href="/vps-config">VPS Config</a>
<a class="btn ghost" href="/ssl">SSL / TLS</a>
<a class="btn ghost" href="/nodes">Nodes</a>
<a class="btn ghost" href="/logs">Logs</a>
<a class="btn ghost" href="/backups">Backups</a>
<a class="btn ghost" href="/diagnostics">Diagnostics</a>
<a class="btn ghost" href="/settings">Settings</a>
</div>
{content}
</div></body></html>"""

LOGIN = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>AyhanX-Tunnel - Sign in</title><style>{style}</style></head>
<body><div class="login"><div class="box">
<div class="brand" style="margin-bottom:18px"><span class="dot"></span>AyhanX-Tunnel</div>
<p class="muted">Sign in with the panel password.</p>
{err}
<form method="post" action="/login">
<input type="password" name="password" placeholder="Password" autofocus required>
<button class="btn" style="width:100%">Sign in</button>
</form></div></div></body></html>"""

def page(title, content):
    cfg = read_env(CONFIG_FILE)
    on = ssl_state(cfg)
    return SHELL.format(title=title, style=STYLE, ssl_cls="on" if on else "off",
                         ssl_text="HTTPS ON" if on else "HTTP", content=content)

def pill(state):
    s = (state or "").lower()
    if s == "active":
        return "ok"
    if s in ("inactive", "failed"):
        return "bad"
    return "warn"

def render_dashboard():
    cfg = read_env(CONFIG_FILE)
    gre = gre_info()
    frps = svc_status("ayhanx-frps")
    frpc = svc_status("ayhanx-frpc")
    latency = f"{gre['latency_ms']:.1f} ms" if gre.get("latency_ms") is not None else "-"
    gre_state = '<span class="pill ok">up</span>' if gre["exists"] else '<span class="pill bad">down</span>'
    on = ssl_state(cfg)
    content = f'''
<div class="grid">
<div class="card"><h2>Server</h2>
<table>
<tr><th>Role</th><td>{html.escape(cfg_value(cfg, "AX_ROLE", "unset"))}</td></tr>
<tr><th>Public IP</th><td>{html.escape(cfg_value(cfg, "AX_PUBLIC_IP") or public_ip())}</td></tr>
<tr><th>GRE interface</th><td>{html.escape(cfg_value(cfg, "AX_IFACE", "-"))} {gre_state}</td></tr>
<tr><th>GRE peer</th><td>{html.escape(cfg_value(cfg, "AX_GRE_PEER", "-"))}</td></tr>
<tr><th>GRE latency</th><td>{latency}</td></tr>
<tr><th>SSL / TLS</th><td><span class="ssl-badge {"on" if on else "off"}">{"HTTPS ON" if on else "HTTP"}</span></td></tr>
</table></div>
<div class="card"><h2>Services</h2><table>
<tr><th>frps</th><td><span class="pill {pill(frps)}">{frps}</span></td></tr>
<tr><th>frpc</th><td><span class="pill {pill(frpc)}">{frpc}</span></td></tr>
<tr><th>Panel</th><td><span class="pill ok">active</span></td></tr>
</table>
<form method="post" action="/restart"><button class="btn">Restart tunnel</button></form>
</div></div>'''
    return page("AyhanX-Tunnel Panel", content)

def render_vps_config(msg=""):
    cfg = read_env(CONFIG_FILE)
    parts = []
    if msg:
        parts.append(f"<p class='msg'>{html.escape(msg)}</p>")
    parts.append(f'''
<form method="post" action="/vps-config/save">
<div class="card"><h2>Tunnel Role</h2>
<label style="display:block;margin:6px 0"><input type="radio" name="role" value="iran" {'checked' if cfg_value(cfg, "AX_ROLE") == "iran" else ''}> Iran VPS (public side, runs frps + panel)</label>
<label style="display:block;margin:6px 0"><input type="radio" name="role" value="foreign" {'checked' if cfg_value(cfg, "AX_ROLE") == "foreign" else ''}> Foreign VPS (runs services + frpc)</label>
</div>
<div class="card"><h2>Network</h2>
<table>
<tr><th>This server public IP</th><td><input type="text" name="public_ip" value="{html.escape(cfg_value(cfg, "AX_PUBLIC_IP"))}"></td></tr>
<tr><th>Peer server public IP</th><td><input type="text" name="peer_ip" value="{html.escape(cfg_value(cfg, "AX_PEER_IP"))}"></td></tr>
<tr><th>GRE local IP</th><td><input type="text" name="gre_local" value="{html.escape(cfg_value(cfg, "AX_GRE_LOCAL"))}"></td></tr>
<tr><th>GRE peer IP</th><td><input type="text" name="gre_peer" value="{html.escape(cfg_value(cfg, "AX_GRE_PEER"))}"></td></tr>
<tr><th>GRE interface name</th><td><input type="text" name="iface" value="{html.escape(cfg_value(cfg, "AX_IFACE"))}"></td></tr>
</table></div>
<div class="card"><h2>FRP</h2>
<table>
<tr><th>FRP bind port (Iran)</th><td><input type="text" name="frps_bind_port" value="{html.escape(cfg_value(cfg, "AX_FRPS_BIND_PORT"))}"></td></tr>
<tr><th>FRP server addr (Foreign)</th><td><input type="text" name="frpc_server_addr" value="{html.escape(cfg_value(cfg, "AX_FRPC_SERVER_ADDR"))}"></td></tr>
<tr><th>FRP auth token</th><td><input type="text" name="frp_token" value="{html.escape(cfg_value(cfg, "AX_FRP_TOKEN"))}"></td></tr>
<tr><th>Tunnel name</th><td><input type="text" name="tunnel_name" value="{html.escape(cfg_value(cfg, "AX_TUNNEL_NAME"))}"></td></tr>
<tr><th>Local port (Foreign)</th><td><input type="text" name="local_port" value="{html.escape(cfg_value(cfg, "AX_FRPC_LOCAL_PORT"))}"></td></tr>
<tr><th>Public port (Iran)</th><td><input type="text" name="remote_port" value="{html.escape(cfg_value(cfg, "AX_FRPC_REMOTE_PORT"))}"></td></tr>
</table></div>
<div class="card"><h2>Web Panel</h2>
<table>
<tr><th>Panel port</th><td><input type="text" name="panel_port" value="{html.escape(cfg_value(cfg, "AX_PANEL_PORT"))}"></td></tr>
<tr><th>Panel password</th><td><input type="password" name="panel_password" placeholder="(leave blank to keep current)"></td></tr>
</table></div>
<button class="btn" style="width:100%">Save VPS Configuration</button>
</form>
<p class="muted">Restart tunnel services to apply changes.</p>''')
    return page("VPS Config - AyhanX-Tunnel", "".join(parts))

def render_ssl(msg=""):
    cfg = read_env(CONFIG_FILE)
    on = ssl_state(cfg)
    parts = []
    if msg:
        parts.append(f"<p class='msg'>{html.escape(msg)}</p>")
    cert = cfg_value(cfg, "AX_TLS_CERT_PATH")
    key = cfg_value(cfg, "AX_TLS_KEY_PATH")
    dom = cfg_value(cfg, "AX_DOMAIN")
    cert_ok = bool(cert) and os.path.isfile(cert)
    key_ok = bool(key) and os.path.isfile(key)
    parts.append(f'''
<div class="card"><h2>SSL Status</h2>
<table>
<tr><th>HTTPS enabled</th><td><span class="pill {'ok' if on else 'bad'}">{'Yes' if on else 'No'}</span></td></tr>
<tr><th>Certificate file</th><td>{html.escape(cert or '(none)')} {'<span class="pill ok">found</span>' if cert_ok else ('<span class="pill bad">missing</span>' if cert else '')}</td></tr>
<tr><th>Private key file</th><td>{html.escape(key or '(none)')} {'<span class="pill ok">found</span>' if key_ok else ('<span class="pill bad">missing</span>' if key else '')}</td></tr>
<tr><th>Domain</th><td>{html.escape(dom or 'IP-based')}</td></tr>
</table>
<form method="post" action="/ssl/save">
<label style="display:block;margin:6px 0"><input type="radio" name="ssl_enable" value="true" {'checked' if on else ''}> Enable HTTPS</label>
<label style="display:block;margin:6px 0"><input type="radio" name="ssl_enable" value="false" {'' if on else 'checked'}> Disable (HTTP only)</label>
<table>
<tr><th>Certificate file (PEM)</th><td><input type="text" name="ssl_cert" value="{html.escape(cert)}"></td></tr>
<tr><th>Private key file (PEM)</th><td><input type="text" name="ssl_key" value="{html.escape(key)}"></td></tr>
<tr><th>Domain (blank = IP)</th><td><input type="text" name="domain" value="{html.escape(dom)}"></td></tr>
</table>
<p class="muted">For Let's Encrypt: certbot certonly --standalone -d <domain>, then set paths to /etc/letsencrypt/live/<domain>/fullchain.pem and privkey.pem</p>
<button class="btn" style="width:100%">Save SSL Configuration</button>
</form></div>''')
    return page("SSL / TLS - AyhanX-Tunnel", "".join(parts))

def render_nodes():
    try:
        with open(NODES_FILE, encoding="utf-8") as f:
            nodes = json.load(f)
    except Exception:
        nodes = []
    out = ['<div class="card"><h2>Add Node</h2>',
           '<form method="post" action="/nodes/add">',
           '<input type="text" name="name" placeholder="Node name" required>',
           '<input type="text" name="ip" placeholder="IP address" required>',
           '<select name="role"><option value="foreign">Foreign</option><option value="iran">Iran</option></select>',
           '<button class="btn">Add</button></form></div>']
    rows = []
    for n in nodes:
        p = panel_features.node_probe(n.get("ip", ""))
        lat = f"{p['latency_ms']:.0f} ms" if p.get("latency_ms") else "-"
        cls = "ok" if p.get("alive") else "bad"
        rows.append(f'''<tr><td>{html.escape(n.get("name",""))}</td><td>{html.escape(n.get("ip",""))}</td>
<td>{html.escape(n.get("role",""))}</td><td><span class="pill {cls}">{lat}</span></td>
<td><form method="post" action="/nodes/delete"><input type="hidden" name="name" value="{html.escape(n.get("name",""))}"><button class="btn danger" style="padding:4px 8px;font-size:12px">Delete</button></form></td></tr>''')
    out.append('<div class="card"><h2>Nodes</h2><table><tr><th>Name</th><th>IP</th><th>Role</th><th>Latency</th><th></th></tr>')
    out.extend(rows)
    out.append('</table>')
    if not nodes:
        out.append('<p class="muted">No nodes registered.</p>')
    out.append('</div>')
    return page("Nodes - AyhanX-Tunnel", "".join(out))

def render_logs():
    ok, out = run(["journalctl", "-n", "100", "--no-pager"])
    text = out if ok and out.strip() else "No logs (needs root + systemd journal)."
    return page("Logs - AyhanX-Tunnel", f'<div class="card"><h2>Logs</h2><div class="logbox">{html.escape(text)}</div></div>')

def render_backups():
    files = panel_features.backup_list(BACKUP_DIR)
    out = ['<div class="card"><h2>Backups</h2>',
           '<form method="post" action="/backups/create"><button class="btn">Create Backup</button></form>']
    for f in files:
        out.append(f'''<div style="display:flex;justify-content:space-between;padding:6px 0;border-bottom:1px solid #232b3d">
<span>{html.escape(f["name"])} ({f["size"]} bytes)</span>
<form method="post" action="/backups/delete"><input type="hidden" name="name" value="{html.escape(f["name"])}"><button class="btn danger" style="padding:4px 8px;font-size:12px">Delete</button></form></div>''')
    if not files:
        out.append('<p class="muted">No backups yet.</p>')
    out.append('</div>')
    return page("Backups - AyhanX-Tunnel", "".join(out))

def render_diagnostics(result=""):
    out = ['<div class="card"><h2>Diagnostics</h2>',
           '<form method="post" action="/diag/ping"><input type="text" name="target" placeholder="Host or IP" required><button class="btn">Ping</button></form>',
           '<form method="post" action="/diag/port"><input type="text" name="ip" placeholder="IP" required><input type="text" name="port" placeholder="Port" required><button class="btn">Port Check</button></form>']
    if result:
        out.append(f'<div class="logbox">{html.escape(result)}</div>')
    out.append('</div>')
    return page("Diagnostics - AyhanX-Tunnel", "".join(out))

def render_settings():
    cfg = read_env(CONFIG_FILE)
    out = ['<div class="card"><h2>Settings</h2>']
    for k in sorted(cfg):
        v = "(hidden)" if k in ("AX_PANEL_PASSWORD", "AX_FRP_TOKEN") else html.escape(str(cfg.get(k, "")))
        out.append(f'<div style="padding:6px 0;border-bottom:1px solid #232b3d"><b>{html.escape(k)}</b>: {v}</div>')
    out.append('''
<form method="post" action="/settings/password" style="margin-top:16px">
<input type="password" name="new" placeholder="New password (min 8 chars)" required>
<button class="btn">Change Password</button></form>
</div>''')
    return page("Settings - AyhanX-Tunnel", "".join(out))

class Handler(BaseHTTPRequestHandler):
    server_version = "AyhanX-Tunnel/1.1"

    def log_message(self, fmt, *args):
        pass

    def _send(self, code, body, ctype="text/html; charset=utf-8", extra=None):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def _cookie_token(self):
        raw = self.headers.get("Cookie", "")
        c = cookies.SimpleCookie()
        try:
            c.load(raw)
        except Exception:
            return None
        return c.get("ax_session") and c["ax_session"].value or None

    def _is_authed(self):
        tok = self._cookie_token()
        if not tok:
            return False
        exp = SESSIONS.get(tok)
        if exp and exp > time.time():
            return True
        SESSIONS.pop(tok, None)
        return False

    def _redirect(self, to):
        self._send(303, b"", extra={"Location": to})

    def _fields(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length > MAX_BODY:
            return None
        body = self.rfile.read(length).decode("utf-8", "replace") if length else ""
        return parse_qs(body, keep_blank_values=True)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/login":
            if self._is_authed():
                return self._redirect("/")
            return self._send(200, LOGIN.format(style=STYLE, err=""))
        if path == "/health":
            return self._send(200, json.dumps({"ok": True}), ctype="application/json")
        if not self._is_authed():
            return self._redirect("/login")
        if path == "/":
            return self._send(200, render_dashboard())
        if path == "/vps-config":
            return self._send(200, render_vps_config())
        if path == "/ssl":
            return self._send(200, render_ssl())
        if path == "/nodes":
            return self._send(200, render_nodes())
        if path == "/logs":
            return self._send(200, render_logs())
        if path == "/backups":
            return self._send(200, render_backups())
        if path == "/diagnostics":
            return self._send(200, render_diagnostics())
        if path == "/settings":
            return self._send(200, render_settings())
        return self._send(404, "<h1>404</h1>")

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path == "/login":
            fields = self._fields()
            if fields is None:
                return self._send(413, "too large")
            pw = fields.get("password", [""])[0]
            salt = load_secret(SALT_FILE)
            stored = load_secret(PW_FILE)
            if salt and stored and secrets.compare_digest(hash_pw(salt, pw), stored):
                tok = secrets.token_urlsafe(32)
                SESSIONS[tok] = time.time() + SESSION_TTL
                cookie = f"ax_session={tok}; Path=/; HttpOnly; SameSite=Strict; Max-Age={SESSION_TTL}"
                if self.headers.get("X-Forwarded-Proto") == "https":
                    cookie += "; Secure"
                return self._send(303, b"", extra={"Location": "/", "Set-Cookie": cookie})
            time.sleep(0.6)
            return self._send(200, LOGIN.format(style=STYLE, err='<p class="err">Wrong password.</p>'))
        if not self._is_authed():
            return self._redirect("/login")
        fields = self._fields()
        if fields is None:
            return self._send(413, "too large")
        if path == "/logout":
            tok = self._cookie_token()
            if tok:
                SESSIONS.pop(tok, None)
            cookie = "ax_session=; Path=/; HttpOnly; Max-Age=0"
            return self._send(303, b"", extra={"Location": "/login", "Set-Cookie": cookie})
        if path == "/vps-config/save":
            cfg = read_env(CONFIG_FILE)
            mapping = {"role": "AX_ROLE", "public_ip": "AX_PUBLIC_IP", "peer_ip": "AX_PEER_IP",
                       "gre_local": "AX_GRE_LOCAL", "gre_peer": "AX_GRE_PEER", "iface": "AX_IFACE",
                       "frps_bind_port": "AX_FRPS_BIND_PORT", "frpc_server_addr": "AX_FRPC_SERVER_ADDR",
                       "frp_token": "AX_FRP_TOKEN", "tunnel_name": "AX_TUNNEL_NAME",
                       "local_port": "AX_FRPC_LOCAL_PORT", "remote_port": "AX_FRPC_REMOTE_PORT",
                       "panel_port": "AX_PANEL_PORT"}
            for src, dst in mapping.items():
                v = fields.get(src, [""])[0].strip()
                if v:
                    cfg[dst] = v
            role = cfg.get("AX_ROLE", "")
            if role == "iran":
                cfg.setdefault("AX_GRE_LOCAL", "10.10.10.1")
                cfg.setdefault("AX_GRE_PEER", "10.10.10.2")
            elif role == "foreign":
                cfg.setdefault("AX_GRE_LOCAL", "10.10.10.2")
                cfg.setdefault("AX_GRE_PEER", "10.10.10.1")
            pw = fields.get("panel_password", [""])[0]
            if len(pw) >= 8:
                cfg["AX_PANEL_PASSWORD"] = pw
            write_env(cfg)
            return self._send(200, render_vps_config(msg="VPS configuration saved. Restart services to apply."))
        if path == "/ssl/save":
            cfg = read_env(CONFIG_FILE)
            cfg["AX_PANEL_SSL"] = fields.get("ssl_enable", ["false"])[0]
            cfg["AX_TLS_CERT_PATH"] = fields.get("ssl_cert", [""])[0].strip()
            cfg["AX_TLS_KEY_PATH"] = fields.get("ssl_key", [""])[0].strip()
            cfg["AX_DOMAIN"] = fields.get("domain", [""])[0].strip()
            write_env(cfg)
            return self._send(200, render_ssl(msg="SSL configuration saved. Restart the panel service to apply HTTPS."))
        if path == "/ssl/selfsign":
            cfg = read_env(CONFIG_FILE)
            ssl_dir = os.path.join(CONFIG_DIR, "ssl")
            os.makedirs(ssl_dir, exist_ok=True)
            cert = os.path.join(ssl_dir, "ayhanx-cert.pem")
            key = os.path.join(ssl_dir, "ayhanx-key.pem")
            cn = cfg.get("AX_DOMAIN") or cfg.get("AX_PUBLIC_IP") or "ayhanx-tunnel"
            ok, out = run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-keyout", key,
                           "-out", cert, "-days", "365", "-nodes", "-subj", f"/CN={cn}"], timeout=30)
            if ok:
                os.chmod(key, 0o600)
                cfg["AX_TLS_CERT_PATH"] = cert
                cfg["AX_TLS_KEY_PATH"] = key
                cfg["AX_PANEL_SSL"] = "true"
                write_env(cfg)
                return self._send(200, render_ssl(msg=f"Self-signed certificate generated for {cn}. Restart the panel to enable HTTPS."))
            return self._send(200, render_ssl(msg="openssl failed: " + out[:200]))
        if path == "/restart":
            if not self._is_authed():
                return self._redirect("/login")
            cfg = read_env(CONFIG_FILE)
            role = cfg.get("AX_ROLE")
            if role == "iran":
                run(["systemctl", "restart", "ayhanx-frps"])
            elif role == "foreign":
                run(["systemctl", "restart", "ayhanx-frpc"])
            run(["systemctl", "restart", "ayhanx-gre"])
            run(["systemctl", "restart", "ayhanx-panel"])
            return self._redirect("/")
        if path == "/nodes/add":
            name = fields.get("name", [""])[0].strip()[:32]
            ip = fields.get("ip", [""])[0].strip()[:45]
            role = fields.get("role", ["foreign"])[0]
            if name and ip and re.match(r"^[\\w.:-]+$", ip):
                try:
                    with open(NODES_FILE, encoding="utf-8") as f:
                        nodes = json.load(f)
                except Exception:
                    nodes = []
                if not any(n.get("name") == name for n in nodes):
                    nodes.append({"name": name, "ip": ip, "role": role})
                    with open(NODES_FILE, "w", encoding="utf-8") as f:
                        json.dump(nodes, f, indent=2)
            return self._redirect("/nodes")
        if path == "/nodes/delete":
            name = fields.get("name", [""])[0]
            try:
                with open(NODES_FILE, encoding="utf-8") as f:
                    nodes = json.load(f)
                nodes = [n for n in nodes if n.get("name") != name]
                with open(NODES_FILE, "w", encoding="utf-8") as f:
                    json.dump(nodes, f, indent=2)
            except Exception:
                pass
            return self._redirect("/nodes")
        if path == "/backups/create":
            panel_features.backup_create(BACKUP_DIR, [CONFIG_FILE])
            return self._redirect("/backups")
        if path == "/backups/delete":
            name = fields.get("name", [""])[0]
            if re.match(r"^[\\w.-]+\\.tar\\.gz$", name):
                try:
                    os.remove(os.path.join(BACKUP_DIR, name))
                except Exception:
                    pass
            return self._redirect("/backups")
        if path == "/diag/ping":
            if not self._is_authed():
                return self._redirect("/login")
            t = fields.get("target", [""])[0].strip()[:64]
            if t:
                ok, out = run(["ping", "-c", "4", "-W", "2", t], timeout=15)
                return self._send(200, render_diagnostics(out))
            return self._redirect("/diagnostics")
        if path == "/diag/port":
            if not self._is_authed():
                return self._redirect("/login")
            ip = fields.get("ip", [""])[0].strip()[:64]
            port = fields.get("port", [""])[0].strip()[:5]
            result = "bad input"
            if ip and port.isdigit():
                import socket as _s
                try:
                    with _s.create_connection((ip, int(port)), timeout=4):
                        result = f"port {port} on {ip}: OPEN"
                except Exception as e:
                    result = f"port {port} on {ip}: closed/unreachable ({e})"
            return self._send(200, render_diagnostics(result))
        if path == "/settings/password":
            if not self._is_authed():
                return self._redirect("/login")
            new = fields.get("new", [""])[0]
            if len(new) >= 8:
                salt = load_secret(SALT_FILE)
                store_secret(PW_FILE, hash_pw(salt, new))
                return self._send(200, render_settings() + "<p class='msg'>Password changed.</p>")
            return self._send(200, render_settings() + "<p class='err'>Password too short.</p>")
        return self._send(404, "<h1>404</h1>")

def main():
    generated = init_auth()
    if generated:
        print(f"[ayhanx-tunnel] panel password generated: {generated}", file=sys.stderr)
        print("[ayhanx-tunnel] save it now; it will not be shown again.", file=sys.stderr)
    cfg = read_env(CONFIG_FILE)
    use_ssl = ssl_state(cfg) and os.path.isfile(cfg_value(cfg, "AX_TLS_CERT_PATH")) and os.path.isfile(cfg_value(cfg, "AX_TLS_KEY_PATH"))
    srv = ThreadingHTTPServer((BIND, PORT), Handler)
    if use_ssl:
        import ssl
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(cfg_value(cfg, "AX_TLS_CERT_PATH"), cfg_value(cfg, "AX_TLS_KEY_PATH"))
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    proto = "https" if use_ssl else "http"
    print(f"[ayhanx-tunnel] panel listening on {proto}://{BIND}:{PORT}", file=sys.stderr)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass

if __name__ == "__main__":
    main()
PANEL_PY_EOF

chmod 755 "$CONFIG_DIR/panel.py"
ok "panel.py embedded."
}

install_features() {
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/panel_features.py" <<'FEATURES_PY_EOF'
#!/usr/bin/env python3
"""AyhanX-Tunnel panel — extra features (clean-room).
Adds: system stats, nodes registry, backups, logs, diagnostics, watchdog.
Stdlib only. No telemetry."""
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import tarfile
import threading
import time

def read_env(path):
    cfg = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                cfg[k.strip()] = v.strip().strip('"')
    except FileNotFoundError:
        pass
    return cfg

def load_nodes(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return []

def save_nodes(path, nodes):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(nodes, f, indent=2)
    os.chmod(path, 0o600)

def node_probe(ip):
    try:
        p = subprocess.run(["ping", "-c", "2", "-W", "2", ip], capture_output=True, text=True, timeout=5)
        if p.returncode == 0:
            m = re.search(r"time=([\d.]+)\s*ms", p.stdout)
            return {"alive": True, "latency_ms": float(m.group(1)) if m else None}
    except Exception:
        pass
    return {"alive": False, "latency_ms": None}

def backup_create(backup_dir, files):
    os.makedirs(backup_dir, exist_ok=True)
    name = "ax-backup-" + time.strftime("%Y%m%d-%H%M%S") + ".tar.gz"
    path = os.path.join(backup_dir, name)
    with tarfile.open(path, "w:gz") as tar:
        for p in files:
            if os.path.isfile(p):
                tar.add(p, arcname=os.path.basename(p))
    os.chmod(path, 0o600)
    return name

def backup_list(backup_dir):
    try:
        files = []
        for fn in os.listdir(backup_dir):
            if fn.endswith(".tar.gz"):
                p = os.path.join(backup_dir, fn)
                files.append({"name": fn, "size": os.path.getsize(p), "mtime": fn})
        return files
    except FileNotFoundError:
        return []

def backup_delete(backup_dir, name):
    try:
        os.remove(os.path.join(backup_dir, name))
    except Exception:
        pass

_WATCHDOG_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "watchdog.state")

def watchdog_set(enabled):
    try:
        with open(_WATCHDOG_FILE, "w", encoding="utf-8") as f:
            f.write("1" if enabled else "0")
    except Exception:
        pass

def watchdog_get():
    try:
        with open(_WATCHDOG_FILE, encoding="utf-8") as f:
            return f.read().strip() == "1"
    except Exception:
        return False

def watchdog_tick(tunnel_status):
    if tunnel_status == "down":
        return "down"
    return "healthy"

class PanelFeatures:
    def __init__(self, config_file):
        self.config_file = config_file

    def stats(self):
        import re as _re
        cpu = None
        mem = None
        try:
            with open("/proc/stat", encoding="utf-8") as f:
                parts = f.readline().split()
            if len(parts) > 4:
                cpu = sum(int(x) for x in parts[1:]) - sum(int(x) for x in parts[3:])
                cpu = max(0, min(100, round(100 * cpu / max(1, sum(int(x) for x in parts[1:])), 1)))
        except Exception:
            pass
        try:
            with open("/proc/meminfo", encoding="utf-8") as f:
                total = avail = 0
                for line in f:
                    if line.startswith("MemTotal:"):
                        total = int(line.split()[1])
                    elif line.startswith("MemAvailable:"):
                        avail = int(line.split()[1])
            if total:
                mem = {"used": total - avail, "total": total}
        except Exception:
            pass
        return {"cpu": cpu, "mem": mem}

    def nodes(self):
        cfg = read_env(self.config_file)
        path = os.path.join(os.path.dirname(self.config_file), "nodes.json")
        nodes = load_nodes(path)
        for n in nodes:
            p = node_probe(n.get("ip", ""))
            n["alive"] = p["alive"]
        return nodes

    def backups(self):
        cfg = read_env(self.config_file)
        backup_dir = os.environ.get("AX_BACKUP_DIR", "/var/backups/ayhanx-tunnel")
        return backup_list(backup_dir)
FEATURES_PY_EOF
    chmod 755 "$CONFIG_DIR/panel_features.py"
    ok "panel_features.py embedded."
}

write_ayhanx_tunnel_sh() {
    mkdir -p "$INSTALL_DIR"
    cat > "$INSTALL_DIR/ayhanx-tunnel" <<'TUNNELEOF'
#!/usr/bin/env bash
# AyhanX-Tunnel CLI (GRE + FRP)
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
TUNNELEOF
    chmod 755 "$INSTALL_DIR/ayhanx-tunnel"
    ok "ayhanx-tunnel CLI written."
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

    setup_ssl

    save_config

    step "Installing FRP binaries"
    fetch_frp

    step "Writing FRP config"
    if [[ "$AX_ROLE" == iran ]]; then write_frps_config; fi
    if [[ "$AX_ROLE" == foreign ]]; then write_frpc_config; fi

    step "Installing web panel (panel.py)"
    install_panel

    step "Installing panel features (panel_features.py)"
    install_features

    step "Installing CLI (ayhanx-tunnel)"
    write_ayhanx_tunnel_sh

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