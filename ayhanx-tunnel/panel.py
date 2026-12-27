#!/usr/bin/env python3
"""AyhanX-Tunnel web panel v3. Stdlib only. No telemetry, no license checks.
Features: dashboard stats, tunnel status, nodes, backups, logs,
diagnostics (ping/trace/port/MTU), watchdog, settings."""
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
SESSIONS = {}  # token -> expiry
SESSION_TTL = 8 * 3600
PORT = int(os.environ.get("AX_PANEL_PORT", "7777"))
BIND = os.environ.get("AX_PANEL_BIND", "0.0.0.0")
SALT_FILE = os.path.join(CONFIG_DIR, "panel.salt")
PW_FILE = os.path.join(CONFIG_DIR, "panel.hash")
MAX_BODY = 10 * 1024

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
.login{display:flex;align-items:center;justify-content:center;min-height:80vh}
.login .box{background:var(--surface);border:1px solid #232b3d;border-radius:18px;padding:32px;width:min(380px,90vw)}
input[type=password]{width:100%;background:var(--surface2);border:1px solid #232b3d;color:var(--text);border-radius:10px;padding:10px 12px;font-size:15px;margin:8px 0 16px}
.err{color:var(--bad);font-size:13px;margin-bottom:10px}
.muted{color:var(--muted);font-size:13px}
form{margin:0}
"""

def read_env(path):
    cfg = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                m = re.match(r'^([A-Z0-9_]+)="?(.*?)"?$', line)
                if m and not line.startswith("#"):
                    cfg[m.group(1)] = m.group(2)
    except FileNotFoundError:
        pass
    return cfg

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
            m = re.search(r"time=([d.]+)s*ms", out)
            if m:
                info["latency_ms"] = float(m.group(1))
    return info

def panel_status():
    ok, out = run(["systemctl", "is-active", "ayhanx-panel"])
    return out or "unknown"

def public_ip():
    ok, out = run(["curl", "-fsSL", "--max-time", "5", "https://api.ipify.org"])
    return out if ok and out else "unknown"

PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>AyhanX-Tunnel Panel</title><style>{style}</style></head>
<body>
<div class="topbar"><div class="brand"><span class="dot"></span>AyhanX-Tunnel</div>
<div><form method="post" action="/logout"><button class="btn ghost">Sign out</button></form></div></div>
<div class="wrap">
<div class="grid">
<div class="card"><h2>Server</h2>
<table>
<tr><th>Role</th><td>{role}</td></tr>
<tr><th>Public IP</th><td>{public_ip}</td></tr>
<tr><th>GRE interface</th><td>{iface} {gre_state}</td></tr>
<tr><th>GRE peer</th><td>{gre_peer}</td></tr>
<tr><th>GRE latency</th><td>{latency}</td></tr>
</table></div>
<div class="card"><h2>Services</h2><table>
<tr><th>frps</th><td><span class="pill {frps_cls}">{frps}</span></td></tr>
<tr><th>frpc</th><td><span class="pill {frpc_cls}">{frpc}</span></td></tr>
<tr><th>Panel</th><td><span class="pill ok">active</span></td></tr>
</table>
<form method="post" action="/restart"><button class="btn">Restart tunnel</button></form>
</div></div></div></body></html>"""

LOGIN = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>AyhanX-Tunnel — Sign in</title><style>{style}</style></head>
<body><div class="login"><div class="box">
<div class="brand" style="margin-bottom:18px"><span class="dot"></span>AyhanX-Tunnel</div>
<p class="muted">Sign in with the panel password.</p>
{err}
<form method="post" action="/login">
<input type="password" name="password" placeholder="Password" autofocus required>
<button class="btn" style="width:100%">Sign in</button>
</form></div></div></body></html>"""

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
    latency = f"{gre['latency_ms']:.1f} ms" if gre.get("latency_ms") is not None else "—"
    gre_state = '<span class="pill ok">up</span>' if gre["exists"] else '<span class="pill bad">down</span>'
    html_out = PAGE.format(
        style=STYLE, role=html.escape(cfg.get("AX_ROLE", "unset")),
        public_ip=html.escape(cfg.get("AX_PUBLIC_IP") or public_ip()),
        iface=html.escape(cfg.get("AX_IFACE", "—")), gre_state=gre_state,
        gre_peer=html.escape(cfg.get("AX_GRE_PEER", "—")), latency=latency,
        frps=frps, frps_cls=pill(frps), frpc=frpc, frpc_cls=pill(frpc),
    )
    return html_out

def render_nodes():
    cfg = read_env(CONFIG_FILE)
    try:
        with open(NODES_FILE, encoding="utf-8") as f:
            nodes = json.load(f)
    except Exception:
        nodes = []
    out = []
    out.append('<h2 style="margin-bottom:8px">Nodes</h2>')
    for n in nodes:
        p = panel_features.node_probe(n.get("ip", ""))
        lat = f"{p['latency_ms']:.0f} ms" if p["latency_ms"] else "—"
        alive = "✓" if p["alive"] else "✗"
        out.append(f'<div style="margin-bottom:4px">{alive} {html.escape(n.get("name",""))} @ {html.escape(n.get("ip",""))} [{lat}]</div>')
    if not nodes:
        out.append('<p class="muted">No nodes registered.</p>')
    return "".join(out)

def render_logs():
    try:
        ok, out = run(["journalctl", "-n", "100", "--no-pager"])
        text = out if ok and out.strip() else "No logs (needs root + systemd journal)."
    except Exception:
        text = "No logs available."
    return f'<h2 style="margin-bottom:8px">Logs</h2><div class="logbox">{html.escape(text)}</div>'

def render_backups():
    files = panel_features.backup_list(BACKUP_DIR)
    out = []
    out.append('<h2 style="margin-bottom:8px">Backups</h2>')
    for f in files:
        out.append(f'<div>{html.escape(f["name"])} ({f["size"]} bytes, {f["mtime"]})</div>')
    if not files:
        out.append('<p class="muted">No backups yet.</p>')
    return "".join(out)

def render_diagnostics(result=""):
    out = ['<h2 style="margin-bottom:8px">Diagnostics</h2>']
    out.append(f'<div class="logbox">{html.escape(result)}</div>')
    return "".join(out)

def render_settings():
    cfg = read_env(CONFIG_FILE)
    out = ['<h2 style="margin-bottom:8px">Settings</h2>']
    for k in sorted(cfg):
        v = "(hidden)" if k in ("AX_PANEL_PASSWORD", "AX_FRP_TOKEN") else html.escape(cfg[k])
        out.append(f'<div><b>{html.escape(k)}</b>: {v}</div>')
    return "".join(out)

class Handler(BaseHTTPRequestHandler):
    server_version = "AyhanX-Tunnel/1.0"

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

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/":
            if not self._is_authed():
                return self._redirect("/login")
            return self._send(200, render_dashboard())
        if path == "/nodes":
            if not self._is_authed():
                return self._redirect("/login")
            return self._send(200, render_nodes())
        if path == "/logs":
            if not self._is_authed():
                return self._redirect("/login")
            return self._send(200, render_logs())
        if path == "/backups":
            if not self._is_authed():
                return self._redirect("/login")
            return self._send(200, render_backups())
        if path == "/diagnostics":
            if not self._is_authed():
                return self._redirect("/login")
            return self._send(200, render_diagnostics())
        if path == "/settings":
            if not self._is_authed():
                return self._redirect("/login")
            return self._send(200, render_settings())
        if path == "/login":
            if self._is_authed():
                return self._redirect("/")
            return self._send(200, LOGIN.format(style=STYLE, err=""))
        if path == "/health":
            return self._send(200, json.dumps({"ok": True}), ctype="application/json")
        return self._send(404, "<h1>404</h1>")

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path == "/login":
            length = int(self.headers.get("Content-Length") or 0)
            if length > MAX_BODY:
                return self._send(413, "too large")
            body = self.rfile.read(length).decode("utf-8", "replace")
            from urllib.parse import parse_qs
            fields = parse_qs(body, keep_blank_values=True)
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
            return self._send(200, LOGIN.format(
                style=STYLE, err='<p class="err">Wrong password.</p>'))
        if path == "/logout":
            tok = self._cookie_token()
            if tok:
                SESSIONS.pop(tok, None)
            cookie = "ax_session=; Path=/; HttpOnly; Max-Age=0"
            return self._send(303, b"", extra={"Location": "/login", "Set-Cookie": cookie})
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
            return self._redirect("/")
        if path == "/nodes/add":
            if not self._is_authed():
                return self._redirect("/login")
            fields = parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace"), keep_blank_values=True)
            name = fields.get("name", [""])[0].strip()[:32]
            ip = fields.get("ip", [""])[0].strip()[:45]
            role = fields.get("role", ["foreign"])[0]
            if name and ip and re.match(r"^[\w.:-]+$", ip):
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
            if not self._is_authed():
                return self._redirect("/login")
            fields = parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace"), keep_blank_values=True)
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
            if not self._is_authed():
                return self._redirect("/login")
            name = panel_features.backup_create(BACKUP_DIR, [CONFIG_FILE])
            return self._redirect("/backups")
        if path == "/diag/ping":
            if not self._is_authed():
                return self._redirect("/login")
            fields = parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace"), keep_blank_values=True)
            t = fields.get("target", [""])[0].strip()[:64]
            if t:
                ok, out = run(["ping", "-c", "4", "-W", "2", t], timeout=15)
                return self._send(200, render_diagnostics(out))
            return self._redirect("/diagnostics")
        if path == "/diag/port":
            if not self._is_authed():
                return self._redirect("/login")
            fields = parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace"), keep_blank_values=True)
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
        if path == "/watchdog/on" or path == "/watchdog/off":
            if not self._is_authed():
                return self._redirect("/login")
            panel_features.watchdog_set(path == "/watchdog/on")
            return self._redirect("/settings")
        if path == "/settings/password":
            if not self._is_authed():
                return self._redirect("/login")
            fields = parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace"), keep_blank_values=True)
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
    srv = ThreadingHTTPServer((BIND, PORT), Handler)
    print(f"[ayhanx-tunnel] panel listening on http://{BIND}:{PORT}", file=sys.stderr)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass

if __name__ == "__main__":
    main()
