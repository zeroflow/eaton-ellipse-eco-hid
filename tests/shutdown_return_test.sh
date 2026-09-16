#!/usr/bin/env bash
# Statischer Regressionstest fuer shutdown.return / Cancel / die ESP-lokalen
# Delay-Numbers (Phase 6, Plan 06-02). Prueft Pruefungen (a)-(f) gegen den
# Quelltext -- ohne Docker, ohne Geraet, in unter einer Sekunde. Geruest wie
# tests/recovery_entkopplung_test.sh. Wird in Aufgabe 2 (g-l) und Aufgabe 3
# (m-o) desselben Plans erweitert.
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
    """Kommentare und String-Literale durch Leerzeichen ersetzen, Zeilen erhalten."""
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


def func_body(text, signature_pattern):
    """Rumpf einer Funktion ab ihrer Signatur, per Klammerzaehlung ausgeschnitten.

    signature_pattern muss bis zur oeffnenden geschweiften Klammer passen (die
    Klammer selbst eingeschlossen als letztes Zeichen des Matches).
    """
    m = re.search(signature_pattern, text)
    if not m:
        return None
    open_brace = m.end() - 1
    close_brace = block_end(text, open_brace)
    return text[open_brace:close_brace + 1]


# ---- Dateien laden ----
shutdown_return_h = src / 'shutdown_return.h'
ups_hid_cpp = src / 'ups_hid.cpp'
button_py = src / 'button.py'
control_button_cpp = src / 'control_button.cpp'
eaton_yaml_path = root / 'eaton-ellipse-eco.yaml'

required_now = [shutdown_return_h, ups_hid_cpp, button_py, control_button_cpp, eaton_yaml_path]
for p in required_now:
    if not p.exists():
        fail(f"Datei fehlt: {p}")

if failures:
    print(f"\n{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)


def read(path):
    return path.read_text(encoding='utf-8', errors='replace')


shutdown_return_h_raw = read(shutdown_return_h)
ups_hid_cpp_raw = read(ups_hid_cpp)
button_py_raw = read(button_py)
control_button_cpp_raw = read(control_button_cpp)
eaton_yaml_raw = read(eaton_yaml_path)

shutdown_return_h_text = strip_noise(shutdown_return_h_raw)
ups_hid_cpp_text = strip_noise(ups_hid_cpp_raw)
control_button_cpp_text = strip_noise(control_button_cpp_raw)
eaton_yaml_noc = strip_yaml_comments(eaton_yaml_raw)

LOG_CALL = re.compile(r'\bESP_LOG[A-Z]*\s*\(')

# ---- Pruefung (a): shutdown_return.h ohne Logaufruf ----
log_hits = list(LOG_CALL.finditer(shutdown_return_h_text))
if not log_hits:
    ok("shutdown_return.h existiert und enthaelt ausserhalb von Kommentaren keinen ESP_LOG*-Aufruf")
else:
    fail(f"shutdown_return.h enthaelt {len(log_hits)} ESP_LOG*-Aufruf(e)")

# ---- Pruefung (b): Reihenfolge in UpsHidComponent::shutdown_return() ----
body_b = func_body(ups_hid_cpp_text,
                    r'bool\s+UpsHidComponent::shutdown_return\s*\([^)]*\)\s*\{')
if body_b is not None:
    pos_start = body_b.find('set_start_delay(werte.wert_0x0a)')
    pos_shutdown = body_b.find('set_shutdown_delay(werte.wert_0x09)')
    if pos_start != -1 and pos_shutdown != -1 and pos_start < pos_shutdown:
        ok("UpsHidComponent::shutdown_return(): set_start_delay(werte.wert_0x0a) steht vor "
           "set_shutdown_delay(werte.wert_0x09) (R1)")
    else:
        fail("UpsHidComponent::shutdown_return(): Reihenfolge set_start_delay/set_shutdown_delay "
             "nicht wie gefordert")
else:
    fail("UpsHidComponent::shutdown_return() nicht gefunden in ups_hid.cpp")

# ---- Pruefung (c): button.py CONF_POWER_ACTION und validate_button_config ----
has_conf_power_action = re.search(r'CONF_POWER_ACTION\s*=\s*["\']power_action["\']', button_py_raw) is not None
m = re.search(r'def\s+validate_button_config\s*\(.*', button_py_raw, re.S)
validate_text = m.group(0) if m else ''
names_all_three = all(name in validate_text for name in
                       ('beeper_action', 'test_action', 'power_action'))
if has_conf_power_action and names_all_three:
    ok("button.py definiert CONF_POWER_ACTION = \"power_action\" und validate_button_config "
       "nennt beeper_action/test_action/power_action")
else:
    fail("button.py: CONF_POWER_ACTION fehlt oder validate_button_config nennt nicht alle drei "
         "Schluessel")

# ---- Pruefung (d): control_button.cpp ruft shutdown_return(MANUELL) ----
if 'parent_->shutdown_return(ShutdownReturnAusloeser::MANUELL)' in control_button_cpp_text:
    ok("control_button.cpp enthaelt parent_->shutdown_return(ShutdownReturnAusloeser::MANUELL)")
else:
    fail("control_button.cpp enthaelt nicht parent_->shutdown_return(ShutdownReturnAusloeser::MANUELL)")

# ---- Pruefung (e): YAML-Button-Eintrag und unveraenderter Restart-Button ----
has_power_action_entry = re.search(
    r'power_action:\s*shutdown_return.*?entity_category:\s*config',
    eaton_yaml_noc, re.S) is not None
has_restart = re.search(r'platform:\s*restart\s*\n\s*name:\s*"Restart"', eaton_yaml_raw) is not None
if has_power_action_entry and has_restart:
    ok("eaton-ellipse-eco.yaml hat einen Button-Eintrag power_action: shutdown_return mit "
       "entity_category: config, und platform: restart / name: \"Restart\" ist unveraendert vorhanden")
else:
    fail(f"eaton-ellipse-eco.yaml: power_action-Eintrag gefunden={has_power_action_entry}, "
         f"Restart-Button unveraendert={has_restart}")

# ---- Pruefung (f): UpsHidComponent::setup() ohne set_shutdown_delay/set_start_delay ----
body_f = func_body(ups_hid_cpp_text, r'void\s+UpsHidComponent::setup\s*\(\s*\)\s*\{')
if body_f is not None and 'set_shutdown_delay' not in body_f and 'set_start_delay' not in body_f:
    ok("UpsHidComponent::setup() ruft weder set_shutdown_delay noch set_start_delay (R4)")
else:
    fail("UpsHidComponent::setup() ruft set_shutdown_delay und/oder set_start_delay, oder wurde "
         "nicht gefunden")

print()
if failures:
    print(f"{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("Alle Pruefungen bestanden.")
PY
