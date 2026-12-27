#!/usr/bin/env bash
# Syntax and structure checks for AyhanX-Tunnel
set -uo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

echo "[1/4] bash syntax: ayhanx-tunnel.sh"
bash -n "$DIR/ayhanx-tunnel.sh" || fail=1

echo "[2/4] bash syntax: install.sh"
bash -n "$DIR/install.sh" || fail=1

echo "[3/4] python syntax: panel.py"
python3 -c "import py_compile; py_compile.compile('$DIR/panel.py', doraise=True)" || fail=1

echo "[4/4] systemd unit files present"
for u in ayhanx-gre ayhanx-frps ayhanx-frpc ayhanx-panel; do
    [[ -f "$DIR/$u.service" ]] || { echo "missing: $u.service"; fail=1; }
done

if [[ $fail -eq 0 ]]; then
    echo "ALL CHECKS PASSED"
else
    echo "SOME CHECKS FAILED"
fi
exit $fail
