#!/usr/bin/env bash
set -euo pipefail

# Datumstämpel för filnamn
DATE_TAG="$(date +%F)"
OUT_DIR="${1:-.}"

mkdir -p "$OUT_DIR"

MANUAL_FILE="${OUT_DIR}/debian-manual-packages-${DATE_TAG}.txt"
SELECTIONS_FILE="${OUT_DIR}/debian-dpkg-selections-${DATE_TAG}.txt"

# 1. Exportera paket som användaren/administratören manuellt installerat
apt-mark showmanual | sort -u > "$MANUAL_FILE"

# 2. Exportera aktuella dpkg-val (endast paket som är installerade)
dpkg --get-selections | awk '$2 == "install" {print $1}' | sort -u > "$SELECTIONS_FILE"

echo "Exporterade manuella paket till: $MANUAL_FILE ($(wc -l < "$MANUAL_FILE") paket)"
echo "Exporterade dpkg-val till:      $SELECTIONS_FILE ($(wc -l < "$SELECTIONS_FILE") paket)"


# 🄯 (GPLv3)olivesten "niclas.olivesten@gmail.com" https://github.com/olivesten
