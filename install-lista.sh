#!/usr/bin/env bash
set -euo pipefail

LISTFIL="${1:-paketlista.txt}"

if [ ! -f "$LISTFIL" ]; then
    echo "Fel: Filen '$LISTFIL' finns inte."
    exit 1
fi

# Stödjer både formatet "paketnamn\tinstall" (från dpkg --get-selections)
# och rena listor med ett paketnamn per rad.
PAKET=()
while IFS= read -r rad || [ -n "$rad" ]; do
    # Ta bort kommentarer och inledande/avslutande blanksteg
    rad="${rad%%#*}"
    rad="$(echo "$rad" | xargs)"
    [ -z "$rad" ] && continue

    if [[ "$rad" == *[[:space:]]* ]]; then
        namn="$(echo "$rad" | awk '{print $1}')"
        status="$(echo "$rad" | awk '{print $2}')"
        if [ "$status" = "install" ]; then
            PAKET+=("$namn")
        fi
    else
        PAKET+=("$rad")
    fi
done < "$LISTFIL"

if [ ${#PAKET[@]} -eq 0 ]; then
    echo "Inga paket att installera hittades i '$LISTFIL'."
    exit 0
fi

echo "Uppdaterar paketlistor..."
sudo apt-get update

echo "Installerar ${#PAKET[@]} paket..."
sudo apt-get install -y "${PAKET[@]}"

echo "Klart!"
# 🄯 (GPLv3)olivesten "niclas.olivesten@gmail.com" https://github.com/olivesten
