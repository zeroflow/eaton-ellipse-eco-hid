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
#   MINUTEN=0 tools/ausfall-mitschnitt.sh             Dauerlauf ohne Zeitdeckel (D-15.3)
#   tools/ausfall-mitschnitt.sh /pfad/protokoll.log   eigener Ablageort
#
# Danach auswerten:
#   tools/ausfall-mitschnitt.sh --auswerten <protokoll.log>
#
# Abbruchmarken tragen seit D-15.1 den curl-Exitcode der beendeten Sitzung
# (curl_rc=<n>). Ein Sitzungsende durch das eigene "curl --max-time 300" ist
# curl_rc=28 -- planmaessig, kein Geraeteneustart. Nur ein anderer Wert ist
# ein moeglicher echter Abriss. Marken ohne curl_rc (jeder Mitschnitt von vor
# dieser Aenderung) gelten als unbekannt, nicht als Neustart.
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
verlauf, letzter = [], {}
verbunden_marken, abgerissen_marken = [], []
loglines = []
for roh in open(pfad, encoding="utf-8", errors="replace"):
    if roh.startswith("### verbunden"):
        verbunden_marken.append(roh.strip()); continue
    if roh.startswith("### abgerissen"):
        abgerissen_marken.append(roh.strip()); continue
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

# D-15.1: die Sitzungen enden alle 300s planmaessig durch das eigene
# "curl --max-time 300" (curl_rc=28) -- belegt am 2026-08-25 an vier Marken im
# Abstand von exakt 5:00, ohne jeden Geraeteneustart. Ueber 14 Tage waeren das
# rund 4.000 falsche Neustart-Anzeigen, wenn jede Marke pauschal als moeglicher
# Neustart gilt. Nur curl_rc != 28 ist ein moeglicher echter Abriss; die Deutung
# je Wert folgt curl(1) (siehe 02-RESEARCH.md Pitfall 1).
RC_DEUTUNG = {
    7: "Geraet nicht erreichbar (failed to connect)",
    18: "Uebertragung mittendrin abgebrochen (partial file)",
    52: "Leere Antwort vom Server (empty reply)",
    56: "Fehler beim Empfang (receive error)",
}
RC_RE = re.compile(r"curl_rc=(-?\d+)")


def deuten(rc):
    return RC_DEUTUNG.get(rc, f"unklassifiziert (curl_rc={rc})")


geplant, unbekannt, neustart = [], [], []
for mk in abgerissen_marken:
    treffer = RC_RE.search(mk)
    if not treffer:
        unbekannt.append(mk)
        continue
    rc = int(treffer.group(1))
    if rc == 28:
        geplant.append(mk)
    else:
        neustart.append((mk, deuten(rc)))

print("=== Abbruchmarken ===")
print(f"{len(abgerissen_marken)} Abbruchmarken insgesamt "
      f"({len(verbunden_marken)} Sitzungen verbunden):")
print(f"  {len(geplant)} davon planmaessig (curl_rc=28, curl --max-time 300 "
      f"erreicht) -- nicht einzeln aufgefuehrt")
if unbekannt:
    print(f"  {len(unbekannt)} ohne curl_rc-Angabe:")
    for mk in unbekannt:
        print(f"    {mk}  -> unbekannt (Mitschnitt vor D-15.1)")
if neustart:
    print(f"  {len(neustart)} moegliche Geraeteneustarts (curl_rc != 28):")
    for mk, deutung in neustart:
        print(f"    {mk}  -> {deutung}")
else:
    print("  keine moeglichen Geraeteneustarts")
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
              echten Abriss (curl_rc != 28, erkennbar am ausbleibenden
              data:-Fluss) rund 3-4 Minuten, lief Stufe 4 rechtzeitig -- nicht
              erst nach 30 Minuten. Ein Sitzungsende (curl_rc=28) allein ist
              kein Abriss.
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

# T-02-03 (02-CONTEXT.md/02-PLAN.md): "-u nutzer:kennwort" stuende im Klartext
# in curls EIGENER Kommandozeile -- ueber ps(1)/procfs fuer jeden lokalen
# Benutzer lesbar, und beim Dauerlauf (D-14) laeuft dieser curl-Prozess bis zu
# 14 Tage. Stattdessen ein netrc mit Rechten 600 in einem temporaeren, nur dem
# eigenen Benutzer gehoerenden Verzeichnis; curl liest Nutzer/Kennwort daraus,
# "--digest" bleibt fuer das Auth-Verfahren gesetzt. Der Verzeichnis-Trap
# raeumt beim Skriptende auf -- auch beim Dauerlauf unter systemd (SIGTERM
# durchlaeuft den normalen Bash-Exit-Pfad, an den EXIT-Traps haengen).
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

echo "Mitschnitt laeuft: ${minuten} Minuten -> ${protokoll}"
echo "Jetzt den Ausfall provozieren (USB-Stecker der USV ziehen bzw. Netz trennen)."
echo "Abbruch mit Strg-C; die Auswertung geht danach mit:"
echo "  tools/ausfall-mitschnitt.sh --auswerten ${protokoll}"

# MINUTEN=0 heisst "ohne Zeitdeckel" (D-15.3, Dauerlauf ueber 14 Tage): die
# Bedingung bleibt dann dauerhaft wahr, sonst wird wie bisher gegen SECONDS
# geprueft. "ende" bleibt auch bei minuten=0 berechnet (bash-Arithmetik mit
# minuten*60=0 laeuft nicht ueber), nur die Bedingung ignoriert sie in dem Fall.
ende=$(( SECONDS + minuten * 60 ))
while (( minuten == 0 || SECONDS < ende )); do
  echo "### verbunden $(date -Iseconds)" >> "$protokoll"
  curl -s -N --connect-timeout 3 --max-time 300 ${zugang[@]+"${zugang[@]}"} \
       "http://${geraet}/events" 2>/dev/null \
    | while IFS= read -r zeile; do printf '%s %s\n' "$(date +%H:%M:%S.%3N)" "$zeile"; done >> "$protokoll"
  # D-15.1: den Exitcode der curl-Pipeline UNMITTELBAR retten -- vor jedem
  # weiteren Kommando, sonst ist er verloren. "set -o pipefail" ist bereits
  # gesetzt (Kopfkommentar), damit traegt "$?" den Exitcode von curl, wenn
  # curl fehlschlaegt (28 bei "--max-time" erreicht, sonst ein echter Abriss).
  # Das bestehende "2>/dev/null" an curl unterdrueckt nur die
  # Fortschrittsausgabe, nicht den Exitcode.
  rc=$?
  echo "### abgerissen $(date -Iseconds) curl_rc=${rc}" >> "$protokoll"
  sleep 1
done

echo
echo "Mitschnitt beendet. Auswertung:"
auswerten "$protokoll"
