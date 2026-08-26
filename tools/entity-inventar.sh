#!/usr/bin/env bash
# Entity-Inventar: liefert jede Diagnose-Entity einen Wert? (SOAK-02)
#
# Beantwortet die Frage mechanisch statt per Augenschein: jede Entity aus dem
# /events-Strom mit nicht-leerem Zustand gilt als "liefert einen Wert". Eine
# Entity ohne Wert ist ein Verstoss (FAIL) -- ausser die zugehoerige Zeile in
# tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv traegt den Status
# "ausgelassen" samt Begruendung; dann SKIP mit genau dieser Begruendung.
# Diese Tabelle ist die EINZIGE Quelle der Ausnahmen -- es wird keine zweite,
# driftende Liste gepflegt. Buttons haben bauartbedingt keinen Zustand und
# werden uebersprungen, nicht bewertet.
#
# Aufruf:
#   tools/entity-inventar.sh                          live, 30s Sammelzeit
#   tools/entity-inventar.sh --sekunden 60             laenger sammeln
#   tools/entity-inventar.sh --aus-mitschnitt <datei>  vorhandenes Protokoll auswerten
#   tools/entity-inventar.sh --ohne-vollstaendigkeit   Rueckrichtung abschalten
#                                                       (YAML->Strom; fuer
#                                                       historische Mitschnitte,
#                                                       die juengere Entities
#                                                       noch nicht kennen)
#
# Geraetename und Digest-Zugangsdaten werden wie in tools/ausfall-mitschnitt.sh
# aus eaton-ellipse-eco.yaml und secrets.yaml ermittelt; GERAET=... ueberschreibt.
#
# Exitcodes:
#   0  jede Entity liefert einen Wert oder ist begruendet ausgenommen
#   1  mindestens eine Entity ohne Wert und ohne Begruendung
#   2  Aufruffehler
#   3  Geraet nicht erreichbar
set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TABELLE="${PROJECT_DIR}/tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv"
YAML="${PROJECT_DIR}/eaton-ellipse-eco.yaml"

hilfe() { awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "${BASH_SOURCE[0]}"; }

auswerten() {
  local strom="$1" vollstaendigkeit="$2"
  [[ -r "$strom" ]] || { echo "Fehler: Protokoll ${strom} nicht lesbar." >&2; exit 2; }
  [[ -r "$TABELLE" ]] || { echo "Fehler: Deckungstabelle fehlt: ${TABELLE}" >&2; exit 2; }
  [[ -r "$YAML" ]] || { echo "Fehler: ${YAML} fehlt." >&2; exit 2; }
  python3 - "$strom" "$TABELLE" "$YAML" "$PROJECT_DIR" "$vollstaendigkeit" <<'PY'
import json, pathlib, re, sys

strom_pfad, tabelle_pfad, yaml_pfad, projekt_dir, vollstaendigkeit = sys.argv[1:6]
vollstaendigkeit = vollstaendigkeit == "1"

sys.path.insert(0, str(pathlib.Path(projekt_dir) / "tests"))
import hid_coverage as hc  # noqa: E402  -- Wiederverwendung des Tabellen-Parsers

LEER_ZUSTAENDE = {"", "na", "unknown", "unavailable", "nan"}
PLATFORMEN = {"sensor", "binary_sensor", "text_sensor", "number"}


def yaml_ups_hid_entities(text):
    """domain/name -> platform:type, nur platform: ups_hid-Eintraege.

    Zeilenbasiert wie yaml_entities() in tests/hid_coverage.py: !secret-Tags
    lassen einen Standardparser scheitern. "type:" steht in jedem Eintrag vor
    "name:" (bestehende Konvention in eaton-ellipse-eco.yaml). button-Eintraege
    haben kein "type:"-Feld und werden deshalb nie gemappt -- sie werden ohnehin
    unabhaengig von jeder Abbildung uebersprungen (Domaene button).
    """
    found = {}
    platform, in_item, is_ups_hid, aktueller_typ = None, False, False, None
    for line in text.splitlines():
        if re.match(r"^[a-z_]+:\s*$", line):
            platform = line.split(":", 1)[0]
            in_item = False
            aktueller_typ = None
            continue
        if platform not in PLATFORMEN:
            continue
        if re.match(r"^\s+-\s", line):
            in_item = True
            is_ups_hid = "platform: ups_hid" in line
            aktueller_typ = None
            continue
        if in_item and "platform: ups_hid" in line:
            is_ups_hid = True
        m_typ = re.match(r"^\s+type:\s*(\w+)\s*$", line)
        if m_typ and in_item and is_ups_hid:
            aktueller_typ = m_typ.group(1)
            continue
        m_name = re.match(r'^\s+name:\s*"?([^"\n]*?)"?\s*$', line)
        if m_name and in_item and is_ups_hid and aktueller_typ:
            found[f"{platform}/{m_name.group(1)}"] = f"{platform}:{aktueller_typ}"
    return found


def stream_zustaende(pfad):
    """id -> letzter gesehener Zustand. Datensaetze ohne "id" (ping) und nicht
    deutbare Zeilen werden still uebergangen."""
    zustand = {}
    for roh in open(pfad, encoding="utf-8", errors="replace"):
        m = re.match(r"^\d\d:\d\d:\d\d\.\d+ data: (.*)$", roh.rstrip("\n"))
        if not m or not m.group(1).startswith("{"):
            continue
        try:
            d = json.loads(m.group(1))
        except Exception:
            continue
        eid = d.get("id")
        if not eid:
            continue
        zustand[eid] = d.get("state", "")
    return zustand


yaml_text = pathlib.Path(yaml_pfad).read_text(encoding="utf-8")
mapping = yaml_ups_hid_entities(yaml_text)

rows, tabellen_probleme = hc.load_table(pathlib.Path(tabelle_pfad))
for p in tabellen_probleme:
    print(f"FAIL - Deckungstabelle: {p}")
ausgelassen = {
    r.esphome_entity: r.begruendung
    for r in rows
    if r.status == "ausgelassen" and r.esphome_entity != "-"
}

zustaende = stream_zustaende(strom_pfad)

ok, skip, fail, buttons = [], [], [], []
for eid in sorted(zustaende):
    domain = eid.split("/", 1)[0]
    if domain == "button":
        buttons.append(eid)
        continue
    kennung = mapping.get(eid, eid)
    zustand = zustaende[eid]
    leer = str(zustand).strip().lower() in LEER_ZUSTAENDE
    if not leer:
        ok.append((kennung, zustand))
    elif kennung in ausgelassen:
        skip.append((kennung, ausgelassen[kennung]))
    else:
        fail.append((kennung, "ohne Wert"))

if vollstaendigkeit:
    for eid, kennung in sorted(mapping.items()):
        if eid not in zustaende:
            fail.append((kennung, "nie im Strom aufgetaucht"))

for kennung, zustand in ok:
    print(f"ok   - {kennung} = {zustand}")
for kennung, begruendung in skip:
    print(f"SKIP - {kennung} ohne Wert, begruendet ausgelassen: {begruendung}")
for kennung, grund in fail:
    print(f"FAIL - {kennung} {grund}")

print()
print(f"{len(buttons)} Entities uebersprungen (Domaene button, kein Zustand bauartbedingt)")
print(f"ok={len(ok)} SKIP={len(skip)} FAIL={len(fail)}")
if not vollstaendigkeit:
    print("(--ohne-vollstaendigkeit: Rueckrichtung YAML->Strom abgeschaltet)")

sys.exit(1 if fail or tabellen_probleme else 0)
PY
}

sekunden=30
modus="live"
protokoll=""
vollstaendigkeit=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|--hilfe|hilfe) hilfe; exit 0 ;;
    --aus-mitschnitt) shift; [[ -n "${1:-}" ]] || { echo "Fehler: --aus-mitschnitt braucht ein Protokoll." >&2; exit 2; }; modus="datei"; protokoll="$1"; shift ;;
    --sekunden) shift; [[ -n "${1:-}" ]] || { echo "Fehler: --sekunden braucht eine Zahl." >&2; exit 2; }; sekunden="$1"; shift ;;
    --ohne-vollstaendigkeit) vollstaendigkeit=0; shift ;;
    *) echo "Fehler: unbekannte Option '$1'." >&2; echo >&2; hilfe >&2; exit 2 ;;
  esac
done

if [[ "$modus" == "datei" ]]; then
  auswerten "$protokoll" "$vollstaendigkeit"
  exit $?
fi

# Live-Sammlung: Geraetename und Zugangsdaten wie in tools/ausfall-mitschnitt.sh
# ermitteln. Netrc statt "-u nutzer:kennwort" auf der Kommandozeile -- Konsistenz
# mit der T-02-03-Haertung dort, curls eigene Prozessliste bleibt frei von
# Zugangsdaten.
nutzer="$(sed -n 's/^web_username:[[:space:]]*//p' "${PROJECT_DIR}/secrets.yaml" 2>/dev/null | tr -d '"' | tail -1)"
kennwort="$(sed -n 's/^web_password:[[:space:]]*//p' "${PROJECT_DIR}/secrets.yaml" 2>/dev/null | tr -d '"' | tail -1)"
geraet="${GERAET:-}"
if [[ -z "$geraet" ]]; then
  geraet="$(sed -n 's/^[[:space:]]*device_name:[[:space:]]*//p' "${PROJECT_DIR}/eaton-ellipse-eco.yaml" | head -1 | tr -d '"')"
fi

zugang=()
if [[ -n "$nutzer" ]]; then
  netrc_dir="$(mktemp -d)"
  chmod 700 "$netrc_dir"
  trap 'rm -rf "$netrc_dir"' EXIT
  netrc_datei="${netrc_dir}/netrc"
  printf 'machine %s\nlogin %s\npassword %s\n' "$geraet" "$nutzer" "$kennwort" > "$netrc_datei"
  chmod 600 "$netrc_datei"
  zugang=(--digest --netrc-file "$netrc_datei")
fi

if ! curl -s -o /dev/null --max-time 8 ${zugang[@]+"${zugang[@]}"} "http://${geraet}/" ; then
  echo "Fehler: ${geraet} ist nicht erreichbar. Adresse per GERAET=... vorgeben." >&2
  exit 3
fi

sammel_datei="$(mktemp)"
trap 'rm -f "$sammel_datei"; [[ -n "${netrc_dir:-}" ]] && rm -rf "$netrc_dir"' EXIT
echo "Sammle ${sekunden}s gegen http://${geraet}/events ..." >&2
curl -s -N --connect-timeout 3 --max-time "$sekunden" ${zugang[@]+"${zugang[@]}"} \
     "http://${geraet}/events" 2>/dev/null \
  | while IFS= read -r zeile; do printf '%s %s\n' "$(date +%H:%M:%S.%3N)" "$zeile"; done > "$sammel_datei"

auswerten "$sammel_datei" "$vollstaendigkeit"
exit $?
