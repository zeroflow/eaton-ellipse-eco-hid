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
#   tools/ausfall-mitschnitt.sh /pfad/protokoll.log   eigener Ablageort (Kurzmodus,
#                                                     MINUTEN>0: eine einzelne Datei)
#   MINUTEN=0 tools/ausfall-mitschnitt.sh /pfad/verz/ Dauerlauf ohne Zeitdeckel
#                                                     (D-15.3): das Argument ist ein
#                                                     VERZEICHNIS, darin je Lokaltag
#                                                     (Europe/Vienna) genau eine Datei
#                                                     dauerlauf-JJJJ-MM-TT.log
#
# Tagesdateien: Beim Tageswechsel (Lokaltag, TZ der Umgebung) wird die Vortagsdatei
# im Hintergrund mit "nice -n 19 xz -6e" gepackt (-> .log.xz); beim Start werden
# liegengebliebene Vortagsdateien gepackt. Es wird NIE etwas geloescht, gekuerzt
# oder ueberschrieben: xz entfernt die Quelle nur nach erfolgreichem Packen und
# verweigert, wenn das Ziel schon existiert. Ein Plattenschutz pausiert die
# Aufzeichnung unter MIN_FREI_GB (Marken "### pausiert" / "### fortgesetzt"),
# statt etwas zu loeschen. Eine Sperre (.mitschnitt.lock) verhindert einen zweiten
# Mitschnitt auf dasselbe Verzeichnis.
#
# Danach auswerten (eine oder mehrere Dateien oder Verzeichnisse; .log, .log.xz
# und .log.gz, zeilenweise gelesen):
#   tools/ausfall-mitschnitt.sh --auswerten <datei|verzeichnis>...
#
# Format (sparsam, ~60 % der Rohzeilen sind SSE-Rahmung): geschrieben werden nur
# "### "-Marken und Zeilen "HH:MM:SS.mmm data: ...". Rahmung (id:, event:, retry:,
# Leerzeilen), Wagenruecklaeufe und ANSI-Farbcodes werden vorab von sed entfernt.
# Der Zeitstempel je Zeile entsteht OHNE Prozessabspaltung (EPOCHREALTIME und das
# printf-Builtin mit %(...)T) -- ein date-Aufruf je Zeile hatte in 9 Tagen 12 h
# CPU verbrannt.
#
# Abbruchmarken tragen seit D-15.1 den curl-Exitcode der beendeten Sitzung
# (curl_rc=<n>). Ein Sitzungsende durch das eigene "curl --max-time 300" ist
# curl_rc=28 -- planmaessig, kein Geraeteneustart. Nur ein anderer Wert ist
# ein moeglicher echter Abriss. Marken ohne curl_rc (jeder Mitschnitt von vor
# dieser Aenderung) gelten als unbekannt, nicht als Neustart.
#
# Umgebungsvariablen:
#   MINUTEN   Laufzeit in Minuten (Default 30); 0 = Dauerlauf
#   GERAET    Hostname oder Adresse des Geraets (Default: device_name aus der YAML)
#   MIN_FREI_GB        Plattenschutz: unter dieser Zahl freier GB (df -BG) wird
#                      pausiert (Default 5)
#   PLATTEN_PRUEFUNG_S Mindestabstand der Platzmessungen in Sekunden (Default 60)
# Test-Haken (nur fuer tests/ausfall_mitschnitt_test.sh):
#   MITSCHNITT_TESTUHR_START        Epoch-Sekunden; ersetzt die Systemuhr durch einen
#                                   deterministischen Zaehler
#   MITSCHNITT_TESTUHR_SCHRITT_MS   Millisekunden je Uhrabfrage (Default 1000)
#   MITSCHNITT_FREI_GB_DATEI        Datei, aus der der freie Platz gelesen wird
#                                   (statt df)
#
# Exitcodes: 0 fertig, 2 Aufruffehler, 3 Geraet nicht erreichbar,
#            4 Verzeichnis ist bereits von einem anderen Mitschnitt belegt (Sperre)
set -uo pipefail

# Die Leseschleife hinter der Pipeline laeuft damit in der Hauptshell, nicht in
# einem Unterprozess: Tagesdatei-Deskriptor, Pausenzustand und Testuhr bleiben
# ueber die 300-s-Sitzungen erhalten, und ${PIPESTATUS[0]} liefert nach der
# Pipeline den Exitcode von curl.
shopt -s lastpipe

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
minuten="${MINUTEN:-30}"

hilfe() { awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "${BASH_SOURCE[0]}"; }

# ==================== Uhr ohne Prozessabspaltung ====================
# Setzt uhr_s (Epoch-Sekunden) und uhr_ms (drei Ziffern). EPOCHREALTIME traegt
# das Dezimaltrennzeichen der Locale (unter de_* ein Komma): an '.' und ',' trennen.
uhr_zaehler_ms=0
uhr_s=0
uhr_ms=000
uhr() {
  local t
  if [[ -n "${testuhr_start:-}" ]]; then
    t=$(( testuhr_start * 1000 + uhr_zaehler_ms ))
    uhr_zaehler_ms=$(( uhr_zaehler_ms + schritt_ms ))
    uhr_s=$(( t / 1000 ))
    printf -v uhr_ms '%03d' $(( t % 1000 ))
  else
    t="$EPOCHREALTIME"
    uhr_s="${t%%[.,]*}"
    t="${t#*[.,]}000"
    uhr_ms="${t:0:3}"
  fi
}

# ISO-Zeit aus uhr_s, wie "date -Iseconds" (Zeitzone mit Doppelpunkt).
iso=""
iso_aus_uhr() {
  printf -v iso '%(%Y-%m-%dT%H:%M:%S%z)T' "$uhr_s"
  iso="${iso:0:${#iso}-2}:${iso: -2}"
}

# ==================== Ablage: Tagesdateien oder einzelne Datei ====================
ausgabe_fd=""
offener_tag=""

# Packen im Hintergrund. Der Aufruf "nice -n 19 xz -6e --" ist die gesperrte
# Entscheidung des Anwenders (gleiches Verhaeltnis wie -9e bei weniger Speicher).
# Bewusst KEIN Erzwingen- und KEIN Behalten-Schalter: existiert das Ziel (.xz)
# schon, verweigert xz und laesst die Quelle stehen; die Quelle entfernt xz nur
# nach erfolgreichem Packen, bei SIGTERM raeumt es sein unvollstaendiges Ziel weg.
# So geht nie eine Datei verloren. Fehlermeldungen von xz landen im Journal.
# Der Sperr-Deskriptor wird im Kind geschlossen, damit ein langlaufendes xz die
# Sperre nicht ueber das Ende des Mitschnitts hinaus festhaelt. (Der Deskriptor
# der Tagesdatei ist an beiden Aufrufstellen bereits geschlossen bzw. noch nie
# geoeffnet.)
vortag_packen() {
  nice -n 19 xz -6e -- "$@" {sperre_fd}>&- &
}

# Beim Start liegengebliebene Vortagsdateien (Datum kleiner als heute) packen --
# in EINEM Hintergrund-xz nacheinander. Die heutige Datei bleibt ungepackt, andere
# Dateien im Verzeichnis werden nicht angefasst.
altlasten_packen() {
  local datei tag heute alte=()
  uhr
  printf -v heute '%(%Y-%m-%d)T' "$uhr_s"
  shopt -s nullglob
  for datei in "${ziel}"/dauerlauf-????-??-??.log; do
    tag="${datei##*/dauerlauf-}"
    tag="${tag%.log}"
    [[ "$tag" < "$heute" ]] && alte+=("$datei")
  done
  shopt -u nullglob
  (( ${#alte[@]} > 0 )) || return 0
  vortag_packen "${alte[@]}"
}

# ==================== Plattenschutz ====================
# Misst den freien Platz in GB (Setzt frei_gb; leer = Messung unbrauchbar).
# Hoechstens ein df je PLATTEN_PRUEFUNG_S, nicht je Zeile.
pausiert=0
letzte_pruefung=0
messung_gewarnt=0
frei_messen() {
  local roh=""
  frei_gb=""
  if [[ -n "$frei_datei" ]]; then
    read -r roh < "$frei_datei" 2>/dev/null || true
  else
    roh="$(df -P -BG -- "$messpfad" 2>/dev/null | awk 'NR == 2 { print $4 }')"
    roh="${roh%G}"
  fi
  if [[ "$roh" =~ ^[0-9]+$ ]]; then
    frei_gb=$(( 10#$roh ))
  elif (( ! messung_gewarnt )); then
    # Lieber ein ENOSPC-Risiko als ein stiller Ausfall des Kanals: weiter aufzeichnen.
    messung_gewarnt=1
    echo "Warnung: freier Platz unter ${messpfad} nicht messbar -- Aufzeichnung laeuft weiter." >&2
  fi
}

# Pausiert/setzt fort je nach Platz. Erwartet frische Uhr (uhr_s).
platte_pruefen() {
  local abstand=$(( uhr_s - letzte_pruefung ))
  # Springt die Uhr zurueck (abstand < 0), wird sofort gemessen.
  (( abstand >= platten_pruefung_s || abstand < 0 )) || return 0
  letzte_pruefung="$uhr_s"
  frei_messen
  [[ -n "$frei_gb" ]] || return 0
  if (( ! pausiert && frei_gb < min_frei_gb )); then
    pausiert=1
    echo "Plattenschutz: nur ${frei_gb} GB frei (Schwelle ${min_frei_gb}) -- Aufzeichnung pausiert." >&2
    marke pausiert " frei=${frei_gb}"
  elif (( pausiert && frei_gb >= min_frei_gb )); then
    pausiert=0
    echo "Plattenschutz: wieder ${frei_gb} GB frei -- Aufzeichnung fortgesetzt." >&2
    marke fortgesetzt " frei=${frei_gb}"
  fi
}

oeffne_tagesdatei() {
  local tag="$1" datei="${ziel}/dauerlauf-${1}.log"
  # Immer anhaengen, nie kuerzen: ein Neustart mitten am Tag haengt an die
  # vorhandene Tagesdatei an.
  exec {ausgabe_fd}>>"$datei" || { echo "Fehler: ${datei} nicht beschreibbar." >&2; exit 2; }
  offener_tag="$tag"
  if [[ ! -s "$datei" ]]; then
    iso_aus_uhr
    printf '### tagesbeginn %s\n' "$iso" >&"$ausgabe_fd"
  fi
}

# Vor jedem Schreiben (nur Dauerlauf): gehoert uhr_s zu einem spaeteren Tag als
# die offene Datei, wird gewechselt. Rueckspruenge der Uhr wechseln nicht.
tagesdatei_pruefen() {
  (( dauerlauf )) || return 0
  local tag
  printf -v tag '%(%Y-%m-%d)T' "$uhr_s"
  if [[ -z "$offener_tag" ]]; then
    oeffne_tagesdatei "$tag"
  elif [[ "$tag" > "$offener_tag" ]]; then
    # Erst die alte Datei schliessen, dann packen, dann die neue oeffnen.
    exec {ausgabe_fd}>&-
    vortag_packen "${ziel}/dauerlauf-${offener_tag}.log"
    oeffne_tagesdatei "$tag"
  fi
}

# Marke "### <name> <iso><zusatz>" mit der aktuellen Uhr.
marke() {
  uhr
  iso_aus_uhr
  tagesdatei_pruefen
  printf '### %s %s%s\n' "$1" "$iso" "${2:-}" >&"$ausgabe_fd"
}

auswerten() {
  (( $# > 0 )) || { echo "Fehler: --auswerten braucht ein Protokoll." >&2; exit 2; }
  local angabe
  for angabe in "$@"; do
    [[ -r "$angabe" ]] || { echo "Protokoll ${angabe} nicht lesbar." >&2; exit 2; }
  done
  python3 -I - "$@" <<'PY'
import gzip, json, lzma, os, re, sys

interessant = ["Erholungsfehler Stufe", "Letzter Erholungsgrund", "Letzte Erholung",
               "USB Recovery", "USB State", "USB Devices", "Sekunden seit letztem",
               "UPS Online", "UPS On Battery", "UPS Low Battery", "Reset Reason"]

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
ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")
TAG_RE = re.compile(r"^### tagesbeginn (\d{4}-\d\d-\d\d)")
DATA_RE = re.compile(r"^(\d\d:\d\d:\d\d\.\d+) data: (.*)$")
MAX_LOG = 200
MAX_PAUSEN = 50


def deuten(rc):
    return RC_DEUTUNG.get(rc, f"unklassifiziert (curl_rc={rc})")


def dateien(angaben):
    # Verzeichnisse: nach Namen sortiert, nur .log / .log.xz / .log.gz.
    for a in angaben:
        if os.path.isdir(a):
            for name in sorted(os.listdir(a)):
                voll = os.path.join(a, name)
                if name.endswith((".log", ".log.xz", ".log.gz")) and os.path.isfile(voll):
                    yield voll
        else:
            yield a


def oeffnen(pfad):
    if pfad.endswith(".xz"):
        return lzma.open(pfad, "rt", encoding="utf-8", errors="replace")
    if pfad.endswith(".gz"):
        return gzip.open(pfad, "rt", encoding="utf-8", errors="replace")
    return open(pfad, encoding="utf-8", errors="replace")


# Zeilenweise streamen: bei ~1,3 GB Jahresvolumen darf nichts komplett im
# Speicher liegen. Gemerkt werden nur Zaehler und die wenigen auffaelligen Stuecke.
verlauf, letzter = [], {}
n_verbunden = n_abgerissen = n_geplant = 0
unbekannt, neustart = [], []
pausen, n_pausen = [], 0
loglines, n_loglines = [], 0
tag = ""

for pfad in dateien(sys.argv[1:]):
    try:
        with oeffnen(pfad) as f:
            for roh in f:
                if roh.startswith("###"):
                    if roh.startswith("### verbunden"):
                        n_verbunden += 1
                    elif roh.startswith("### abgerissen"):
                        mk = roh.strip()
                        n_abgerissen += 1
                        treffer = RC_RE.search(mk)
                        if not treffer:
                            unbekannt.append(mk)
                        elif int(treffer.group(1)) == 28:
                            n_geplant += 1
                        else:
                            neustart.append((mk, deuten(int(treffer.group(1)))))
                    elif roh.startswith(("### pausiert", "### fortgesetzt")):
                        n_pausen += 1
                        if len(pausen) < MAX_PAUSEN:
                            pausen.append(roh.strip())
                    else:
                        m = TAG_RE.match(roh)
                        if m:
                            tag = m.group(1)
                    continue
                m = DATA_RE.match(roh.rstrip("\n"))
                if not m:
                    continue
                ts, nutz = m.group(1), m.group(2)
                if tag:
                    ts = f"{tag} {ts}"
                if not nutz.startswith("{"):
                    text = ANSI_RE.sub("", nutz)
                    if re.search(r"recover|Recovery|reboot|Reboot|FEHLER|ERROR|\[E\]|\[W\]", text):
                        n_loglines += 1
                        if len(loglines) < MAX_LOG:
                            loglines.append((ts, text))
                    continue
                if not any(w in nutz for w in interessant):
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
    except (EOFError, lzma.LZMAError, OSError) as e:
        print(f"Warnung: {pfad} nicht vollstaendig lesbar ({type(e).__name__}: {e}) "
              f"-- Auswertung laeuft mit der naechsten Datei weiter", file=sys.stderr)

print("=== Abbruchmarken ===")
print(f"{n_abgerissen} Abbruchmarken insgesamt "
      f"({n_verbunden} Sitzungen verbunden):")
print(f"  {n_geplant} davon planmaessig (curl_rc=28, curl --max-time 300 "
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
for ts, t in loglines:
    print(f"  {ts}  {t}")
if n_loglines > MAX_LOG:
    print(f"  ... {n_loglines-MAX_LOG} weitere unterdrueckt")
print("\n=== Plattenschutz-Pausen ===")
if not pausen:
    print("  keine")
for mk in pausen:
    print(f"  {mk}")
if n_pausen > MAX_PAUSEN:
    print(f"  ... {n_pausen-MAX_PAUSEN} weitere unterdrueckt")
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
  --auswerten) shift; auswerten "$@"; exit 0 ;;
esac

# Zahlen aus der Umgebung gehen in bash-Arithmetik ein (dort wird auch Code
# ausgewertet) -- deshalb vorher auf reine Ziffern pruefen.
[[ "$minuten" =~ ^[0-9]+$ ]] || { echo "Fehler: MINUTEN muss eine ganze Zahl sein." >&2; exit 2; }
minuten=$(( 10#$minuten ))
testuhr_start="${MITSCHNITT_TESTUHR_START:-}"
schritt_ms="${MITSCHNITT_TESTUHR_SCHRITT_MS:-1000}"
[[ -z "$testuhr_start" || "$testuhr_start" =~ ^[0-9]+$ ]] \
  || { echo "Fehler: MITSCHNITT_TESTUHR_START muss eine ganze Zahl sein." >&2; exit 2; }
[[ "$schritt_ms" =~ ^[0-9]+$ ]] \
  || { echo "Fehler: MITSCHNITT_TESTUHR_SCHRITT_MS muss eine ganze Zahl sein." >&2; exit 2; }
schritt_ms=$(( 10#$schritt_ms ))

# Plattenschutz-Parameter: ebenfalls reine Ziffern (Grund wie oben).
min_frei_gb="${MIN_FREI_GB-5}"
platten_pruefung_s="${PLATTEN_PRUEFUNG_S-60}"
frei_datei="${MITSCHNITT_FREI_GB_DATEI:-}"
[[ "$min_frei_gb" =~ ^[0-9]+$ ]] \
  || { echo "Fehler: MIN_FREI_GB muss eine ganze Zahl sein." >&2; exit 2; }
[[ "$platten_pruefung_s" =~ ^[0-9]+$ ]] \
  || { echo "Fehler: PLATTEN_PRUEFUNG_S muss eine ganze Zahl sein." >&2; exit 2; }
min_frei_gb=$(( 10#$min_frei_gb ))
platten_pruefung_s=$(( 10#$platten_pruefung_s ))

# MINUTEN=0 (Dauerlauf, D-15.3): das Argument ist ein Verzeichnis mit einer
# Tagesdatei je Lokaltag. Sonst (Kurzmodus): eine einzelne Datei wie bisher.
dauerlauf=0
ziel=""
protokoll=""
if (( minuten == 0 )); then
  dauerlauf=1
  ziel="${1:-${XDG_STATE_HOME:-$HOME/.local/state}/eaton-ausfall/dauerlauf}"
  ziel="${ziel%/}"
  if [[ -e "$ziel" && ! -d "$ziel" ]]; then
    echo "Fehler: ${ziel} existiert und ist kein Verzeichnis (Dauerlauf braucht ein Verzeichnis)." >&2
    exit 2
  fi
  mkdir -p "$ziel" || { echo "Fehler: ${ziel} nicht anlegbar." >&2; exit 2; }
  chmod 700 "$ziel"
  # Sperre gegen Doppelstart: ein zweiter Mitschnitt auf dasselbe Verzeichnis
  # wuerde beim Start die Tagesdatei des ersten packen, waehrend dieser noch
  # hineinschreibt -- das waere Datenverlust. Die Sperre haelt der offene
  # Deskriptor bis zum Ende des Prozesses.
  exec {sperre_fd}>>"${ziel}/.mitschnitt.lock" \
    || { echo "Fehler: Sperrdatei in ${ziel} nicht anlegbar." >&2; exit 2; }
  if ! flock -n "$sperre_fd"; then
    echo "Fehler: ${ziel} ist bereits von einem anderen Mitschnitt belegt." >&2
    exit 4
  fi
  messpfad="$ziel"
  anzeige="$ziel"
else
  if [[ -n "${1:-}" ]]; then
    protokoll="$1"
  else
    printf -v protokoll '%s/ausfall-%(%Y%m%d-%H%M%S)T.log' "$PROJECT_DIR" -1
  fi
  anzeige="$protokoll"
  # Platzhalter, damit die Umleitung {sperre_fd}>&- unten auch ohne Sperre gilt.
  exec {sperre_fd}</dev/null
  messpfad="${protokoll%/*}"
  [[ "$protokoll" == */* ]] || messpfad="."
  messpfad="${messpfad:-/}"
fi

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

# Altlasten erst NACH der Erreichbarkeitspruefung: sonst wuerde der Neustart-Takt
# von systemd bei offline Geraet jedes angefangene xz wieder abschiessen.
if (( dauerlauf )); then
  altlasten_packen
fi

# Kurzmodus: die Datei einmal oeffnen (anhaengend, nie kuerzend), kein Tageswechsel.
if (( ! dauerlauf )); then
  exec {ausgabe_fd}>>"$protokoll" || { echo "Fehler: ${protokoll} nicht beschreibbar." >&2; exit 2; }
fi

if (( dauerlauf )); then
  echo "Mitschnitt laeuft: Dauerlauf -> ${anzeige}/dauerlauf-JJJJ-MM-TT.log"
  echo "Auswertung jederzeit mit:"
  echo "  tools/ausfall-mitschnitt.sh --auswerten ${anzeige}"
else
  echo "Mitschnitt laeuft: ${minuten} Minuten -> ${anzeige}"
  echo "Jetzt den Ausfall provozieren (USB-Stecker der USV ziehen bzw. Netz trennen)."
  echo "Abbruch mit Strg-C; die Auswertung geht danach mit:"
  echo "  tools/ausfall-mitschnitt.sh --auswerten ${anzeige}"
fi

# MINUTEN=0 heisst "ohne Zeitdeckel" (D-15.3, Dauerlauf ueber 14 Tage): die
# Bedingung bleibt dann dauerhaft wahr, sonst wird wie bisher gegen SECONDS
# geprueft. "ende" bleibt auch bei minuten=0 berechnet (bash-Arithmetik mit
# minuten*60=0 laeuft nicht ueber), nur die Bedingung ignoriert sie in dem Fall.
ende=$(( SECONDS + minuten * 60 ))
while (( minuten == 0 || SECONDS < ende )); do
  marke verbunden
  platte_pruefen
  # sed -u entfernt vorab, was nicht gespeichert werden soll: das abschliessende
  # CR, alle ANSI-Farbcodes (rohe ESC-Bytes); ausgegeben werden nur data:-Zeilen.
  # Die Rahmung (id:, event:, retry:, Leerzeilen) faellt damit weg.
  # Der Sperr-Deskriptor wird fuer curl und sed geschlossen: ein ueberlebender
  # curl-Prozess soll die Sperre nicht nach einem Neustart des Mitschnitts halten.
  curl -s -N --connect-timeout 3 --max-time 300 ${zugang[@]+"${zugang[@]}"} \
       "http://${geraet}/events" 2>/dev/null {sperre_fd}>&- \
    | sed -u -n -e 's/\r$//' -e 's/\x1b\[[0-9;]*m//g' -e '/^data:/p' {sperre_fd}>&- \
    | while IFS= read -r zeile; do
        uhr
        tagesdatei_pruefen
        platte_pruefen
        # Pause: data-Zeilen werden verworfen, Marken laufen weiter.
        (( pausiert )) && continue
        printf '%(%H:%M:%S)T.%s %s\n' "$uhr_s" "$uhr_ms" "$zeile" >&"$ausgabe_fd"
      done
  # D-15.1: den Exitcode von curl UNMITTELBAR retten -- vor jedem weiteren
  # Kommando, sonst ist er verloren. PIPESTATUS[0] statt "$?": unter pipefail
  # wuerde ein Schleifenrumpf mit Status != 0 den curl-Code ueberdecken. Das
  # "2>/dev/null" an curl unterdrueckt nur die Fortschrittsausgabe, nicht den
  # Exitcode (28 bei "--max-time" erreicht, sonst ein echter Abriss).
  rc=${PIPESTATUS[0]}
  marke abgerissen " curl_rc=${rc}"
  sleep 1
done

echo
echo "Mitschnitt beendet. Auswertung:"
if (( dauerlauf )); then
  auswerten "$ziel"
else
  auswerten "$protokoll"
fi
