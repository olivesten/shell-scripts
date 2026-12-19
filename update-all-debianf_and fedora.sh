#!/usr/bin/env bash
set -euo pipefail

SUBNET=""
HOSTS_FILE=""
SSH_USER=""
SSH_PORT="22"
SSH_KEY=""
JOBS="10"
TIMEOUT="2"
DRY_RUN=0
REBOOT_CHECK=0
LOG_DIR="/var/log/lan-update"
RUN_ID="$(date '+%Y%m%d-%H%M%S')"

usage() {
  cat <<EOF
Användning: $0 [alternativ]

Upptäcker och uppdaterar Debian/Ubuntu- och Fedora-klienter på LAN:et via SSH.

Alternativ:
  -s, --subnet CIDR      Nätverk att skanna, t.ex. 192.168.1.0/24
  -f, --hosts-file FIL   Fil med IP/värdnamn (en per rad, # för kommentarer)
  -u, --user ANVÄNDARE   SSH-användare (standard: nuvarande användare)
  -p, --port PORT        SSH-port (standard: 22)
  -i, --identity FIL     SSH-privatnyckel
  -j, --jobs ANTAL       Max parallella SSH-jobb (standard: 10)
  -t, --timeout SEK      Timeout för port-/anslutningskontroll (standard: 2)
  -n, --dry-run          Endast kontrollera uppdateringar utan att installera
  -r, --reboot-check     Kontrollera om omstart krävs efter uppdatering
  -d, --log-dir KAT      Loggkatalog (standard: $LOG_DIR)
  -h, --help             Visa denna hjälp
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--subnet) SUBNET="$2"; shift 2 ;;
    -f|--hosts-file) HOSTS_FILE="$2"; shift 2 ;;
    -u|--user) SSH_USER="$2"; shift 2 ;;
    -p|--port) SSH_PORT="$2"; shift 2 ;;
    -i|--identity) SSH_KEY="$2"; shift 2 ;;
    -j|--jobs) JOBS="$2"; shift 2 ;;
    -t|--timeout) TIMEOUT="$2"; shift 2 ;;
    -n|--dry-run) DRY_RUN=1; shift ;;
    -r|--reboot-check) REBOOT_CHECK=1; shift ;;
    -d|--log-dir) LOG_DIR="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Okänd flagga: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$SUBNET" && -z "$HOSTS_FILE" ]]; then
  echo "Fel: Ange --subnet eller --hosts-file." >&2
  usage
  exit 1
fi

mkdir -p "$LOG_DIR/$RUN_ID"
HOSTS_TMP="$(mktemp)"
RESULTS_TMP="$(mktemp)"
trap 'rm -f "$HOSTS_TMP" "$RESULTS_TMP"' EXIT

# --- 1. Hämta värdar från fil ---
if [[ -n "$HOSTS_FILE" ]]; then
  grep -Ev '^\s*(#|$)' "$HOSTS_FILE" | awk '{print $1}' >> "$HOSTS_TMP"
fi

# --- 2. Skanna subnät efter öppen SSH-port ---
expand_ipv4_cidr() {
  local cidr="$1"
  local ip="${cidr%/*}"
  local mask="${cidr#*/}"

  if ! [[ "$mask" =~ ^[0-9]+$ ]] || (( mask < 16 || mask > 30 )); then
    echo "Fel: Stödjer endast IPv4 /16 till /30 (fick: $cidr)." >&2
    exit 1
  fi

  IFS=. read -r o1 o2 o3 o4 <<< "$ip"
  local ip_int=$(( (o1 << 24) + (o2 << 16) + (o3 << 8) + o4 ))
  local host_bits=$(( 32 - mask ))
  local total=$(( 1 << host_bits ))
  local net_int=$(( ip_int & (0xFFFFFFFF << host_bits) ))

  local i
  for (( i = 1; i < total - 1; i++ )); do
    local cur=$(( net_int + i ))
    printf '%d.%d.%d.%d\n' \
      $(( (cur >> 24) & 255 )) \
      $(( (cur >> 16) & 255 )) \
      $(( (cur >> 8) & 255 )) \
      $(( cur & 255 ))
  done
}

scan_ssh_port() {
  local ip="$1"
  if command -v nc >/dev/null 2>&1; then
    nc -z -w "$TIMEOUT" "$ip" "$SSH_PORT" >/dev/null 2>&1 && echo "$ip"
  elif command -v timeout >/dev/null 2>&1; then
    timeout "$TIMEOUT" bash -c "exec 3<>/dev/tcp/$ip/$SSH_PORT" >/dev/null 2>&1 && echo "$ip"
  fi
}

if [[ -n "$SUBNET" ]]; then
  echo "Skannar $SUBNET efter SSH på port $SSH_PORT..."
  if command -v nmap >/dev/null 2>&1; then
    nmap -n -p "$SSH_PORT" --open -T4 "$SUBNET" -oG - \
      | awk '/Ports:/{print $2}' >> "$HOSTS_TMP"
  else
    export SSH_PORT TIMEOUT
    export -f scan_ssh_port
    expand_ipv4_cidr "$SUBNET" | xargs -r -P "$(( JOBS * 4 ))" -n 1 bash -c 'scan_ssh_port "$1"' _ >> "$HOSTS_TMP"
  fi
fi

sort -u -o "$HOSTS_TMP" "$HOSTS_TMP"
TOTAL_HOSTS="$(wc -l < "$HOSTS_TMP" | tr -d ' ')"

if [[ "$TOTAL_HOSTS" -eq 0 ]]; then
  echo "Inga aktiva SSH-klienter hittades."
  exit 0
fi

echo "Hittade $TOTAL_HOSTS klient(er). Loggar sparas i $LOG_DIR/$RUN_ID"

# --- 3. SSH-flaggor ---
SSH_OPTS=(
  -p "$SSH_PORT"
  -o BatchMode=yes
  -o ConnectTimeout="$TIMEOUT"
  -o StrictHostKeyChecking=accept-new
)
[[ -n "$SSH_KEY" ]] && SSH_OPTS+=(-i "$SSH_KEY")

# --- 4. Uppdateringsfunktion per klient ---
update_host() {
  local host="$1"
  local target="$host"
  [[ -n "$SSH_USER" ]] && target="${SSH_USER}@${host}"
  local host_log="$LOG_DIR/$RUN_ID/${host//[^a-zA-Z0-9._-]/_}.log"

  local remote_script
  remote_script=$(cat <<EOF
set -euo pipefail
DRY_RUN=$DRY_RUN
REBOOT_CHECK=$REBOOT_CHECK

if [[ "\$(id -u)" -ne 0 ]]; then
  SUDO="sudo -n"
else
  SUDO=""
fi

OS_ID=""
if [[ -r /etc/os-release ]]; then
  . /etc/os-release
  OS_ID="\${ID:-}"
fi

if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  if [[ "\$DRY_RUN" -eq 1 ]]; then
    \$SUDO apt-get update -qq
    apt-get -s dist-upgrade | grep -E '^Inst ' || true
    echo "STATUS=DRY_RUN_DEBIAN"
  else
    \$SUDO apt-get update -qq
    \$SUDO apt-get -y dist-upgrade
    \$SUDO apt-get -y autoremove
    \$SUDO apt-get -y autoclean
    if [[ "\$REBOOT_CHECK" -eq 1 && -f /var/run/reboot-required ]]; then
      echo "REBOOT=YES"
    else
      echo "REBOOT=NO"
    fi
    echo "STATUS=OK_DEBIAN"
  fi
elif command -v dnf >/dev/null 2>&1; then
  if [[ "\$DRY_RUN" -eq 1 ]]; then
    \$SUDO dnf -q check-update || true
    echo "STATUS=DRY_RUN_FEDORA"
  else
    \$SUDO dnf -y upgrade --refresh
    \$SUDO dnf -y autoremove
    if [[ "\$REBOOT_CHECK" -eq 1 ]] && command -v needs-restarting >/dev/null 2>&1; then
      if needs-restarting -r >/dev/null 2>&1; then
        echo "REBOOT=NO"
      else
        echo "REBOOT=YES"
      fi
    else
      echo "REBOOT=UNKNOWN"
    fi
    echo "STATUS=OK_FEDORA"
  fi
else
  echo "STATUS=UNSUPPORTED_\${OS_ID:-unknown}"
  exit 2
fi
EOF
)

  if ssh "${SSH_OPTS[@]}" "$target" "bash -s" <<< "$remote_script" > "$host_log" 2>&1; then
    local status reboot
    status="$(awk -F= '/^STATUS=/{print $2}' "$host_log" | tail -n1)"
    reboot="$(awk -F= '/^REBOOT=/{print $2}' "$host_log" | tail -n1)"
    printf '%s\t%s\t%s\n' "$host" "${status:-OK}" "${reboot:--}" >> "$RESULTS_TMP"
    echo "[OK]  $host (${status:-OK}${reboot:+, reboot=$reboot})"
  else
    printf '%s\t%s\t%s\n' "$host" "FAIL" "-" >> "$RESULTS_TMP"
    echo "[FEL] $host (se $host_log)"
  fi
}

export SSH_USER LOG_DIR RUN_ID DRY_RUN REBOOT_CHECK RESULTS_TMP
export -f update_host
# Packa SSH_OPTS i en sträng för xargs
SSH_OPTS_STR="${SSH_OPTS[*]}"
export SSH_OPTS_STR

xargs -r -P "$JOBS" -n 1 bash -c '
  eval "SSH_OPTS=($SSH_OPTS_STR)"
  update_host "$1"
  # 🄯 (GPLv3)olivesten "niclas.olivesten@gmail.com" https://github.com/olivesten

' _ < "$HOSTS_TMP"

# --- 5. Sammanfattning ---
echo ""
echo "=== Sammanfattning ($RUN_ID) ==="
printf '%-18s %-20s %-10s\n' "VÄRD" "STATUS" "OMSTART"
sort "$RESULTS_TMP" | awk -F'\t' '{printf "%-18s %-20s %-10s\n", $1, $2, $3}'

fail_count="$(awk -F'\t' '$2=="FAIL"{c++} END{print c+0}' "$RESULTS_TMP")"
exit $(( fail_count > 0 ? 1 : 0 ))
