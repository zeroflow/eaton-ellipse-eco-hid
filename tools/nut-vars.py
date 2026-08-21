#!/usr/bin/env python3
"""Liest NUT-Variablen ohne installiertes upsc-Werkzeug aus.

Verbindet direkt per TCP zum NUT-Server, meldet sich mit Zugangsdaten aus
secrets.yaml an und fragt LIST VAR <ups> ab. Nur Standardbibliothek.

Aufruf:
    python3 tools/nut-vars.py [--host HOST] [--port PORT] [--ups NAME]
"""

import argparse
import re
import socket
import sys
from pathlib import Path

DEFAULT_HOST = "192.168.4.187"
DEFAULT_PORT = 3493
DEFAULT_UPS = "eaton"
SECRETS_PATH = Path(__file__).resolve().parent.parent / "secrets.yaml"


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


def main():
    parser = argparse.ArgumentParser(description="NUT-Variablen ohne upsc auslesen")
    parser.add_argument("--host", default=DEFAULT_HOST, help=f"NUT-Server-Host (Default: {DEFAULT_HOST})")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT, help=f"NUT-Server-Port (Default: {DEFAULT_PORT})")
    parser.add_argument("--ups", default=DEFAULT_UPS, help=f"UPS-Name (Default: {DEFAULT_UPS})")
    args = parser.parse_args()

    username, password = read_credentials()

    sock = socket.create_connection((args.host, args.port), timeout=10)
    try:
        sock_file = sock.makefile("rw", encoding="ascii", newline="\n")
        try:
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
    sys.exit(main())
