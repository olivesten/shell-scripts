#!/bin/bash

if [ -f /var/run/reboot-required ]; then
    echo "⚠️  Systemet behöver startas om!"

    # Kolla om det finns en lista på vilka paket som kräver omstarten
    if [ -f /var/run/reboot-required.pkgs ]; then
        echo "Följande paket kräver omstart:"
        cat /var/run/reboot-required.pkgs | sed 's/^/  - /'
    fi
    exit 1
else
    echo "✅ Ingen omstart behövs."
    exit 0
fi

# 🄯 (GPLv3)olivesten "niclas.olivesten@gmail.com" https://github.com/olivesten
