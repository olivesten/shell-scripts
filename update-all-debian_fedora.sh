#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Användning:
  ./update-ssh.sh [användare@]värd [extra-ssh-flaggor...]

Exempel:
  ./update-ssh.sh admin@server1.example.com
  ./update-ssh.sh -p 2222 root@192.168.1.50
EOF
    exit 1
}

if [ "$#" -lt 1 ]; then
    usage
fi

TARGET="$1"
shift
SSH_OPTS=("$@")

# -t behövs om sudo på fjärrdatorn ber om lösenord
ssh -t "${SSH_OPTS[@]}" "$TARGET" '
set -euo pipefail

if [ ! -r /etc/os-release ]; then
    echo "Fel: Kan inte läsa /etc/os-release." >&2
    exit 1
fi

. /etc/os-release
DISTRO_ID="${ID:-}"
ID_LIKE_VAL="${ID_LIKE:-}"

if [ "$DISTRO_ID" = "debian" ] || [[ "$ID_LIKE_VAL" == *debian* ]]; then
    echo "Identifierade Debian/APT-baserat system (${PRETTY_NAME:-$DISTRO_ID})..."
    export DEBIAN_FRONTEND=noninteractive
    sudo apt-get update
    sudo apt-get upgrade -y
    sudo apt-get autoremove -y
elif [ "$DISTRO_ID" = "fedora" ] || [[ "$ID_LIKE_VAL" == *fedora* ]]; then
    echo "Identifierade Fedora/DNF-baserat system (${PRETTY_NAME:-$DISTRO_ID})..."
    sudo dnf upgrade --refresh -y
    sudo dnf autoremove -y
else
    echo "Fel: Okänd distribution (${PRETTY_NAME:-$DISTRO_ID})." >&2
    exit 1
fi
'
# 🄯 (GPLv3)olivesten "niclas.olivesten@gmail.com" https://github.com/olivesten
