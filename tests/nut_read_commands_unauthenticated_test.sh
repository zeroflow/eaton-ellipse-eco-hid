#!/usr/bin/env bash
# Lesende NUT-Kommandos duerfen nicht hinter der Anmeldung liegen.
#
# Hintergrund: upsd verlangt fuer LIST und GET keine Anmeldung -- upsc kommt
# ganz ohne Zugangsdaten aus, upsd.users regelt nur SET, INSTCMD, FSD und die
# upsmon-Rolle. Solange process_command() alle Datenkommandos hinter
# !client.is_authenticated() sperrte, beantwortete der Server pfSenses
# anonyme Statusabfrage mit ERR ACCESS-DENIED.
#
# Geprueft wird die Reihenfolge in der else-if-Kette von process_command():
# die lesenden Handler muessen vor der Anmeldepruefung stehen, die
# schreibenden dahinter.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/nut_server/nut_server.cpp"

if [[ ! -f "$SRC" ]]; then
  echo "FAIL - Quelle fehlt: ${SRC}"
  exit 1
fi

python3 - "$SRC" <<'PY'
import re, sys, pathlib

text = pathlib.Path(sys.argv[1]).read_text()

m = re.search(r'^void NutServerComponent::process_command\s*\([^)]*\)\s*\{', text, re.M)
if not m:
    print("FAIL - process_command() nicht gefunden")
    sys.exit(1)

depth, end = 0, None
for i in range(m.end() - 1, len(text)):
    if text[i] == '{':
        depth += 1
    elif text[i] == '}':
        depth -= 1
        if depth == 0:
            end = i + 1
            break
body = text[m.start():end]

gates = [g.start() for g in re.finditer(r'!\s*client\.is_authenticated\s*\(\s*\)', body)]
if not gates:
    print("FAIL - keine Anmeldepruefung in process_command()")
    sys.exit(1)
gate = min(gates)

# Lesende Handler: muessen vor der ersten Anmeldepruefung erreichbar sein.
READ = [
    'handle_list_ups', 'handle_list_var', 'handle_list_cmd', 'handle_list_clients',
    'handle_list_rwvar', 'handle_list_enum', 'handle_list_range',
    'handle_get_var', 'handle_legacy_list_vars',
]
# Schreibende Handler: muessen hinter der Anmeldepruefung liegen.
WRITE = ['handle_set_var', 'handle_instcmd', 'handle_fsd']

failures = 0
for name in READ:
    pos = body.find(name + '(')
    if pos < 0:
        print(f"FAIL - {name}() wird in process_command() nicht aufgerufen")
        failures += 1
    elif pos > gate:
        print(f"FAIL - {name}() liegt hinter der Anmeldepruefung")
        failures += 1
    else:
        print(f"ok   - {name}() ohne Anmeldung erreichbar")

for name in WRITE:
    pos = body.find(name + '(')
    if pos < 0:
        print(f"FAIL - {name}() wird in process_command() nicht aufgerufen")
        failures += 1
    elif pos < gate:
        print(f"FAIL - {name}() liegt vor der Anmeldepruefung")
        failures += 1
    else:
        print(f"ok   - {name}() nur angemeldet erreichbar")

print()
if failures:
    print(f"{failures} Kommando(s) auf der falschen Seite der Anmeldung.")
else:
    print("Lesen ohne Anmeldung, Schreiben nur angemeldet.")
sys.exit(1 if failures else 0)
PY
