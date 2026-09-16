#!/usr/bin/env python3
"""Liest NUT-Variablen ohne installiertes upsc-Werkzeug aus.

Verbindet direkt per TCP zum NUT-Server, meldet sich mit Zugangsdaten aus
secrets.yaml an und fragt LIST VAR <ups> ab. Nur Standardbibliothek.

Aufruf:
    python3 tools/nut-vars.py [--host HOST] [--port PORT] [--ups NAME]

Der Host kommt, in dieser Reihenfolge, aus --host, der Umgebungsvariable
NUT_HOST oder dem eingebauten Default.
"""

import argparse
import os
import re
import socket
import sys
import time
from pathlib import Path

SECRETS_PATH = Path(__file__).resolve().parent.parent / "secrets.yaml"
YAML_PATH = Path(__file__).resolve().parent.parent / "eaton-ellipse-eco.yaml"


def _default_host():
    """Leitet den Standard-Host aus device_name in eaton-ellipse-eco.yaml ab, wie
    tools/ausfall-mitschnitt.sh es bereits tut -- die zuvor hartcodierte IP war
    veraltet (Befund Plan 06-05: 192.168.4.187 ARP FAILED, tatsaechliche Adresse
    per DNS/Suchdomaene 192.168.4.32, DHCP-Wechsel). Ein Hostname statt einer IP
    uebersteht kuenftige DHCP-Wechsel; bei fehlender YAML/fehlendem Schluessel
    faellt die Funktion auf die alte IP zurueck, statt den Aufruf hart zu brechen.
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

# Anmeldeversuche fuer connect_and_login(). Gemessen: 4 von 6 aufeinanderfolgenden
# Laeufen starben mit ConnectionResetError waehrend des Logins, obwohl das Geraet
# gesund war und korrekte Daten lieferte. Die Ursache ist nicht ermittelt -- weder
# volle Client-Tabelle noch abgelehntes Passwort erklaeren das (siehe ARBEITSSTAND.md,
# Upstream-Befund zum Verbindungsabbruch). Der Neuversuch umgeht das ungeklaerte
# Symptom, ohne es zu erklaeren.
LOGIN_ATTEMPTS = 3
RETRY_DELAY_SECONDS = 2


def read_secret(name, secrets_text):
    """Liest den Wert eines einfachen 'schluessel: wert'-Eintrags aus secrets.yaml."""
    match = re.search(
        r'^\s*' + re.escape(name) + r'\s*:\s*"?([^"\n]+?)"?\s*$',
        secrets_text,
        re.MULTILINE,
    )
    if not match:
        raise ValueError(f"Schluessel '{name}' nicht in secrets.yaml gefunden")
    return match.group(1)


def read_credentials():
    if not SECRETS_PATH.is_file():
        raise FileNotFoundError(f"secrets.yaml nicht gefunden unter {SECRETS_PATH}")
    text = SECRETS_PATH.read_text()
    username = read_secret("nut_username", text)
    password = read_secret("nut_password", text)
    return username, password


def read_line(sock_file):
    line = sock_file.readline()
    if not line:
        raise ConnectionError("Verbindung vom NUT-Server geschlossen")
    return line.rstrip("\n").rstrip("\r")


def connect_and_login(host, port, username, password):
    """Baut die TCP-Verbindung auf und meldet sich am NUT-Server an.

    Bei einem Fehler schliesst diese Funktion den Socket selbst wieder -- der
    Aufrufer (main(), im Neuversuch-Loop) bekommt entweder eine offene,
    angemeldete Verbindung oder gar keine.
    """
    sock = socket.create_connection((host, port), timeout=10)
    try:
        sock_file = sock.makefile("rw", encoding="ascii", newline="\n")

        sock_file.write(f"USERNAME {username}\n")
        sock_file.flush()
        reply = read_line(sock_file)
        if not reply.startswith("OK"):
            raise RuntimeError(f"USERNAME nicht bestaetigt: {reply}")

        sock_file.write(f"PASSWORD {password}\n")
        sock_file.flush()
        reply = read_line(sock_file)
        if not reply.startswith("OK"):
            raise RuntimeError(f"PASSWORD nicht bestaetigt: {reply}")

        return sock, sock_file
    except Exception:
        try:
            sock.close()
        except OSError:
            pass
        raise


def main():
    parser = argparse.ArgumentParser(description="NUT-Variablen ohne upsc auslesen")
    parser.add_argument("--host", default=DEFAULT_HOST, help=f"NUT-Server-Host (Default: {DEFAULT_HOST}, ueberschreibbar per NUT_HOST)")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT, help=f"NUT-Server-Port (Default: {DEFAULT_PORT})")
    parser.add_argument("--ups", default=DEFAULT_UPS, help=f"UPS-Name (Default: {DEFAULT_UPS})")
    args = parser.parse_args()

    username, password = read_credentials()

    sock = sock_file = None
    last_error = None
    for attempt in range(1, LOGIN_ATTEMPTS + 1):
        try:
            sock, sock_file = connect_and_login(args.host, args.port, username, password)
            break
        except (OSError, RuntimeError) as exc:
            last_error = exc
            if attempt < LOGIN_ATTEMPTS:
                time.sleep(RETRY_DELAY_SECONDS)
    else:
        print(
            f"Fehler: Anmeldung am NUT-Server nach {LOGIN_ATTEMPTS} Versuchen "
            f"fehlgeschlagen: {last_error}",
            file=sys.stderr,
        )
        return 1

    try:
        try:
            sock_file.write(f"LIST VAR {args.ups}\n")
            sock_file.flush()

            first = read_line(sock_file)
            if not first.startswith(f"BEGIN LIST VAR {args.ups}"):
                raise RuntimeError(f"Unerwartete Antwort auf LIST VAR: {first}")

            variables = []
            while True:
                line = read_line(sock_file)
                if line.startswith(f"END LIST VAR {args.ups}"):
                    break
                # Format: VAR <ups> <name> "<wert>"
                prefix = f"VAR {args.ups} "
                if not line.startswith(prefix):
                    continue
                rest = line[len(prefix):]
                name, _, value = rest.partition(" ")
                value = value.strip()
                if value.startswith('"') and value.endswith('"') and len(value) >= 2:
                    value = value[1:-1]
                variables.append((name, value))

            for name, value in sorted(variables):
                print(f"{name} {value}")
        finally:
            try:
                sock_file.write("LOGOUT\n")
                sock_file.flush()
            except OSError:
                pass
            try:
                sock_file.close()
            except OSError:
                pass
    finally:
        # Schlucken: sonst kann ein Fehler beim Schliessen (z. B. BrokenPipeError,
        # wenn der NUT-Server die Verbindung schon zurueckgesetzt hat) die
        # eigentliche Ursache verdecken, die gerade aus dem try-Block nach oben
        # propagiert.
        try:
            sock.close()
        except OSError:
            pass

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        # Kein Python-Traceback fuer den Nutzer -- die Fehlermeldung selbst
        # bleibt aber sichtbar, damit die Ursache erkennbar ist.
        print(f"Fehler: {exc}", file=sys.stderr)
        sys.exit(1)
