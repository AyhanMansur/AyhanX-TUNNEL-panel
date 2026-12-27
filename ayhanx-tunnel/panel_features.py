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
