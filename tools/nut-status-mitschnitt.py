#!/usr/bin/env python3
"""Schneidet den NUT-Kanal (Port 3493) ohne Anmeldung mit, im festen Intervall.

Fragt fuer eine feste Liste von Variablen (ups.status, ups.timer.shutdown,
ups.timer.start, ups.delay.shutdown, ups.delay.start, battery.charge,
battery.charge.low, output.voltage) je Intervall ``GET VAR <ups> <name>`` ab
und schreibt eine Zeile ``HH:MM:SS.mmm name="wert" name="wert" ...``. Fuer
``ERR``-Antworten steht ``name=ERR:<code>`` in der Zeile. `GET VAR` verlangt
keine Anmeldung (`tests/nut_read_commands_unauthenticated_test.sh`) -- dieses
Werkzeug meldet sich nie an, liest keine Zugangsdaten und schreibt keine.

Bei Socket-Fehler oder Timeout wird eine Zeile ``HH:MM:SS.mmm FEHLER <text>``
geschrieben, die Verbindung verworfen und im naechsten Intervall neu
aufgebaut -- das ESP kann waehrend eines Mitschnitts neu starten (T4).

Aufruf:
    python3 tools/nut-status-mitschnitt.py --sekunden 20 [--intervall 2]
        [--host HOST] [--port 3493] [--ups eaton] [--ausgabe DATEI]

Der Host kommt, in dieser Reihenfolge, aus --host, der Umgebungsvariable
NUT_HOST oder dem aus device_name in eaton-ellipse-eco.yaml abgeleiteten
Default (wie tools/nut-vars.py).
"""

import argparse
import os
import re
import socket
import sys
import time
from datetime import datetime
from pathlib import Path

YAML_PATH = Path(__file__).resolve().parent.parent / "eaton-ellipse-eco.yaml"

# Reihenfolge bestimmt die Reihenfolge in jeder Ausgabezeile.
VARIABLEN = [
    "ups.status",
    "ups.timer.shutdown",
    "ups.timer.start",
    "ups.delay.shutdown",
    "ups.delay.start",
    "battery.charge",
    "battery.charge.low",
    "output.voltage",
]

SOCKET_TIMEOUT_SEC = 3.0


def _default_host():
    """Leitet den Standard-Host aus device_name in eaton-ellipse-eco.yaml ab --
    dieselbe Herleitung wie tools/nut-vars.py::_default_host() (Plan 06-05: die
    zuvor hartcodierte IP 192.168.4.187 war veraltet). Bei fehlender YAML oder
    fehlendem Schluessel faellt die Funktion auf dieselbe alte IP zurueck.
    """
    try:
        text = YAML_PATH.read_text()
        match = re.search(r'^\s*device_name:\s*"?([^"\n]+?)"?\s*$', text, re.MULTILINE)
        if match:
            return match.group(1)
    except OSError:
        pass
    return "192.168.4.187"


DEFAULT_HOST = os.environ.get("NUT_HOST", _default_host())
DEFAULT_PORT = 3493
DEFAULT_UPS = "eaton"
DEFAULT_INTERVALL_SEC = 2.0


def read_line(sock_file):
    """Wie tools/nut-vars.py::read_line -- eine Zeile lesen, \\r\\n abstreifen."""
    line = sock_file.readline()
    if not line:
        raise ConnectionError("Verbindung vom NUT-Server geschlossen")
    return line.rstrip("\n").rstrip("\r")


def connect(host, port):
    """Baut eine einzelne, unangemeldete TCP-Verbindung auf."""
    sock = socket.create_connection((host, port), timeout=SOCKET_TIMEOUT_SEC)
    sock.settimeout(SOCKET_TIMEOUT_SEC)
    sock_file = sock.makefile("rw", encoding="ascii", newline="\n")
    return sock, sock_file


def get_var(sock_file, ups, name):
    """Fragt eine Variable per GET VAR ab. Liefert (wert_oder_fehlercode, ist_fehler)."""
    sock_file.write(f"GET VAR {ups} {name}\n")
    sock_file.flush()
    line = read_line(sock_file)

    prefix = f"VAR {ups} {name} "
    if line.startswith(prefix):
        value = line[len(prefix):].strip()
        if value.startswith('"') and value.endswith('"') and len(value) >= 2:
            value = value[1:-1]
        return value, False
    if line.startswith("ERR "):
        return line[len("ERR "):].strip(), True
    raise RuntimeError(f"Unerwartete Antwort auf GET VAR {ups} {name}: {line}")


def zeitstempel():
    jetzt = datetime.now()
    return jetzt.strftime("%H:%M:%S") + f".{jetzt.microsecond // 1000:03d}"


def schreibe(ausgabe, zeile):
    ausgabe.write(zeile + "\n")
    ausgabe.flush()


def zeile_fuer_intervall(sock_file, ups):
    """Fragt alle VARIABLEN ab und baut die Ausgabezeile. Bricht bei Fehler ab
    und gibt (None, fehler) zurueck -- die Zeile wird nur bei vollstaendigem
    Erfolg geschrieben."""
    teile = []
    for name in VARIABLEN:
        wert, ist_fehler = get_var(sock_file, ups, name)
        if ist_fehler:
            teile.append(f"{name}=ERR:{wert}")
        else:
            teile.append(f'{name}="{wert}"')
    return f"{zeitstempel()} " + " ".join(teile)


def main():
    parser = argparse.ArgumentParser(
        description="NUT-Status-Mitschnitt ohne Anmeldung (Port 3493)"
    )
    parser.add_argument(
        "--host", default=DEFAULT_HOST,
        help=f"NUT-Server-Host (Default: {DEFAULT_HOST}, ueberschreibbar per NUT_HOST)",
    )
    parser.add_argument("--port", type=int, default=DEFAULT_PORT, help=f"NUT-Server-Port (Default: {DEFAULT_PORT})")
    parser.add_argument("--ups", default=DEFAULT_UPS, help=f"UPS-Name (Default: {DEFAULT_UPS})")
    parser.add_argument(
        "--intervall", type=float, default=DEFAULT_INTERVALL_SEC,
        help=f"Abstand zwischen zwei Mitschnitten in Sekunden (Default: {DEFAULT_INTERVALL_SEC})",
    )
    parser.add_argument("--sekunden", type=float, required=True, help="Gesamtlaufzeit in Sekunden")
    parser.add_argument(
        "--ausgabe", default=None,
        help="Datei zum Anhaengen (ohne Angabe: stdout)",
    )
    args = parser.parse_args()

    if args.intervall <= 0:
        print("Fehler: --intervall muss groesser als 0 sein", file=sys.stderr)
        return 2
    if args.sekunden <= 0:
        print("Fehler: --sekunden muss groesser als 0 sein", file=sys.stderr)
        return 2

    ausgabe = open(args.ausgabe, "a", encoding="utf-8") if args.ausgabe else sys.stdout

    sock = None
    sock_file = None
    try:
        start = time.monotonic()
        ende = start + args.sekunden
        naechstes_intervall = start

        while True:
            jetzt = time.monotonic()
            if jetzt >= ende:
                break
            if jetzt < naechstes_intervall:
                time.sleep(min(naechstes_intervall - jetzt, ende - jetzt))
                continue
            naechstes_intervall += args.intervall

            if sock is None:
                try:
                    sock, sock_file = connect(args.host, args.port)
                except OSError as exc:
                    schreibe(ausgabe, f"{zeitstempel()} FEHLER {exc}")
                    sock = sock_file = None
                    continue

            try:
                zeile = zeile_fuer_intervall(sock_file, args.ups)
            except (OSError, ConnectionError, RuntimeError) as exc:
                schreibe(ausgabe, f"{zeitstempel()} FEHLER {exc}")
                try:
                    sock.close()
                except OSError:
                    pass
                sock = sock_file = None
                continue

            schreibe(ausgabe, zeile)
    finally:
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
        if ausgabe is not sys.stdout:
            ausgabe.close()

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"Fehler: {exc}", file=sys.stderr)
        sys.exit(2)
