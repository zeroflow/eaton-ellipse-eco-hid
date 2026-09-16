#!/usr/bin/env bash
# Geraetefreier Test fuer tools/nut-status-mitschnitt.py gegen einen lokalen
# NUT-Stub (Aufgabe 1, Plan 06-06).
#
# Der Stub beantwortet GET VAR: im ersten Durchlauf ups.status "OL CHRG" und
# ups.timer.shutdown "-1", ab dem zweiten "FSD OL CHRG" und "55", fuer
# output.voltage immer ERR VAR-NOT-SUPPORTED. Nach dem zweiten Durchlauf
# (16. beantworteter GET VAR insgesamt) schliesst er die Verbindung einmal --
# das Werkzeug muss das als FEHLER-Zeile melden und im naechsten Intervall neu
# verbinden (simuliert den ESP-Neustart aus T4).
#
# Geruest wie tests/ausfall_mitschnitt_test.sh: ok()/fail() je Pruefung,
# Exitcode 0 nur wenn alle Pruefungen bestehen.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="${ROOT}/tools/nut-status-mitschnitt.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [[ ! -f "$TOOL" ]]; then
  echo "FAIL - Werkzeug fehlt: ${TOOL}"
  exit 1
fi

fehler=0
ok() { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; fehler=1; }

# --- Stub-Server ------------------------------------------------------------
STUB="${WORK}/nut_status_stub.py"
PORTDATEI="${WORK}/port"

cat > "$STUB" <<'PY'
"""Lokaler NUT-Stub fuer nut_status_mitschnitt_test.sh -- kein echtes Geraet,
keine Anmeldung, keine Zugangsdaten."""
import socket
import sys
import threading

portdatei = sys.argv[1]

server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(("127.0.0.1", 0))
server.listen(5)
port = server.getsockname()[1]

with open(portdatei, "w", encoding="utf-8") as f:
    f.write(str(port))

zustand = {"beantwortet": 0, "einmal_geschlossen": False}
lock = threading.Lock()


def wert_fuer(name, durchlauf):
    """(wert, ist_fehler) fuer eine Variable im gegebenen (1-indexierten) Durchlauf."""
    if name == "ups.status":
        return ("OL CHRG" if durchlauf == 1 else "FSD OL CHRG"), False
    if name == "ups.timer.shutdown":
        return ("-1" if durchlauf == 1 else "55"), False
    if name == "output.voltage":
        return "VAR-NOT-SUPPORTED", True
    return "0", False


def handle(conn):
    conn_file = conn.makefile("rw", encoding="ascii", newline="\n")
    try:
        while True:
            zeile = conn_file.readline()
            if not zeile:
                break
            zeile = zeile.rstrip("\n").rstrip("\r")
            teile = zeile.split(" ")
            # Erwartet: GET VAR <ups> <name>
            if len(teile) != 4 or teile[0] != "GET" or teile[1] != "VAR":
                conn_file.write("ERR INVALID-ARGUMENT\n")
                conn_file.flush()
                continue
            ups, name = teile[2], teile[3]

            with lock:
                durchlauf = (zustand["beantwortet"] // 8) + 1
                wert, ist_fehler = wert_fuer(name, durchlauf)
                if ist_fehler:
                    conn_file.write(f"ERR {wert}\n")
                else:
                    conn_file.write(f'VAR {ups} {name} "{wert}"\n')
                conn_file.flush()
                zustand["beantwortet"] += 1

                schliessen_jetzt = (
                    zustand["beantwortet"] == 16 and not zustand["einmal_geschlossen"]
                )
                if schliessen_jetzt:
                    zustand["einmal_geschlossen"] = True

            if schliessen_jetzt:
                break
    except (OSError, ConnectionError):
        pass
    finally:
        try:
            conn.close()
        except OSError:
            pass


try:
    while True:
        conn, _ = server.accept()
        handle(conn)
except (OSError, KeyboardInterrupt):
    pass
PY

python3 "$STUB" "$PORTDATEI" >"${WORK}/stub.log" 2>&1 &
STUB_PID=$!
trap 'rm -rf "$WORK"; kill "$STUB_PID" 2>/dev/null || true' EXIT

for _ in $(seq 1 50); do
  [[ -s "$PORTDATEI" ]] && break
  sleep 0.1
done
if [[ ! -s "$PORTDATEI" ]]; then
  fail "Stub-Server hat innerhalb von 5 s keinen Port gemeldet"
  cat "${WORK}/stub.log" 2>/dev/null || true
  echo
  echo "Mindestens eine Pruefung fehlgeschlagen."
  exit 1
fi
PORT="$(cat "$PORTDATEI")"

# --- Werkzeug gegen den Stub laufen lassen -----------------------------------
AUSGABE="${WORK}/mitschnitt.log"
python3 "$TOOL" --host 127.0.0.1 --port "$PORT" --ups eaton --intervall 0.2 --sekunden 1.5 --ausgabe "$AUSGABE"
rc=$?

kill "$STUB_PID" 2>/dev/null || true
wait "$STUB_PID" 2>/dev/null || true

if [[ $rc -eq 0 ]]; then
  ok "Werkzeug endet mit Exitcode 0"
else
  fail "Werkzeug endet mit Exitcode ${rc}, nicht 0"
fi

if [[ ! -s "$AUSGABE" ]]; then
  fail "Ausgabedatei ist leer oder fehlt: ${AUSGABE}"
  cat "${WORK}/stub.log" 2>/dev/null || true
else
  if grep -qE '^[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3} .*ups\.status="OL CHRG".*ups\.timer\.shutdown="-1"' "$AUSGABE"; then
    ok 'Zeile mit ups.status="OL CHRG" und ups.timer.shutdown="-1" (erster Durchlauf)'
  else
    fail 'keine Zeile mit ups.status="OL CHRG" und ups.timer.shutdown="-1" gefunden'
  fi

  if grep -qE 'ups\.status="FSD OL CHRG".*ups\.timer\.shutdown="55"' "$AUSGABE"; then
    ok 'Zeile mit ups.status="FSD OL CHRG" und ups.timer.shutdown="55" (ab dem zweiten Durchlauf)'
  else
    fail 'keine Zeile mit ups.status="FSD OL CHRG" und ups.timer.shutdown="55" gefunden'
  fi

  if grep -q 'output.voltage=ERR:VAR-NOT-SUPPORTED' "$AUSGABE"; then
    ok 'output.voltage=ERR:VAR-NOT-SUPPORTED'
  else
    fail 'output.voltage=ERR:VAR-NOT-SUPPORTED fehlt'
  fi

  gesamt_zeilen="$(wc -l < "$AUSGABE")"
  fehler_zeile="$(grep -n '^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\.[0-9][0-9][0-9] FEHLER' "$AUSGABE" | head -1 | cut -d: -f1)"
  if [[ -z "$fehler_zeile" ]]; then
    fail "keine FEHLER-Zeile gefunden -- die Wiederverbindung wurde nicht ausgeloest oder nicht protokolliert"
  elif (( fehler_zeile >= gesamt_zeilen )); then
    fail "FEHLER-Zeile (${fehler_zeile}) ist die letzte Zeile -- keine weitere Datenzeile danach (keine Wiederverbindung belegt)"
  else
    ok "FEHLER-Zeile (Zeile ${fehler_zeile}) gefolgt von mindestens einer weiteren Datenzeile (Wiederverbindung)"
  fi

  if grep -qE 'USERNAME|PASSWORD' "$AUSGABE"; then
    fail "Ausgabe enthaelt Zugangsdaten-Schluesselwoerter"
  else
    ok "keine Zugangsdaten in der Ausgabe"
  fi
fi

echo
if (( fehler )); then
  echo "Mindestens eine Pruefung fehlgeschlagen."
else
  echo "Alle Pruefungen bestanden."
fi
exit $fehler
