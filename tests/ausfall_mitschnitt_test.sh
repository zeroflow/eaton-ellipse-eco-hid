#!/usr/bin/env bash
# tools/ausfall-mitschnitt.sh -- Abbruchmarken wahrheitsfaehig (D-15.1) und
# neustartfest (D-15.3).
#
# Laeuft ohne Geraet, ohne Netz. Grundwahrheit fuer den historischen Fall ist
# der eingecheckte Ernstfall-Mitschnitt
# docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz (17 Abbruchmarken,
# keine mit curl_rc -- ein Mitschnitt von vor D-15.1).
#
# Exitcodes: 0 alle Pruefungen bestanden, 1 mindestens eine Pruefung
# fehlgeschlagen, 2 Aufruffehler (Werkzeug oder Fixture fehlt)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKRIPT="${ROOT}/tools/ausfall-mitschnitt.sh"
DAUERLAUF="${ROOT}/tools/ausfall-dauerlauf.sh"
FIXTURE="${ROOT}/docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz"

if [[ ! -f "$SKRIPT" ]]; then
  echo "FAIL - Werkzeug fehlt: ${SKRIPT}"
  exit 2
fi
if [[ ! -f "$DAUERLAUF" ]]; then
  echo "FAIL - Werkzeug fehlt: ${DAUERLAUF}"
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

# 1) Kunstprotokoll: curl_rc=28 nicht einzeln als moeglicher Neustart, 7 und
#    18 schon, eine Marke ohne curl_rc als unbekannt.
kunst="${work}/kunst.log"
cat > "$kunst" <<'EOF'
### verbunden 2026-01-01T00:00:00+00:00
00:00:00.100 data: {"id":"binary_sensor/UPS Online","state":"ON"}
### abgerissen 2026-01-01T00:05:00+00:00 curl_rc=28
### verbunden 2026-01-01T00:05:01+00:00
### abgerissen 2026-01-01T00:10:00+00:00 curl_rc=7
### verbunden 2026-01-01T00:10:01+00:00
### abgerissen 2026-01-01T00:15:00+00:00 curl_rc=18
### verbunden 2026-01-01T00:15:01+00:00
### abgerissen 2026-01-01T00:20:00+00:00
EOF
auswertung="$("$SKRIPT" --auswerten "$kunst" 2>&1)"
if [[ $? -ne 0 ]]; then
  fail "Auswertung des Kunstprotokolls endet nicht mit Exitcode 0"
elif echo "$auswertung" | grep -q 'curl_rc=28  ->'; then
  fail "curl_rc=28 erscheint einzeln als moeglicher Neustart -- muss planmaessig sein"
elif ! echo "$auswertung" | grep -q 'curl_rc=7  ->'; then
  fail "curl_rc=7 erscheint nicht als moeglicher Neustart"
elif ! echo "$auswertung" | grep -q 'curl_rc=18  ->'; then
  fail "curl_rc=18 erscheint nicht als moeglicher Neustart"
elif ! echo "$auswertung" | grep -q 'unbekannt (Mitschnitt vor D-15.1)'; then
  fail "Marke ohne curl_rc wird nicht als unbekannt ausgewiesen"
else
  ok "Kunstprotokoll: curl_rc=28 planmaessig, 7/18 als Neustart, Rest unbekannt"
fi

# 2) Echter Ernstfall-Mitschnitt (vor D-15.1, keine curl_rc-Angaben): 17
#    Abbruchmarken, alle unbekannt, keine als Geraeteneustart.
alt="${work}/alt.log"
zcat "$FIXTURE" > "$alt"
auswertung_alt="$("$SKRIPT" --auswerten "$alt" 2>&1)"
status_alt=$?
if [[ $status_alt -ne 0 ]]; then
  fail "--auswerten gegen den Ernstfall-Mitschnitt endet mit Exitcode ${status_alt}, nicht 0"
elif ! echo "$auswertung_alt" | grep -q '17 Abbruchmarken'; then
  fail "Zusammenfassung nennt nicht 17 Abbruchmarken"
elif echo "$auswertung_alt" | grep -q 'moegliche Geraeteneustarts'; then
  fail "Ernstfall-Mitschnitt (vor D-15.1) weist Marken faelschlich als Geraeteneustart aus"
else
  ok "Ernstfall-Mitschnitt: 17 Abbruchmarken, alle unbekannt, keine als Neustart"
fi

# 3) Der Exitcode der curl-Pipeline wird VOR der Zeile der Abbruchmarke
#    gerettet -- geprueft ueber die Reihenfolge im Quelltext (nur
#    Nicht-Kommentar-Zeilen). Seit dem Umbau steht rc=${PIPESTATUS[0]} statt
#    rc=$? (unter pipefail wuerde ein Schleifenrumpf mit Status != 0 den
#    curl-Code ueberdecken); die Semantik ist dieselbe.
rc_zeile="$(grep -nE '^  rc=(\$\?|\$\{PIPESTATUS\[0\]\})' "$SKRIPT" | head -1 | cut -d: -f1)"
echo_zeile="$(grep -nvE '^[[:space:]]*#' "$SKRIPT" | grep 'abgerissen' | grep 'curl_rc=' | head -1 | cut -d: -f1)"
if [[ -z "$rc_zeile" || -z "$echo_zeile" ]]; then
  fail "rc-Rettung oder Abbruchmarken-Zeile im Quelltext nicht gefunden"
elif (( rc_zeile >= echo_zeile )); then
  fail "rc-Rettung (Zeile ${rc_zeile}) steht nicht vor der Abbruchmarke (Zeile ${echo_zeile})"
else
  ok "Exitcode der curl-Pipeline wird vor der Abbruchmarke gerettet"
fi

# 4) MINUTEN=0 erzeugt keine sofort falsche Schleifenbedingung.
if ! bash -n "$SKRIPT"; then
  fail "bash -n meldet einen Syntaxfehler"
else
  cond_zeile="$(grep 'while ((' "$SKRIPT" | head -1)"
  cond="$(echo "$cond_zeile" | grep -o '(( .* ))')"
  if [[ -z "$cond" ]]; then
    fail "Schleifenbedingung im Quelltext nicht gefunden"
  else
    ergebnis0="$(bash -c "minuten=0; SECONDS=0; ende=\$((SECONDS + minuten * 60)); if $cond; then echo wahr; else echo falsch; fi")"
    ergebnis30="$(bash -c "minuten=30; SECONDS=0; ende=\$((SECONDS + minuten * 60)); if $cond; then echo wahr; else echo falsch; fi")"
    if [[ "$ergebnis0" != "wahr" ]]; then
      fail "MINUTEN=0 (minuten=0) macht die Schleifenbedingung sofort falsch"
    elif [[ "$ergebnis30" != "wahr" ]]; then
      fail "minuten=30 zu Laufzeitbeginn macht die Schleifenbedingung faelschlich falsch"
    else
      ok "MINUTEN=0 haelt die Schleifenbedingung dauerhaft wahr, minuten=30 verhaelt sich wie bisher"
    fi
  fi
fi

# 5) tools/ausfall-dauerlauf.sh ist syntaktisch fehlerfrei und nennt im
#    Kopfkommentar die Exitcodes 0, 2, 3 und 4.
if ! bash -n "$DAUERLAUF"; then
  fail "tools/ausfall-dauerlauf.sh: bash -n meldet einen Syntaxfehler"
else
  fehlend=""
  for code in 0 2 3 4; do
    grep -qE "^# *${code}[[:space:]]" "$DAUERLAUF" || fehlend="${fehlend} ${code}"
  done
  if [[ -n "$fehlend" ]]; then
    fail "Kopfkommentar von tools/ausfall-dauerlauf.sh nennt Exitcode(s) nicht:${fehlend}"
  else
    ok "tools/ausfall-dauerlauf.sh: syntaktisch fehlerfrei, Exitcodes 0/2/3/4 dokumentiert"
  fi
fi

# 6) installieren --nur-unit-schreiben in ein temporaeres XDG_CONFIG_HOME:
#    Restart=always, MINUTEN=0, absolutes ExecStart auf
#    tools/ausfall-mitschnitt.sh, Protokollpfad ausserhalb des Repo-Wurzels.
#    Ruft kein systemctl auf (nur-unit-schreiben).
xdg_work="${work}/xdg-config"
unit_ausgabe="$(XDG_CONFIG_HOME="$xdg_work" "$DAUERLAUF" installieren --nur-unit-schreiben 2>&1)"
status_install=$?
unit_datei="${xdg_work}/systemd/user/ausfall-mitschnitt.service"
if [[ $status_install -ne 0 ]]; then
  fail "installieren --nur-unit-schreiben endet mit Exitcode ${status_install}: ${unit_ausgabe}"
elif [[ ! -f "$unit_datei" ]]; then
  fail "Unit-Datei wurde nicht geschrieben: ${unit_datei}"
elif ! grep -q '^Restart=always' "$unit_datei"; then
  fail "Unit-Datei enthaelt kein Restart=always"
elif ! grep -q 'MINUTEN=0' "$unit_datei"; then
  fail "Unit-Datei enthaelt kein MINUTEN=0"
elif ! grep -qE "^ExecStart=${ROOT}/tools/ausfall-mitschnitt\.sh " "$unit_datei"; then
  fail "Unit-Datei traegt kein absolutes ExecStart auf tools/ausfall-mitschnitt.sh"
else
  protokollpfad="$(grep '^ExecStart=' "$unit_datei" | sed 's/^ExecStart=[^ ]* //')"
  if [[ "$protokollpfad" == "${ROOT}"/* ]]; then
    fail "Protokollpfad in der Unit liegt unter dem Repo-Wurzelverzeichnis: ${protokollpfad}"
  else
    ok "installieren --nur-unit-schreiben: Restart=always, MINUTEN=0, absolutes ExecStart, Protokoll ausserhalb des Repos"
  fi
fi

# 7) Weder die Unit-Datei noch das ExecStart-Kommando enthaelt das Kennwort
#    aus secrets.yaml (T-02-03).
if [[ ! -f "${ROOT}/secrets.yaml" ]]; then
  echo "SKIP - T-02-03-Pruefung: secrets.yaml fehlt in diesem Checkout"
elif [[ ! -f "$unit_datei" ]]; then
  fail "T-02-03-Pruefung: Unit-Datei aus Pruefung 6 fehlt"
else
  kennwort="$(sed -n 's/^web_password:[[:space:]]*//p' "${ROOT}/secrets.yaml" | tr -d '"' | tail -1)"
  if [[ -z "$kennwort" ]]; then
    echo "SKIP - T-02-03-Pruefung: web_password nicht in secrets.yaml gefunden"
  elif grep -F -q "$kennwort" "$unit_datei"; then
    fail "web_password aus secrets.yaml steht im Klartext in der Unit-Datei"
  else
    ok "web_password aus secrets.yaml erscheint nicht in der Unit-Datei (T-02-03)"
  fi
fi

# ---------------------------------------------------------------------------
# Lauftests (D-14/D-15.3 sparsam): ohne Geraet, mit curl-Attrappe auf PATH,
# Testuhr und Platz-Attrappe. Gearbeitet wird nur in mktemp-Verzeichnissen.
# ---------------------------------------------------------------------------

mkdir -p "${work}/bin"
# Die Attrappe nimmt das letzte Argument als URL. Alles ausser /events ist die
# Erreichbarkeitspruefung (Exit 0, keine Ausgabe). Pro /events-Aufruf zaehlt sie
# eine Sitzung hoch; gibt es sitzung-<n>.sse, wird die Sitzung ausgespielt
# (vorher .frei -> MITSCHNITT_FREI_GB_DATEI, damit die Reihenfolge ohne
# Zeitrennen feststeht), sonst legt sie "fertig" an und endet mit 7.
cat > "${work}/bin/curl" <<'STUB'
#!/usr/bin/env bash
: > "${STUB_DIR}/aufgerufen"
url="${*: -1}"
case "$url" in
  */events) ;;
  *) exit 0 ;;
esac
n=0
[[ -f "${STUB_DIR}/n" ]] && n="$(<"${STUB_DIR}/n")"
n=$((n + 1))
echo "$n" > "${STUB_DIR}/n"
if [[ -f "${STUB_DIR}/sitzung-${n}.sse" ]]; then
  if [[ -f "${STUB_DIR}/sitzung-${n}.frei" && -n "${MITSCHNITT_FREI_GB_DATEI:-}" ]]; then
    cp "${STUB_DIR}/sitzung-${n}.frei" "$MITSCHNITT_FREI_GB_DATEI"
  fi
  cat "${STUB_DIR}/sitzung-${n}.sse"
  rc=28
  [[ -f "${STUB_DIR}/sitzung-${n}.rc" ]] && rc="$(<"${STUB_DIR}/sitzung-${n}.rc")"
  exit "$rc"
fi
: > "${STUB_DIR}/fertig"
sleep 0.2
exit 7
STUB
chmod +x "${work}/bin/curl"

neuer_stub() { mktemp -d "${work}/stub.XXXXXX"; }

# sse_datei <datei> <kennung> <anzahl>: Rohformat wie vom Geraet -- CRLF,
# retry/id/event-Rahmung, Leerzeilen, rohe ESC-Bytes (zwei Sequenzen pro
# Logzeile). Je Durchlauf eine JSON- und eine Log-Nutzlast mit eindeutiger
# Kennung <<KENNUNG-NN-s>> bzw. <<KENNUNG-NN-l>>.
sse_datei() {
  local datei="$1" kennung="$2" anzahl="$3" i
  {
    printf 'retry: 30000\r\n'
    for ((i = 1; i <= anzahl; i++)); do
      printf 'id: %d\r\nevent: state\r\ndata: {"id":"sensor/<<%s-%02d-s>>","state":"%d"}\r\n\r\n' \
        "$i" "$kennung" "$i" "$i"
      printf 'event: log\r\ndata: \033[0;36m[D][ups_hid:%d]: <<%s-%02d-l>> text\033[1;31m!\033[0m\r\n\r\n' \
        "$i" "$kennung" "$i"
    done
  } > "$datei"
}

# starte_lauf <stub> <ausgabe> [NAME=wert ...] -- <argumente...>
starte_lauf() {
  local stubdir="$1" aus="$2"
  shift 2
  local umg=() e
  while [[ "$1" != "--" ]]; do umg+=("$1"); shift; done
  shift
  (
    export PATH="${work}/bin:${PATH}" GERAET=stubgeraet TZ=Europe/Vienna \
           STUB_DIR="$stubdir" TMPDIR="$work"
    for e in ${umg[@]+"${umg[@]}"}; do export "$e"; done
    exec "$SKRIPT" "$@"
  ) > "$aus" 2>&1 &
  lauf_pid=$!
}

beende_lauf() {
  local pid="$1" i
  kill "$pid" 2>/dev/null
  for ((i = 0; i < 100; i++)); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  return 0
}

# warte_auf <bedingung>: Abfrageschleife mit Obergrenze (20 s).
warte_auf() {
  local i
  for ((i = 0; i < 200; i++)); do
    if eval "$1"; then return 0; fi
    sleep 0.1
  done
  return 1
}

# zaehle <muster> <datei>: Zeilen, die das awk-Muster treffen (0 bei fehlender Datei).
zaehle() {
  local n
  n="$(awk -v p="$1" '$0 ~ p { n++ } END { print n + 0 }' "$2" 2>/dev/null)"
  echo "${n:-0}"
}

epoch() { TZ=Europe/Vienna date -d "$1" +%s; }

# 8) Dauerlauf: gefilterte Tagesdatei. Zwei Sitzungen (Ende 28 bzw. 7).
stub8="$(neuer_stub)"
ziel8="${work}/dl8"
sse_datei "${stub8}/sitzung-1.sse" S1 2
sse_datei "${stub8}/sitzung-2.sse" S2 2
echo 7 > "${stub8}/sitzung-2.rc"
tag8="${ziel8}/dauerlauf-2026-03-04.log"
starte_lauf "$stub8" "${work}/aus8" "MINUTEN=0" \
  "MITSCHNITT_TESTUHR_START=$(epoch '2026-03-04 12:00:00')" "MITSCHNITT_TESTUHR_SCHRITT_MS=250" \
  -- "${ziel8}/"
pid8=$lauf_pid
if ! warte_auf '(( $(zaehle "^### abgerissen" "$tag8") >= 3 ))'; then
  fail "Dauerlauf: Tagesdatei erreicht nicht drei Abbruchmarken (Attrappen-Sitzungen)"
  cat "${work}/aus8" 2>/dev/null
  beende_lauf "$pid8"
else
  beende_lauf "$pid8"
  erste="$(head -1 "$tag8")"
  fremd="$(grep -vE '^### |^[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3} data: ' "$tag8" | wc -l)"
  msanz="$(grep -oE '^[0-9:]{8}\.[0-9]{3}' "$tag8" | sort -u | wc -l)"
  esc_n="$(grep -c $'\033' "$tag8")"
  cr_n="$(grep -c $'\r' "$tag8")"
  rcs="$(grep '^### abgerissen' "$tag8" | sed -n 's/.*curl_rc=\([0-9]*\).*/\1/p' | head -2 | tr '\n' ' ')"
  if [[ ! "$erste" =~ ^###\ tagesbeginn\ 2026-03-04T ]]; then
    fail "Tagesdatei beginnt nicht mit '### tagesbeginn 2026-03-04T...': ${erste}"
  elif [[ "$(zaehle '^### tagesbeginn' "$tag8")" -ne 1 ]]; then
    fail "Tagesdatei traegt nicht genau eine tagesbeginn-Marke"
  elif [[ "$fremd" -ne 0 ]]; then
    fail "Tagesdatei enthaelt ${fremd} Zeilen, die weder Marke noch 'HH:MM:SS.mmm data: ...' sind (Rahmung?)"
  elif [[ "$esc_n" -ne 0 || "$cr_n" -ne 0 ]]; then
    fail "Tagesdatei enthaelt ESC-Bytes (${esc_n}) oder Wagenruecklaeufe (${cr_n})"
  elif ! grep -qF '[D][ups_hid:1]: <<S1-01-l>> text!' "$tag8"; then
    fail "Logzeile steht nicht ohne Farbcodes in der Tagesdatei"
  elif [[ "$(zaehle 'data: ' "$tag8")" -ne 8 ]]; then
    fail "Tagesdatei traegt nicht genau 8 data-Zeilen (Sitzungen 1+2)"
  elif [[ "$msanz" -lt 3 ]]; then
    fail "Millisekunden-Anteil der Zeitstempel variiert nicht (${msanz} verschiedene)"
  elif [[ "$(zaehle '^### verbunden' "$tag8")" -lt 2 ]]; then
    fail "Weniger als zwei verbunden-Marken in der Tagesdatei"
  elif [[ "$rcs" != "28 7 " ]]; then
    fail "Abbruchmarken tragen nicht curl_rc=28 (Sitzung 1) und curl_rc=7 (Sitzung 2): '${rcs}'"
  else
    ok "Dauerlauf: Tagesdatei gefiltert (nur Marken + 'HH:MM:SS.mmm data:'), ohne ESC/CR/Rahmung, curl_rc 28 und 7"
  fi
fi

# 9) Kurzmodus: eine einzelne Datei, gleicher Filter, keine Tagesdateien daneben.
stub9="$(neuer_stub)"
kurz9="${work}/kurz9"
mkdir -p "$kurz9"
sse_datei "${stub9}/sitzung-1.sse" K1 2
sse_datei "${stub9}/sitzung-2.sse" K2 2
echo 7 > "${stub9}/sitzung-2.rc"
starte_lauf "$stub9" "${work}/aus9" "MINUTEN=1" \
  "MITSCHNITT_TESTUHR_START=$(epoch '2026-03-04 12:00:00')" "MITSCHNITT_TESTUHR_SCHRITT_MS=250" \
  -- "${kurz9}/protokoll.log"
pid9=$lauf_pid
if ! warte_auf '(( $(zaehle "^### abgerissen" "${kurz9}/protokoll.log") >= 3 ))'; then
  fail "Kurzmodus: Protokolldatei erreicht nicht drei Abbruchmarken"
  beende_lauf "$pid9"
else
  beende_lauf "$pid9"
  fremd="$(grep -vE '^### |^[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3} data: ' "${kurz9}/protokoll.log" | wc -l)"
  if [[ "$(ls "$kurz9" | wc -l)" -ne 1 ]]; then
    fail "Kurzmodus legt neben der Protokolldatei weitere Dateien an: $(ls "$kurz9" | tr '\n' ' ')"
  elif [[ "$fremd" -ne 0 || "$(zaehle '^### tagesbeginn' "${kurz9}/protokoll.log")" -ne 0 ]]; then
    fail "Kurzmodus: Format weicht ab (fremde Zeilen: ${fremd}) oder tagesbeginn-Marke vorhanden"
  elif [[ "$(zaehle 'data: ' "${kurz9}/protokoll.log")" -ne 8 ]]; then
    fail "Kurzmodus: nicht genau 8 data-Zeilen"
  else
    ok "Kurzmodus: einzelne Datei, gleicher Filter und gleiches Format, keine Tagesdateien"
  fi
fi

# 10) MINUTEN=0 mit einer regulaeren Datei als Argument: Exitcode 2, bevor
#     etwas geschrieben oder curl aufgerufen wird.
stub10="$(neuer_stub)"
echo "bestand" > "${work}/regulaer.log"
PATH="${work}/bin:${PATH}" GERAET=stubgeraet STUB_DIR="$stub10" TMPDIR="$work" MINUTEN=0 \
  "$SKRIPT" "${work}/regulaer.log" > "${work}/aus10" 2>&1
rc10=$?
if [[ $rc10 -ne 2 ]]; then
  fail "MINUTEN=0 mit regulaerer Datei endet mit Exitcode ${rc10}, nicht 2"
elif [[ "$(cat "${work}/regulaer.log")" != "bestand" ]]; then
  fail "MINUTEN=0 mit regulaerer Datei hat die Datei veraendert"
elif [[ -e "${stub10}/aufgerufen" ]]; then
  fail "MINUTEN=0 mit regulaerer Datei hat vor dem Abbruch curl aufgerufen"
else
  ok "MINUTEN=0 mit regulaerer Datei: Exitcode 2 vor jeder Aktion"
fi

# 11) --auswerten: gepackt (.xz), .gz-Fixture, mehrere Dateien, Verzeichnis.
if ! command -v xz > /dev/null; then
  echo "SKIP - --auswerten auf .xz: xz fehlt"
elif [[ ! -f "$tag8" ]]; then
  fail "--auswerten auf .xz: Tagesdatei aus Pruefung 8 fehlt"
else
  aw="${work}/auswerten"
  mkdir -p "$aw"
  cp "$tag8" "${aw}/a.log"
  cp "$tag8" "${aw}/b.log"
  xz -k "${aw}/b.log"
  rm -f "${aw}/b.log"
  cp "$tag8" "${aw}/b.log.alt"
  roh="$("$SKRIPT" --auswerten "${aw}/a.log" 2>&1)"
  gepackt="$("$SKRIPT" --auswerten "${aw}/b.log.xz" 2>&1)"
  if [[ -z "$roh" || "$roh" != "$gepackt" ]]; then
    fail "--auswerten auf .log.xz liefert nicht denselben Text wie auf der ungepackten Datei"
  else
    ok "--auswerten: .log.xz liefert denselben Text wie die ungepackte Datei"
  fi
  gz_aus="$("$SKRIPT" --auswerten "$FIXTURE" 2>&1)"
  if ! echo "$gz_aus" | grep -q '17 Abbruchmarken'; then
    fail "--auswerten auf das .gz-Fixture meldet nicht 17 Abbruchmarken"
  else
    ok "--auswerten: .log.gz direkt gelesen (17 Abbruchmarken)"
  fi
  mkdir -p "${aw}/verz"
  cp "$kunst" "${aw}/verz/kunst-1.log"
  xz -c "$kunst" > "${aw}/verz/kunst-2.log.xz"
  echo "fremd" > "${aw}/verz/notiz.txt"
  zwei="$("$SKRIPT" --auswerten "$kunst" "${aw}/verz/kunst-2.log.xz" 2>&1)"
  verz="$("$SKRIPT" --auswerten "${aw}/verz" 2>&1)"
  if ! echo "$zwei" | grep -q '8 Abbruchmarken'; then
    fail "--auswerten mit zwei Dateien meldet nicht 8 Abbruchmarken"
  elif ! echo "$verz" | grep -q '8 Abbruchmarken'; then
    fail "--auswerten auf ein Verzeichnis (.log + .log.xz + fremde Datei) meldet nicht 8 Abbruchmarken"
  else
    ok "--auswerten: mehrere Dateien und Verzeichnis (fremde Dateien ignoriert)"
  fi
  # Ein abgeschnittenes Archiv warnt, die Auswertung geht weiter.
  head -c 40 "${aw}/verz/kunst-2.log.xz" > "${aw}/verz/kaputt.log.xz"
  kaputt="$("$SKRIPT" --auswerten "${aw}/verz/kaputt.log.xz" "$kunst" 2>&1)"
  if ! echo "$kaputt" | grep -q 'Warnung' || ! echo "$kaputt" | grep -q '4 Abbruchmarken'; then
    fail "--auswerten: kaputtes Archiv erzeugt keine Warnung oder stoppt die Auswertung"
  else
    ok "--auswerten: kaputtes Archiv wird gemeldet, die Auswertung laeuft weiter"
  fi
fi

# 12) Quelltext: das externe date-Programm wird nirgends aufgerufen
#     (Zeitstempel ueber EPOCHREALTIME und das printf-Builtin).
if grep -v '^[[:space:]]*#' "$SKRIPT" | grep -qE '\$\(date|`date|(^|[[:space:];|&(])date([[:space:]]|$)'; then
  fail "tools/ausfall-mitschnitt.sh ruft das externe date-Programm auf"
elif ! grep -q 'shopt -s lastpipe' "$SKRIPT"; then
  fail "tools/ausfall-mitschnitt.sh setzt 'shopt -s lastpipe' nicht"
else
  ok "Quelltext: kein externes date, lastpipe gesetzt"
fi

# ---------------------------------------------------------------------------
# Tageswechsel, Packen, Altlasten, Nie-loeschen, Plattenschutz, Sperre
# ---------------------------------------------------------------------------

inhalt_von() {
  case "$1" in
    *.xz) xz -dc -- "$1" ;;
    *) cat -- "$1" ;;
  esac
}

# 13) Tageswechsel + Altlasten + Nie-loeschen in EINEM vorab befuellten
#     Verzeichnis. Testuhr startet 23:59:40 am 2026-03-04; zwei Sitzungen mit
#     zusammen 40 data-Zeilen ueberschreiten Mitternacht.
stub13="$(neuer_stub)"
ziel13="${work}/dl13"
mkdir -p "$ziel13"
printf '### tagesbeginn 2026-03-01T00:00:00+01:00\n00:00:01.000 data: alt-eins\n' > "${ziel13}/dauerlauf-2026-03-01.log"
printf '### tagesbeginn 2026-03-02T00:00:00+01:00\n00:00:01.000 data: alt-zwei\n' | xz -c > "${ziel13}/dauerlauf-2026-03-02.log.xz"
echo "fremde notiz" > "${ziel13}/notiz.txt"
printf '### tagesbeginn 2026-03-04T00:00:00+01:00\n00:00:01.000 data: vorhanden\n' > "${ziel13}/dauerlauf-2026-03-04.log"
cp "${ziel13}/dauerlauf-2026-03-02.log.xz" "${work}/zwei-vorher.xz"
inventar=()
for f in dauerlauf-2026-03-01.log dauerlauf-2026-03-02.log.xz notiz.txt; do
  inventar+=("${f%.xz} $(inhalt_von "${ziel13}/${f}" | sha256sum | cut -d' ' -f1)")
done
sse_datei "${stub13}/sitzung-1.sse" S1 10
sse_datei "${stub13}/sitzung-2.sse" S2 10
echo 7 > "${stub13}/sitzung-2.rc"
echo 100 > "${stub13}/frei"
starte_lauf "$stub13" "${work}/aus13" "MINUTEN=0" "MITSCHNITT_FREI_GB_DATEI=${stub13}/frei" \
  "MITSCHNITT_TESTUHR_START=$(epoch '2026-03-04 23:59:40')" "MITSCHNITT_TESTUHR_SCHRITT_MS=1000" \
  -- "$ziel13"
pid13=$lauf_pid
if ! warte_auf '[[ -f "${stub13}/fertig" && -f "${ziel13}/dauerlauf-2026-03-04.log.xz" && ! -f "${ziel13}/dauerlauf-2026-03-04.log" && -f "${ziel13}/dauerlauf-2026-03-01.log.xz" && ! -f "${ziel13}/dauerlauf-2026-03-01.log" ]]'; then
  fail "Tageswechsel/Altlasten: Vortage werden nicht gepackt (Ablauf: $(ls "$ziel13" | tr '\n' ' '))"
  beende_lauf "$pid13"
else
  warte_auf '(( $(zaehle "^### abgerissen" "${ziel13}/dauerlauf-2026-03-05.log") >= 1 ))'
  beende_lauf "$pid13"
  tag4="${ziel13}/dauerlauf-2026-03-04.log.xz"
  tag5="${ziel13}/dauerlauf-2026-03-05.log"
  kennungen="$( (xz -dc -- "$tag4"; cat -- "$tag5") | grep -oE '<<S[12]-[0-9]+-[sl]>>' | sort | uniq -c)"
  fehlt_inventar=""
  for e in "${inventar[@]}"; do
    base="${e% *}"; soll="${e#* }"; gefunden=""
    for kand in "${ziel13}/${base}" "${ziel13}/${base}.xz"; do
      [[ -f "$kand" ]] && [[ "$(inhalt_von "$kand" | sha256sum | cut -d' ' -f1)" == "$soll" ]] && gefunden=1
    done
    [[ -n "$gefunden" ]] || fehlt_inventar="${fehlt_inventar} ${base}"
  done
  if ! xz -t -- "$tag4" "${ziel13}/dauerlauf-2026-03-01.log.xz" 2>/dev/null; then
    fail "Gepackte Tagesdateien sind kein gueltiges xz-Archiv"
  elif [[ ! -f "$tag5" ]]; then
    fail "Tagesdatei des neuen Tages dauerlauf-2026-03-05.log fehlt (oder wurde gepackt)"
  elif [[ "$(head -1 "$tag5")" != "### tagesbeginn 2026-03-05T"* ]]; then
    fail "Neue Tagesdatei beginnt nicht mit '### tagesbeginn 2026-03-05T...'"
  elif [[ "$(echo "$kennungen" | wc -l)" -ne 40 || -n "$(echo "$kennungen" | grep -vE '^ +1 ')" ]]; then
    fail "Nicht jede der 40 Kennungen steht genau einmal ueber beide Tagesdateien (Zeilen: $(echo "$kennungen" | wc -l))"
  elif grep -E ' data: ' "$tag5" | grep -vqE '^00:'; then
    fail "data-Zeilen des neuen Tages beginnen nicht mit 00:"
  elif [[ "$(inhalt_von "$tag4" | head -2)" != "$(printf '### tagesbeginn 2026-03-04T00:00:00+01:00\n00:00:01.000 data: vorhanden')" ]]; then
    fail "Vorab vorhandene Tagesdatei 2026-03-04 beginnt nicht mehr mit ihren zwei Zeilen"
  elif [[ "$(inhalt_von "$tag4" | grep -c '^### tagesbeginn')" -ne 1 ]]; then
    fail "Bei Neustart mitten am Tag wurde eine zweite tagesbeginn-Marke geschrieben"
  elif ! cmp -s "${ziel13}/dauerlauf-2026-03-02.log.xz" "${work}/zwei-vorher.xz"; then
    fail "Vorab gepackte Datei dauerlauf-2026-03-02.log.xz ist nicht mehr byte-identisch"
  elif [[ "$(cat "${ziel13}/notiz.txt")" != "fremde notiz" ]]; then
    fail "Fremde Datei notiz.txt wurde veraendert"
  elif [[ -n "$fehlt_inventar" ]]; then
    fail "Nie loeschen verletzt: Inhalt nicht mehr auffindbar fuer:${fehlt_inventar}"
  else
    ok "Tageswechsel packt Vortag per xz, Altlasten beim Start gepackt, 40 Kennungen genau einmal, nichts verloren"
  fi
fi

# 14) Plattenschutz: frei=100, 3, 3, 100 (Schwelle 5, Pruefung bei jeder Zeile).
stub14="$(neuer_stub)"
ziel14="${work}/dl14"
echo 100 > "${stub14}/frei"
for n in 1 2 3 4; do
  sse_datei "${stub14}/sitzung-${n}.sse" "P${n}" 3
done
echo 100 > "${stub14}/sitzung-1.frei"
echo 3 > "${stub14}/sitzung-2.frei"
echo 3 > "${stub14}/sitzung-3.frei"
echo 100 > "${stub14}/sitzung-4.frei"
tag14="${ziel14}/dauerlauf-2026-03-04.log"
starte_lauf "$stub14" "${work}/aus14" "MINUTEN=0" "MITSCHNITT_FREI_GB_DATEI=${stub14}/frei" \
  "MIN_FREI_GB=5" "PLATTEN_PRUEFUNG_S=0" \
  "MITSCHNITT_TESTUHR_START=$(epoch '2026-03-04 12:00:00')" "MITSCHNITT_TESTUHR_SCHRITT_MS=100" \
  -- "$ziel14"
pid14=$lauf_pid
if ! warte_auf '[[ -f "${stub14}/fertig" ]] && (( $(zaehle "^### abgerissen" "$tag14") >= 5 ))'; then
  fail "Plattenschutz: Lauf erreicht die fuenfte Sitzung nicht"
  beende_lauf "$pid14"
else
  # Sperre: ein zweiter Start auf dasselbe Verzeichnis, waehrend der erste laeuft.
  stub14b="$(neuer_stub)"
  ( export PATH="${work}/bin:${PATH}" GERAET=stubgeraet TZ=Europe/Vienna STUB_DIR="$stub14b" TMPDIR="$work" MINUTEN=0
    timeout 10 "$SKRIPT" "$ziel14" > "${work}/aus14b" 2>&1 )
  rc14b=$?
  beende_lauf "$pid14"
  pausiert_n="$(zaehle '^### pausiert .* frei=3$' "$tag14")"
  fortges_n="$(zaehle '^### fortgesetzt .* frei=100$' "$tag14")"
  reihenfolge="$(grep -nE '^### (pausiert|fortgesetzt)' "$tag14" | sed 's/^[0-9]*:### \([a-z]*\) .*/\1/' | tr '\n' ' ')"
  if [[ "$pausiert_n" -ne 1 || "$fortges_n" -ne 1 ]]; then
    fail "Plattenschutz: erwartet je eine pausiert- (frei=3) und fortgesetzt-Marke (frei=100), gefunden ${pausiert_n}/${fortges_n}"
  elif [[ "$reihenfolge" != "pausiert fortgesetzt " ]]; then
    fail "Plattenschutz: Reihenfolge der Marken ist '${reihenfolge}'"
  elif ! grep -qF '<<P1-01-s>>' "$tag14" || ! grep -qF '<<P4-03-l>>' "$tag14"; then
    fail "Plattenschutz: Kennungen aus Sitzung 1 und 4 fehlen"
  elif grep -qE '<<P[23]-' "$tag14"; then
    fail "Plattenschutz: Kennungen aus den pausierten Sitzungen 2/3 wurden trotzdem geschrieben"
  elif [[ "$(zaehle '^### abgerissen' "$tag14")" -lt 5 || "$(zaehle '^### verbunden' "$tag14")" -lt 5 ]]; then
    fail "Plattenschutz: verbunden/abgerissen-Marken liefen waehrend der Pause nicht weiter"
  else
    ok "Plattenschutz: genau eine pausiert- und eine fortgesetzt-Marke, Pausendaten verworfen, Marken laufen weiter"
  fi
  if [[ $rc14b -ne 4 ]]; then
    fail "Zweiter Start auf dasselbe Verzeichnis endet mit Exitcode ${rc14b}, nicht 4 (Sperre)"
  else
    ok "Sperre: zweiter Start auf dasselbe Verzeichnis endet mit Exitcode 4"
  fi
fi

# 15) Echte Platzmessung (df): unerreichbare Schwelle -> pausiert, nichts geschrieben.
stub15="$(neuer_stub)"
ziel15="${work}/dl15"
sse_datei "${stub15}/sitzung-1.sse" D1 2
tag15="${ziel15}/dauerlauf-2026-03-04.log"
starte_lauf "$stub15" "${work}/aus15" "MINUTEN=0" "MIN_FREI_GB=999999999" "PLATTEN_PRUEFUNG_S=0" \
  "MITSCHNITT_TESTUHR_START=$(epoch '2026-03-04 12:00:00')" "MITSCHNITT_TESTUHR_SCHRITT_MS=100" \
  -- "$ziel15"
pid15=$lauf_pid
if ! warte_auf '(( $(zaehle "^### abgerissen" "$tag15") >= 2 ))'; then
  fail "df-Messung: Lauf erreicht keine zwei Abbruchmarken"
  beende_lauf "$pid15"
else
  beende_lauf "$pid15"
  if [[ "$(zaehle '^### pausiert .* frei=[0-9]+$' "$tag15")" -ne 1 ]]; then
    fail "df-Messung: erwartet genau eine pausiert-Marke mit frei=<zahl>"
  elif grep -qF '<<D1-' "$tag15"; then
    fail "df-Messung: data-Zeilen wurden trotz Pause geschrieben"
  else
    ok "Platzmessung per df: unerreichbare Schwelle pausiert die Aufzeichnung"
  fi
fi

# 16) Ungueltige Zahlen in MIN_FREI_GB / PLATTEN_PRUEFUNG_S: Exit 2, nichts angelegt.
stub16="$(neuer_stub)"
alle16=1
for kombi in "MIN_FREI_GB=abc" "MIN_FREI_GB=1+1" "MIN_FREI_GB=" "PLATTEN_PRUEFUNG_S=x[\$(touch ${work}/pwned)]" "PLATTEN_PRUEFUNG_S=-5"; do
  env PATH="${work}/bin:${PATH}" GERAET=stubgeraet STUB_DIR="$stub16" TMPDIR="$work" MINUTEN=0 "$kombi" \
    "$SKRIPT" "${work}/dl16" > /dev/null 2>&1
  rc16=$?
  if [[ $rc16 -ne 2 ]]; then
    fail "Ungueltiger Wert '${kombi}' endet mit Exitcode ${rc16}, nicht 2"
    alle16=0
  fi
done
if [[ -e "${work}/pwned" ]]; then
  fail "Ungueltiger Wert wurde als Code ausgewertet (pwned-Datei entstanden)"
elif [[ -e "${work}/dl16" ]]; then
  fail "Ungueltige Zahlen: Verzeichnis wurde trotzdem angelegt"
elif (( alle16 )); then
  ok "Ungueltige Zahlen in MIN_FREI_GB/PLATTEN_PRUEFUNG_S enden mit Exitcode 2, ohne Code-Auswertung"
fi

# 17) Quelltext: loeschen nie, xz nur als 'nice -n 19 xz -6e --' (ohne Erzwingen/Behalten).
nc="$(grep -v '^[[:space:]]*#' "$SKRIPT")"
rm_zeilen="$(echo "$nc" | grep -E '(^|[[:space:];|&(])rm([[:space:]]|$)' | grep -v 'rm -rf "\$netrc_dir"' || true)"
if [[ -n "$rm_zeilen" ]]; then
  fail "Skript loescht ausser dem netrc-Verzeichnis etwas: ${rm_zeilen}"
elif echo "$nc" | grep -qE -- '-delete|unlink|truncate|shred|(^|[[:space:]])mv([[:space:]]|$)'; then
  fail "Skript enthaelt -delete/unlink/truncate/shred/mv"
elif ! echo "$nc" | grep -q 'nice -n 19 xz -6e --'; then
  fail "Skript enthaelt nicht den gesperrten Aufruf 'nice -n 19 xz -6e --'"
elif echo "$nc" | grep -E '\bxz\b' | grep -qE -- '--force|--keep|[[:space:]]-[[:alnum:]]*[fk]'; then
  fail "xz-Aufruf traegt einen Erzwingen- oder Behalten-Schalter"
elif echo "$nc" | grep -qE '7z|zstd|brotli|bzip3|gzip -'; then
  fail "Skript verwendet ein anderes Kompressionswerkzeug als xz"
else
  ok "Quelltext: nichts wird geloescht, xz nur als 'nice -n 19 xz -6e --' ohne Erzwingen/Behalten"
fi

# 18) Repo-Kopie der Unit: byte-gleich mit der Ausgabe des Generators (Pfade
#     normalisiert), Verzeichnis-ExecStart, Nice, Idle-IO, feste Zeitzone.
#     Es wird nichts installiert: nur --nur-unit-schreiben in ein temporaeres
#     XDG_CONFIG_HOME.
REPO_UNIT="${ROOT}/tools/ausfall-mitschnitt.service"
xdg18="${work}/xdg-config-18"
gen18="$(PROTOKOLL_DIR=/home/claude/.local/state/eaton-ausfall XDG_CONFIG_HOME="$xdg18" \
  "$DAUERLAUF" installieren --nur-unit-schreiben 2>&1)"
rc18=$?
unit18="${xdg18}/systemd/user/ausfall-mitschnitt.service"
if [[ $rc18 -ne 0 || ! -f "$unit18" ]]; then
  fail "Generator schreibt keine Unit (Exitcode ${rc18}): ${gen18}"
elif [[ ! -f "$REPO_UNIT" ]]; then
  fail "tools/ausfall-mitschnitt.service fehlt im Repo"
else
  sed "s|${ROOT}|/home/claude/eaton|g" "$unit18" > "${work}/unit18.normalisiert"
  fehlend=""
  for zeile in 'Restart=always' 'Environment=MINUTEN=0' 'Environment=TZ=Europe/Vienna' 'Nice=10' \
               'IOSchedulingClass=idle' \
               'ExecStart=/home/claude/eaton/tools/ausfall-mitschnitt.sh /home/claude/.local/state/eaton-ausfall/dauerlauf/'; do
    grep -qxF "$zeile" "$REPO_UNIT" || fehlend="${fehlend} [${zeile}]"
  done
  if ! diff -u "$REPO_UNIT" "${work}/unit18.normalisiert" > "${work}/unit18.diff"; then
    fail "Repo-Unit weicht vom Generator ab: $(head -12 "${work}/unit18.diff" | tr '\n' '|')"
  elif [[ -n "$fehlend" ]]; then
    fail "Repo-Unit enthaelt nicht:${fehlend}"
  else
    ok "tools/ausfall-mitschnitt.service ist deckungsgleich mit dem Generator (Verzeichnis-ExecStart, Nice, Idle-IO, TZ)"
  fi
fi

# 19) status gegen ein befuelltes Tagesverzeichnis -- mit einer systemctl-
#     Attrappe auf PATH, damit das echte systemd nie angefasst wird.
mkdir -p "${work}/bin19"
cat > "${work}/bin19/systemctl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *show-environment*) exit 0 ;;
  *is-active*) echo active; exit 0 ;;
  *) echo "systemctl-Attrappe: unerwarteter Aufruf: $*" >&2; exit 1 ;;
esac
STUB
chmod +x "${work}/bin19/systemctl"
pd19="${work}/pd19"
mkdir -p "${pd19}/dauerlauf"
printf '### tagesbeginn 2026-03-01T00:00:00+01:00\n' | xz -c > "${pd19}/dauerlauf/dauerlauf-2026-03-01.log.xz"
printf '### tagesbeginn 2026-03-02T00:00:00+01:00\n### abgerissen 2026-03-02T00:05:00+01:00 curl_rc=28\n### abgerissen 2026-03-02T00:10:00+01:00 curl_rc=7\n### pausiert 2026-03-02T00:11:00+01:00 frei=3\n' > "${pd19}/dauerlauf/dauerlauf-2026-03-02.log"
st19="$(PATH="${work}/bin19:${PATH}" PROTOKOLL_DIR="$pd19" "$DAUERLAUF" status 2>&1)"
rc19=$?
if [[ $rc19 -ne 0 ]]; then
  fail "status endet mit Exitcode ${rc19}: ${st19}"
elif ! echo "$st19" | grep -q '1 ungepackt (.log), 1 gepackt (.log.xz)'; then
  fail "status nennt die Anzahl der Tagesdateien nicht: ${st19}"
elif ! echo "$st19" | grep -q 'Aktuelle Tagesdatei: .*dauerlauf-2026-03-02\.log$'; then
  fail "status nennt nicht die lexikografisch letzte Tagesdatei"
elif ! echo "$st19" | grep -q 'moeglicher Geraeteneustart): 1$'; then
  fail "status zaehlt Abbruchmarken mit curl_rc != 28 nicht richtig"
elif ! echo "$st19" | grep -q 'Plattenschutz-Pausen (### pausiert): 1$'; then
  fail "status zaehlt Plattenschutz-Pausen nicht"
elif ! echo "$st19" | grep -q '^Gesamtgroesse: '; then
  fail "status meldet die Gesamtgroesse nicht"
else
  ok "status: Tagesdateien, Gesamtgroesse, aktuelle Tagesdatei, Neustarts und Pausen (systemctl-Attrappe)"
fi

exit $fehler
