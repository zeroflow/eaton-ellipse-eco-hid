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

# 3) Der Exitcode der curl-Pipeline wird VOR der echo-Zeile der Abbruchmarke
#    gerettet -- geprueft ueber die Reihenfolge im Quelltext.
rc_zeile="$(grep -n '^  rc=\$?' "$SKRIPT" | head -1 | cut -d: -f1)"
echo_zeile="$(grep -n 'echo "### abgerissen .*curl_rc=' "$SKRIPT" | head -1 | cut -d: -f1)"
if [[ -z "$rc_zeile" || -z "$echo_zeile" ]]; then
  fail "rc=\$?-Rettung oder Abbruchmarken-echo im Quelltext nicht gefunden"
elif (( rc_zeile >= echo_zeile )); then
  fail "rc=\$? (Zeile ${rc_zeile}) steht nicht vor der Abbruchmarke (Zeile ${echo_zeile})"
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

exit $fehler
