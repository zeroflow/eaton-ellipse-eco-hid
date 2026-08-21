#!/usr/bin/env bash
# Deckungsabgleich: jede Usage der Ellipse ECO erreicht NUT-Server und
# ESPHome-Entities -- oder ist mit Begruendung als offen markiert.
#
# Laeuft ohne Geraet. Grundwahrheit ist der eingecheckte Report-Deskriptor
# (tests/fixtures/eaton-ellipse-eco.rdesc.hex), ausgewertet zur Tabelle
# tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TABLE="${ROOT}/tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv"

if [[ ! -f "$TABLE" ]]; then
  echo "FAIL - Deckungstabelle fehlt: ${TABLE}"
  exit 1
fi
if [[ ! -d "${ROOT}/esphome-components/components" ]]; then
  echo "FAIL - Komponentenquellen fehlen: ${ROOT}/esphome-components/components"
  exit 1
fi

exec python3 "${ROOT}/tests/hid_coverage.py" --root "$ROOT" --table "$TABLE"
