#!/usr/bin/env bash
# tools/entity-inventar.sh -- liefert jede Diagnose-Entity einen Wert? (SOAK-02)
#
# Laeuft ohne Geraet, ohne Netz, gegen die vorhandene Fixture
# docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz (51 Entity-
# Kennungen, drei Buttons ohne Zustand, sensor:ups_realpower_nominal mit NA
# und begruendeter Ausnahme in tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv).
#
# Exitcodes: 0 alle Pruefungen bestanden, 1 mindestens eine Pruefung
# fehlgeschlagen, 2 Aufruffehler (Werkzeug oder Fixture fehlt)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKRIPT="${ROOT}/tools/entity-inventar.sh"
FIXTURE="${ROOT}/docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz"

if [[ ! -f "$SKRIPT" ]]; then
  echo "FAIL - Werkzeug fehlt: ${SKRIPT}"
  exit 2
fi
if [[ ! -f "$FIXTURE" ]]; then
  echo "FAIL - Fixture fehlt: ${FIXTURE}"
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fehler=0
ok() { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; fehler=1; }

fixture="${work}/f.log"
zcat "$FIXTURE" > "$fixture"

# 1) --aus-mitschnitt --ohne-vollstaendigkeit endet mit Exitcode 0.
ausgabe="$("$SKRIPT" --aus-mitschnitt "$fixture" --ohne-vollstaendigkeit 2>&1)"
status=$?
if [[ $status -ne 0 ]]; then
  fail "--aus-mitschnitt --ohne-vollstaendigkeit endet mit Exitcode ${status}, nicht 0:"$'\n'"$ausgabe"
else
  ok "--aus-mitschnitt --ohne-vollstaendigkeit endet mit Exitcode 0"
fi

# 2) Genau drei Entities werden als Button uebersprungen.
if echo "$ausgabe" | grep -q '^3 Entities uebersprungen (Domaene button'; then
  ok "genau drei Button-Entities uebersprungen"
else
  fail "nicht genau drei Button-Entities uebersprungen: $(echo "$ausgabe" | grep 'uebersprungen' || echo '<Zeile fehlt>')"
fi

# 3) Genau eine Entity ist begruendet ausgelassen: sensor:ups_realpower_nominal,
#    mit der Begruendung woertlich aus der Deckungstabelle.
begruendung_tabelle="$(awk -F'\t' '$5=="sensor:ups_realpower_nominal" && $6=="ausgelassen" {print $7}' \
  "${ROOT}/tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv")"
skip_zeilen="$(echo "$ausgabe" | grep -c '^SKIP - ')"
if [[ "$skip_zeilen" -ne 1 ]]; then
  fail "nicht genau eine SKIP-Zeile (gezaehlt: ${skip_zeilen})"
elif ! echo "$ausgabe" | grep -q "^SKIP - sensor:ups_realpower_nominal ohne Wert, begruendet ausgelassen: ${begruendung_tabelle}\$"; then
  fail "SKIP-Zeile fuer sensor:ups_realpower_nominal fehlt oder Begruendung weicht von der Tabelle ab"
else
  ok "genau eine begruendete Ausnahme: sensor:ups_realpower_nominal, Begruendung aus der Tabelle"
fi

# 4) Keine Entity wird als FAIL gemeldet.
fail_zeilen="$(echo "$ausgabe" | grep -c '^FAIL - ')"
if [[ "$fail_zeilen" -ne 0 ]]; then
  fail "es werden ${fail_zeilen} FAIL-Zeile(n) gemeldet, erwartet 0:"$'\n'"$(echo "$ausgabe" | grep '^FAIL - ')"
else
  ok "keine Entity wird als FAIL gemeldet"
fi

# 5) Rotbeweis: eine beliebige andere Entity (nicht die begruendet
#    ausgelassene) kuenstlich auf "unknown" gesetzt -> Exitcode 1, genau diese
#    Entity wird genannt.
kaputt="${work}/kaputt.log"
python3 - "$fixture" "$kaputt" <<'PY'
import re, sys
quelle, ziel = sys.argv[1], sys.argv[2]
zeilen = open(quelle, encoding="utf-8").readlines()
# tools/entity-inventar.sh haelt den LETZTEN gesehenen Zustand je Kennung fest
# -- die letzte Fundstelle mutieren, sonst ueberschreibt eine spaetere,
# unveraenderte Zeile die kuenstliche Aenderung wieder.
ziel_index = None
for i, z in enumerate(zeilen):
    if '"id":"sensor/Battery Charge"' in z and '"state":"100' in z:
        ziel_index = i
if ziel_index is None:
    raise SystemExit("Zielzeile 'sensor/Battery Charge' nicht gefunden")
zeilen[ziel_index] = re.sub(r'"state":"[^"]*"', '"state":"unknown"', zeilen[ziel_index])
open(ziel, "w", encoding="utf-8").writelines(zeilen)
PY
if [[ $? -ne 0 ]]; then
  fail "Rotbeweis-Fixture konnte nicht erzeugt werden"
else
  ausgabe_kaputt="$("$SKRIPT" --aus-mitschnitt "$kaputt" --ohne-vollstaendigkeit 2>&1)"
  status_kaputt=$?
  if [[ $status_kaputt -ne 1 ]]; then
    fail "Rotbeweis: Exitcode ${status_kaputt}, erwartet 1"
  elif ! echo "$ausgabe_kaputt" | grep -q '^FAIL - sensor:battery_level '; then
    fail "Rotbeweis: sensor:battery_level wird nicht als FAIL genannt"
  else
    ok "Rotbeweis: kuenstlich auf unknown gesetzte Entity wird als FAIL erkannt (Exitcode 1)"
  fi
fi

# 6) Ohne --ohne-vollstaendigkeit gegen dieselbe (historische) Fixture:
#    Exitcode 1, mindestens eine Entity genannt, die erst nach dem 2026-08-25
#    hinzugekommen ist (02-01 ergaenzt parallel zwei Entities -- keine feste
#    Anzahl erwarten).
ausgabe_voll="$("$SKRIPT" --aus-mitschnitt "$fixture" 2>&1)"
status_voll=$?
if [[ $status_voll -ne 1 ]]; then
  fail "Lauf ohne --ohne-vollstaendigkeit: Exitcode ${status_voll}, erwartet 1"
elif ! echo "$ausgabe_voll" | grep -q 'nie im Strom aufgetaucht'; then
  fail "Lauf ohne --ohne-vollstaendigkeit nennt keine fehlende Entity"
else
  ok "Rueckrichtung (YAML->Strom) greift: fehlende Entities werden benannt, Schalter schaltet sie ab (Pruefung 1)"
fi

exit $fehler
