#!/usr/bin/env bash
# Mitschnitt eines provozierten Ausfalls -- die Beobachtungsseite der
# UAT-Pruefpunkte 1, 3, 5 und 6 aus Phase 01.
#
# Wozu: Diese Pruefpunkte brauchen einen echten USB-Abriss oder Netzausfall. Der
# Ausloeser ist Handarbeit (Stecker ziehen), das Protokollieren nicht. Der
# Webserver liefert unter /events Entity-Zustaende UND den DEBUG-Logstrom im
# selben Kanal -- damit ist der Vergleich "was meldet die Entity" gegen "was sagt
# das Log" hinterher belegbar, statt aus dem Gedaechtnis rekonstruiert.
#
# Der Mitschnitt ueberlebt Neustarts des Geraets: bricht die Verbindung ab,
# verbindet sich das Skript neu und vermerkt das im Protokoll. Genau der Fall,
# den Erholungsstufe 4 ausloest.
#
# Aufruf:
#   tools/ausfall-mitschnitt.sh                       30 Minuten mitschreiben
#   MINUTEN=90 tools/ausfall-mitschnitt.sh            laenger
#   tools/ausfall-mitschnitt.sh /pfad/protokoll.log   eigener Ablageort
#
# Danach auswerten:
#   tools/ausfall-mitschnitt.sh --auswerten <protokoll.log>
#
# Exitcodes: 0 fertig, 2 Aufruffehler, 3 Geraet nicht erreichbar
set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
minuten="${MINUTEN:-30}"

hilfe() { awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "${BASH_SOURCE[0]}"; }

auswerten() {
  local log="$1"
  [[ -r "$log" ]] || { echo "Protokoll ${log} nicht lesbar." >&2; exit 2; }
  python3 - "$log" <<'PY'
import json, re, sys
pfad = sys.argv[1]
interessant = ["Erholungsfehler Stufe", "Letzter Erholungsgrund", "Letzte Erholung",
               "USB Recovery", "USB State", "USB Devices", "Sekunden seit letztem",
               "UPS Online", "UPS On Battery", "UPS Low Battery", "Reset Reason"]
verlauf, letzter, abbrueche = [], {}, []
loglines = []
for roh in open(pfad, encoding="utf-8", errors="replace"):
    if roh.startswith("### "):
        abbrueche.append(roh.strip()); continue
    m = re.match(r"^(\d\d:\d\d:\d\d\.\d+) data: (.*)$", roh.rstrip("\n"))
    if not m:
        continue
    ts, nutz = m.group(1), m.group(2)
    if not nutz.startswith("{"):
        text = re.sub(r"\x1b\[[0-9;]*m", "", nutz)
        if re.search(r"recover|Recovery|reboot|Reboot|FEHLER|ERROR|\[E\]|\[W\]", text):
            loglines.append((ts, text))
        continue
    try:
        d = json.loads(nutz)
    except Exception:
        continue
    eid = d.get("id", "")
    if not any(w in eid for w in interessant):
        continue
    zustand = d.get("state", "")
    if letzter.get(eid) != zustand:
        verlauf.append((ts, eid, letzter.get(eid), zustand))
        letzter[eid] = zustand

print("=== Verbindungsabbrueche (Neustart des Geraets?) ===")
for a in abbrueche or ["  keine"]:
    print(" ", a)
print("\n=== Zustandswechsel der Erholungs-Entities ===")
if not verlauf:
    print("  keine -- im Mitschnittzeitraum ist nichts passiert")
for ts, eid, alt, neu in verlauf:
    print(f"  {ts}  {eid:44s} {alt!r} -> {neu!r}")
print("\n=== Auffaellige Logzeilen (Erholung, Fehler, Warnungen) ===")
if not loglines:
    print("  keine")
for ts, t in loglines[:200]:
    print(f"  {ts}  {t}")
if len(loglines) > 200:
    print(f"  ... {len(loglines)-200} weitere unterdrueckt")
print("""
=== Was daraus fuer die UAT-Pruefpunkte folgt ===
Pruefpunkt 5: genau EIN Zaehler 'Erholungsfehler Stufe N' darf gestiegen sein,
              die beiden anderen unveraendert; ein erfolgreicher Lesezyklus
              danach darf keinen davon zuruecksetzen.
Pruefpunkt 6: 'Letzter Erholungsgrund' muss zum Grund der letzten oben
              aufgefuehrten Abbruch-Logzeile passen.
Pruefpunkt 1: liegen zwischen dem letzten erfolgreichen Lesezyklus und einem
              Verbindungsabbruch rund 3-4 Minuten, lief Stufe 4 rechtzeitig --
              nicht erst nach 30 Minuten.
Pruefpunkt 3: nach einem Abbruch muessen 'Letzte Erholung' und
              'Letzter Erholungsgrund' wieder gefuellt sein (NVS ueberlebt).""")
PY
}

case "${1:-}" in
  -h|--help|help) hilfe; exit 0 ;;
  --auswerten) shift; [[ -n "${1:-}" ]] || { echo "Fehler: --auswerten braucht ein Protokoll." >&2; exit 2; }; auswerten "$1"; exit 0 ;;
esac

protokoll="${1:-${PROJECT_DIR}/ausfall-$(date +%Y%m%d-%H%M%S).log}"

nutzer="$(sed -n 's/^web_username:[[:space:]]*//p' "${PROJECT_DIR}/secrets.yaml" 2>/dev/null | tr -d '"' | tail -1)"
kennwort="$(sed -n 's/^web_password:[[:space:]]*//p' "${PROJECT_DIR}/secrets.yaml" 2>/dev/null | tr -d '"' | tail -1)"
geraet="${GERAET:-}"
if [[ -z "$geraet" ]]; then
  # Nicht ueber "<name>.local" gehen: in Netzen mit Such-Domain zeigt das auf
  # einen fremden Host. Der kurze Name wird vom lokalen Resolver richtig aufgeloest.
  geraet="$(sed -n 's/^[[:space:]]*device_name:[[:space:]]*//p' "${PROJECT_DIR}/eaton-ellipse-eco.yaml" | head -1 | tr -d '"')"
fi

zugang=()
[[ -n "$nutzer" ]] && zugang=(--digest -u "${nutzer}:${kennwort}")

if ! curl -s -o /dev/null --max-time 8 ${zugang[@]+"${zugang[@]}"} "http://${geraet}/" ; then
  echo "Fehler: ${geraet} ist nicht erreichbar. Adresse per GERAET=... vorgeben." >&2
  exit 3
fi

echo "Mitschnitt laeuft: ${minuten} Minuten -> ${protokoll}"
echo "Jetzt den Ausfall provozieren (USB-Stecker der USV ziehen bzw. Netz trennen)."
echo "Abbruch mit Strg-C; die Auswertung geht danach mit:"
echo "  tools/ausfall-mitschnitt.sh --auswerten ${protokoll}"

ende=$(( SECONDS + minuten * 60 ))
while (( SECONDS < ende )); do
  echo "### verbunden $(date -Iseconds)" >> "$protokoll"
  curl -s -N --connect-timeout 3 --max-time 300 ${zugang[@]+"${zugang[@]}"} \
       "http://${geraet}/events" 2>/dev/null \
    | while IFS= read -r zeile; do printf '%s %s\n' "$(date +%H:%M:%S.%3N)" "$zeile"; done >> "$protokoll"
  echo "### abgerissen $(date -Iseconds)" >> "$protokoll"
  sleep 1
done

echo
echo "Mitschnitt beendet. Auswertung:"
auswerten "$protokoll"
