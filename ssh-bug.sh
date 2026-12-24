#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Användning: $0 <ip-eller-host> [ssh_user] [ssh_port] [pub_key]" >&2
    exit 1
}

HOST="${1:-}"
[[ -z "$HOST" ]] && usage

SSH_USER="${2:-${SSH_USER:-XXX}}"
SSH_PORT="${3:-${SSH_PORT:-22}}"
PUB_KEY="${4:-${PUB_KEY:-$HOME/.ssh/id_ed25519.pub}}"
TARGET="${SSH_USER}@${HOST}"

echo "==> 1. Ominstallerar sudo på ${TARGET}:${SSH_PORT} via su..."
if [[ -n "${ROOT_PASS:-}" ]] && command -v expect >/dev/null 2>&1; then
    expect -c '
        set timeout 120
        set target [lindex $argv 0]
        set port   [lindex $argv 1]
        set pass   [lindex $argv 2]

        spawn ssh -t -p $port $target
        expect {
            -re "(?i)password:" { send "$pass\r"; exp_continue }
            -re "(?i)(yes/no)"   { send "yes\r"; exp_continue }
            -re "(\$|#|❯) $"    {}
        }
        send "su -\r"
        expect {
            -re "(?i)password:" { send "$pass\r" }
        }
        expect "# "
        send "apt-get update && apt-get install --reinstall -y sudo\r"
        expect "# "
        send "exit\r"
        expect {
            -re "(\$|#|❯) $" {}
        }
        send "exit\r"
        expect eof
    ' "$TARGET" "$SSH_PORT" "$ROOT_PASS"
else
    # Interaktivt läge: du skriver SSH- och root-lösenord som vanligt
    ssh -t -p "$SSH_PORT" "$TARGET" \
        "su -c 'apt-get update && apt-get install --reinstall -y sudo' && exit"
fi

echo "==> 2. Kopierar SSH-nyckel (${PUB_KEY}) till ${TARGET}..."
if [[ -f "$PUB_KEY" ]]; then
    ssh-copy-id -i "$PUB_KEY" -p "$SSH_PORT" "$TARGET"
else
    ssh-copy-id -p "$SSH_PORT" "$TARGET"
fi

echo "==> 3. Ansluter på nytt till ${TARGET}..."
exec ssh -p "$SSH_PORT" "$TARGET"

# 🄯 (GPLv3)olivesten "niclas.olivesten@gmail.com" https://github.com/olivesten

