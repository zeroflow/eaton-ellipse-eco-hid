#!/usr/bin/env bash
# Statischer Regressionstest fuer die Entkopplung von Erholungsstufe 3 und Stufe 4
# (Phase 1, Plan 01, Aufgabe 3). Prueft neun Aussagen gegen den Quelltext -- ohne
# Docker, ohne Geraet, in unter einer Sekunde.
#
# Hintergrund: Stufe 3 (Root-Port stromlos schalten) liegt hinter dem
# Compile-Zeit-Guard UPS_HID_ENABLE_PORT_POWER_CYCLE. Er stand zunaechst auf 0, weil
# VBUS auf der Zielhardware nicht abfaellt (Messung M1,
# docs/hid-robustheit/pruefung-v3-portpower.md), und steht seit Plan 260829-d71,
# Aufgabe 5b bewusst auf 1: die Stufe raeumt den USB-Stack des ESP32 auf. Stufe 4
# (App.safe_reboot()) hat einen eigenen Laufzeitschalter (stage4_auto_reboot) und
# eigene Ausloeser, unabhaengig von Stufe 3. Dieser Test nagelt die Trennung fest,
# damit sie kuenftig nicht wieder zusammenwaechst.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/ups_hid"

if [[ ! -d "$SRC" ]]; then
  echo "FAIL - Komponentenquellen fehlen: ${SRC}" >&2
  exit 1
fi

python3 - "$ROOT" "$SRC" <<'PY'
import re
import sys
import pathlib

root = pathlib.Path(sys.argv[1])
src = pathlib.Path(sys.argv[2])
failures = 0


def ok(msg):
    print(f"ok   - {msg}")


def fail(msg):
    global failures
    print(f"FAIL - {msg}")
    failures += 1


def strip_noise(text):
    """Kommentare und String-Literale durch Leerzeichen ersetzen, Zeilen erhalten.

    Dieselbe Idee wie in tests/static_init_no_logging_test.sh: Zeilennummern
    bleiben stabil, damit Fundstellen in den entrauschten Text zurueckverfolgt
    werden koennen, ohne dass ein Bezeichner in einem Kommentar oder String
    faelschlich als echte Fundstelle zaehlt.
    """
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == '/' and i + 1 < n and text[i + 1] == '/':
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i))
            i = j
        elif c == '/' and i + 1 < n and text[i + 1] == '*':
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append(''.join(ch if ch == '\n' else ' ' for ch in text[i:j]))
            i = j
        elif c in '"\'':
            q, j = c, i + 1
            while j < n and text[j] != q:
                j += 2 if text[j] == '\\' else 1
            j = min(j + 1, n)
            out.append(''.join(ch if ch == '\n' else ' ' for ch in text[i:j]))
            i = j
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def strip_yaml_comments(text):
    """Volle Kommentarzeilen (fuehrendes '#') durch Leerzeilen ersetzen.

    Nur ganze Kommentarzeilen -- ein '#' mitten in einem Wert ist in diesen
    YAMLs nicht in Gebrauch und wird bewusst nicht behandelt.
    """
    return '\n'.join(
        '' if re.match(r'^\s*#', line) else line for line in text.split('\n')
    )


def block_end(text, open_brace):
    """Index der zu open_brace gehoerenden schliessenden Klammer."""
    depth = 0
    for k in range(open_brace, len(text)):
        if text[k] == '{':
            depth += 1
        elif text[k] == '}':
            depth -= 1
            if depth == 0:
                return k
    return len(text)


DIRECTIVE = re.compile(r'^[ \t]*#[ \t]*(if|ifdef|ifndef|elif|else|endif)\b(.*)$')
TARGET = re.compile(r'\bUPS_HID_ENABLE_PORT_POWER_CYCLE\b')


def compute_protected_lines(stripped_text):
    """Je Zeile: liegt sie zwischen '#if UPS_HID_ENABLE_PORT_POWER_CYCLE' und dem
    zugehoerigen '#endif' (vor einem etwaigen '#else')?

    Verschachtelte #if/#ifdef/#ifndef anderer Bedingungen (z. B. die vielen
    #ifdef USE_SENSOR-Bloecke) werden mitgezaehlt, damit sie die Zielregion
    nicht vorzeitig schliessen -- sie oeffnen und schliessen nur ihren eigenen
    Stack-Frame ('other'), ohne protected_depth zu beruehren. Ein '#else'
    innerhalb der Zielregion beendet den Schutz fuer den restlichen Zweig.
    """
    lines = stripped_text.split('\n')
    stack = []
    protected_depth = 0
    protected = [False] * (len(lines) + 2)  # 1-indiziert, ein Puffer am Ende
    for idx, line in enumerate(lines, start=1):
        protected[idx] = protected_depth > 0
        m = DIRECTIVE.match(line)
        if not m:
            continue
        kind, rest = m.group(1), m.group(2)
        if kind == 'if':
            if TARGET.search(rest):
                stack.append('target')
                protected_depth += 1
            else:
                stack.append('other')
        elif kind in ('ifdef', 'ifndef'):
            stack.append('other')
        elif kind in ('else', 'elif'):
            if stack and stack[-1] == 'target':
                stack[-1] = 'target_else'
                protected_depth -= 1
        elif kind == 'endif':
            if stack:
                top = stack.pop()
                if top == 'target':
                    protected_depth -= 1
    return protected


def line_of(text, pos):
    return text.count('\n', 0, pos) + 1


def find_lines(pattern, text):
    return [line_of(text, m.start()) for m in re.finditer(pattern, text)]


# ---- Dateien laden ----
h_path = src / 'ups_hid.h'
cpp_path = src / 'ups_hid.cpp'
init_path = src / '__init__.py'
eaton_yaml_path = root / 'eaton-ellipse-eco.yaml'
nut_yaml_path = root / 'nut-ups-hid.yaml'

for p in (h_path, cpp_path, init_path, eaton_yaml_path, nut_yaml_path):
    if not p.exists():
        fail(f"Datei fehlt: {p}")

if failures:
    print(f"\n{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)

h_raw = h_path.read_text(encoding='utf-8', errors='replace')
cpp_raw = cpp_path.read_text(encoding='utf-8', errors='replace')
init_raw = init_path.read_text(encoding='utf-8', errors='replace')
eaton_yaml_raw = eaton_yaml_path.read_text(encoding='utf-8', errors='replace')
nut_yaml_raw = nut_yaml_path.read_text(encoding='utf-8', errors='replace')

h_text = strip_noise(h_raw)
cpp_text = strip_noise(cpp_raw)
init_noc = strip_yaml_comments(init_raw)  # '#' leitet auch in Python Kommentare ein
eaton_yaml_noc = strip_yaml_comments(eaton_yaml_raw)
nut_yaml_noc = strip_yaml_comments(nut_yaml_raw)

h_protected = compute_protected_lines(h_text)
cpp_protected = compute_protected_lines(cpp_text)

# ---- Pruefung 1: Guard existiert und steht auf an (Plan 260829-d71, 5b) ----
if re.search(r'#\s*ifndef\s+UPS_HID_ENABLE_PORT_POWER_CYCLE', h_text) and \
   re.search(r'#\s*define\s+UPS_HID_ENABLE_PORT_POWER_CYCLE\s+1\b', h_text):
    ok("Guard UPS_HID_ENABLE_PORT_POWER_CYCLE existiert in ups_hid.h und steht auf 1")
else:
    fail("Guard UPS_HID_ENABLE_PORT_POWER_CYCLE fehlt in ups_hid.h oder steht nicht auf 1")

# ---- Pruefung 2: nicht scharf schaltbar ueber Config ----
# "als Konfigurationsschluessel" heisst: als CONF_*-Bezeichner/Schema-Eintrag in
# __init__.py, bzw. als YAML-Mapping-Key (kein blosser Erwaehnung in einem
# Begruendungskommentar -- der ist erlaubt und in eaton-ellipse-eco.yaml auch
# vorhanden). Volle Kommentarzeilen sind deshalb bereits herausgefiltert
# (strip_yaml_comments/init_noc).
init_bad = 'UPS_HID_ENABLE_PORT_POWER_CYCLE' in init_noc or \
    re.search(r'\bport_power\b', init_noc, re.IGNORECASE) is not None
yaml_key = re.compile(r'^\s*[\'"]?(UPS_HID_ENABLE_PORT_POWER_CYCLE|port_power\w*)[\'"]?\s*:', re.M)
eaton_bad = yaml_key.search(eaton_yaml_noc) is not None
nut_bad = yaml_key.search(nut_yaml_noc) is not None
if not init_bad and not eaton_bad and not nut_bad:
    ok("__init__.py und die Projekt-YAMLs bieten UPS_HID_ENABLE_PORT_POWER_CYCLE/port_power "
       "nicht als Konfigurationsschluessel an (RECOV-03)")
else:
    fail("UPS_HID_ENABLE_PORT_POWER_CYCLE oder port_power ist als Konfigurationsschluessel erreichbar")

# ---- Pruefung 3: maybe_start_port_power_cycle()/poll_port_power_cycle() vollstaendig geschuetzt ----
p3_lines = find_lines(r'\bmaybe_start_port_power_cycle\b', cpp_text) + \
    find_lines(r'\bpoll_port_power_cycle\b', cpp_text)
if p3_lines and all(cpp_protected[ln] for ln in p3_lines):
    ok("maybe_start_port_power_cycle()/poll_port_power_cycle() liegen vollstaendig in der "
       "geschuetzten Region")
else:
    ungeschuetzt = [ln for ln in p3_lines if not cpp_protected[ln]]
    fail("maybe_start_port_power_cycle()/poll_port_power_cycle() haben ungeschuetzte "
         f"Fundstellen in ups_hid.cpp: Zeilen {ungeschuetzt}" if ungeschuetzt else
         "maybe_start_port_power_cycle()/poll_port_power_cycle() nicht gefunden")

# ---- Pruefung 4: stage3_reboot_request() -- Definition geschuetzt, #else-Rumpf liefert nullptr ----
# Die Definition (qualifizierter Name UpsHidComponent::stage3_reboot_request) liegt hinter
# dem Guard. Der Aufruf in maybe_start_reboot() ist bewusst NICHT geschuetzt -- er soll in
# beiden Guard-Zustaenden uebersetzen, das leistet gerade der #else-Rumpf in ups_hid.h
# (siehe must_haves-Wahrheit "vollstaendig hinter dem Guard definiert ... liefert ohne
# Guard nullptr", 01-01-PLAN.md).
def_lines = find_lines(r'UpsHidComponent::stage3_reboot_request', cpp_text)
def_protected = bool(def_lines) and all(cpp_protected[ln] for ln in def_lines)

has_if_decl = re.search(
    r'#\s*if\s+UPS_HID_ENABLE_PORT_POWER_CYCLE.*?const\s+char\s*\*\s*stage3_reboot_request\s*\(\s*\)\s*const\s*;',
    h_text, re.S) is not None
has_else_body = re.search(
    r'#\s*else.*?const\s+char\s*\*\s*stage3_reboot_request\s*\(\s*\)\s*const\s*\{\s*return\s+nullptr\s*;\s*\}',
    h_text, re.S) is not None

if def_protected and has_if_decl and has_else_body:
    ok("stage3_reboot_request(): Definition in ups_hid.cpp geschuetzt, ups_hid.h liefert "
       "im #else-Zweig ungeschuetzt nullptr")
else:
    fail("stage3_reboot_request(): Definition nicht geschuetzt oder #else-Rumpf in ups_hid.h "
         "fehlt/liefert nicht nullptr")

# ---- Pruefung 5: frueherer gemeinsamer Schalter-Bezeichner verschwunden ----
if 'usb_recovery_' not in cpp_text and 'usb_recovery_' not in h_text:
    ok("Bezeichner usb_recovery_ kommt in ups_hid.cpp und ups_hid.h nicht mehr vor")
else:
    fail("Bezeichner usb_recovery_ kommt noch in ups_hid.cpp oder ups_hid.h vor")

# ---- Pruefung 6: die drei frueheren stufe-3-gebundenen Ausloeser verschwunden ----
alte_ausloeser = ('by_stage3', 'by_stuck', 'by_stage3_done')
reste = [name for name in alte_ausloeser if name in cpp_text]
if not reste:
    ok("Fruehere stufe-3-gebundene Ausloeser (by_stage3, by_stuck, by_stage3_done) kommen "
       "in ups_hid.cpp nicht mehr vor")
else:
    fail(f"Fruehere Ausloeser-Bezeichner noch vorhanden: {reste}")

# ---- Pruefung 7: Rumpf von maybe_start_reboot() enthaelt die neuen Ausloeser und Sperren ----
sig = re.search(r'void\s+UpsHidComponent::maybe_start_reboot\s*\(\s*\)\s*\{', cpp_text)
if sig:
    open_brace = sig.end() - 1
    close_brace = block_end(cpp_text, open_brace)
    body = cpp_text[open_brace:close_brace + 1]
    required = ('stage4_auto_reboot_', 'by_stage2_exhausted', 'by_age',
                'is_low_battery()', 'reboot_budget_allows')
    missing = [name for name in required if name not in body]
    if not missing:
        ok("maybe_start_reboot() enthaelt stage4_auto_reboot_, by_stage2_exhausted, by_age, "
           "is_low_battery() und reboot_budget_allows")
    else:
        fail(f"maybe_start_reboot() fehlt: {missing}")
else:
    fail("maybe_start_reboot() nicht gefunden")

# ---- Pruefung 8: eaton-ellipse-eco.yaml -- kein usb_recovery:, genau ein stage4_auto_reboot: ----
usb_recovery_keys = len(re.findall(r'^\s*usb_recovery\s*:', eaton_yaml_noc, re.M))
stage4_keys = len(re.findall(r'^\s*stage4_auto_reboot\s*:', eaton_yaml_noc, re.M))
if usb_recovery_keys == 0 and stage4_keys == 1:
    ok("eaton-ellipse-eco.yaml hat keinen Schluessel usb_recovery: und genau einen "
       "Schluessel stage4_auto_reboot:")
else:
    fail(f"eaton-ellipse-eco.yaml: usb_recovery:-Schluessel={usb_recovery_keys} "
         f"(erwartet 0), stage4_auto_reboot:-Schluessel={stage4_keys} (erwartet 1)")

# ---- Pruefung 9: __init__.py definiert CONF_STAGE4_AUTO_REBOOT mit default=False ----
has_conf = re.search(r'CONF_STAGE4_AUTO_REBOOT\s*=\s*["\']stage4_auto_reboot["\']', init_raw) is not None
has_schema_default = re.search(
    r'cv\.Optional\s*\(\s*CONF_STAGE4_AUTO_REBOOT\s*,\s*default\s*=\s*False\s*\)', init_raw) is not None
if has_conf and has_schema_default:
    ok("__init__.py definiert CONF_STAGE4_AUTO_REBOOT und fuehrt ihn im CONFIG_SCHEMA mit "
       "default=False")
else:
    fail("__init__.py: CONF_STAGE4_AUTO_REBOOT fehlt oder CONFIG_SCHEMA setzt kein "
         "default=False")

print()
if failures:
    print(f"{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("Alle Pruefungen bestanden.")
PY
