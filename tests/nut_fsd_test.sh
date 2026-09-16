#!/usr/bin/env bash
# Statischer Regressionstest fuer die NUT-Kopplung des Power-Cycles (Phase 6,
# Plan 06-03, Aufgabe 3): FSD aus dem USV-Readback, ups.timer.*/ups.delay.*
# aus shutdown_return.h, und dass kein NUT-Kommando einen Schreibzugriff auf
# 0x09/0x0A ausloesen kann (T-06-31). Geruest wie
# tests/nut_read_commands_unauthenticated_test.sh -- Funktionsrumpf-Ausschnitt
# per Klammerzaehlung, Kommentare entfernt, ohne Docker, ohne Geraet.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/nut_server/nut_server.cpp"

if [[ ! -f "$SRC" ]]; then
  echo "FAIL - Quelle fehlt: ${SRC}"
  exit 1
fi

python3 - "$SRC" <<'PY'
import re
import sys
import pathlib

src = pathlib.Path(sys.argv[1])
raw = src.read_text(encoding='utf-8', errors='replace')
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


def block_end(text, open_brace):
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
    m = re.search(signature_pattern, text)
    if not m:
        return None
    open_brace = m.end() - 1
    close_brace = block_end(text, open_brace)
    return text[open_brace:close_brace + 1]


text_noc = strip_noise(raw)

# ---- Pruefung (1): get_ups_status() nutzt shutdown_return_countdown_running() und "FSD" ----
body1_raw = func_body(raw, r'std::string\s+NutServerComponent::get_ups_status\s*\(\s*\)\s*const\s*\{')
if body1_raw is not None:
    has_call = 'shutdown_return_countdown_running()' in body1_raw
    has_fsd_literal = '"FSD' in body1_raw
    if has_call and has_fsd_literal:
        ok('get_ups_status() enthaelt shutdown_return_countdown_running() und das Literal "FSD')
    else:
        fail(f"get_ups_status(): shutdown_return_countdown_running()={has_call}, \"FSD-Literal={has_fsd_literal}")
else:
    fail("NutServerComponent::get_ups_status() nicht gefunden")

# ---- Pruefung (2): handle_fsd() ruft kein ups_hid_-> auf ----
body2 = func_body(text_noc, r'void\s+NutServerComponent::handle_fsd\s*\([^)]*\)\s*\{')
if body2 is not None:
    if 'ups_hid_->' not in body2:
        ok("handle_fsd() enthaelt kein ups_hid_-> (wirkungslos, nur Quittung, T-06-31)")
    else:
        fail("handle_fsd() ruft ups_hid_-> auf -- ein Client-FSD duerfte keine Wirkung haben")
else:
    fail("NutServerComponent::handle_fsd() nicht gefunden")

# ---- Pruefung (3): execute_command()/get_available_commands() ohne neue Schreibpfade ----
forbidden = ['shutdown.return', 'shutdown.stayoff', 'shutdown.stop', 'load.off', 'load.on',
             'shutdown_return', 'set_shutdown_delay', 'set_start_delay']
body3a = func_body(raw, r'bool\s+NutServerComponent::execute_command\s*\([^)]*\)\s*\{')
body3b = func_body(raw, r'std::vector<std::string>\s+NutServerComponent::get_available_commands\s*\(\s*\)\s*\{')
if body3a is not None and body3b is not None:
    hits = [s for s in forbidden if s in body3a or s in body3b]
    if not hits:
        ok("execute_command()/get_available_commands() fuehren keine der verbotenen Zeichenketten "
           "(shutdown.return/shutdown.stayoff/shutdown.stop/load.off/load.on/shutdown_return/"
           "set_shutdown_delay/set_start_delay)")
    else:
        fail(f"execute_command()/get_available_commands() enthalten verbotene Zeichenketten: {hits}")
else:
    fail("NutServerComponent::execute_command() oder ::get_available_commands() nicht gefunden")

# ---- Pruefung (4): Whitelist in handle_list_var() fuehrt ups.timer.shutdown/ups.timer.start ----
body4 = func_body(raw, r'void\s+NutServerComponent::handle_list_var\s*\([^)]*\)\s*\{')
if body4 is not None:
    has_timer_shutdown = '"ups.timer.shutdown"' in body4
    has_timer_start = '"ups.timer.start"' in body4
    if has_timer_shutdown and has_timer_start:
        ok('handle_list_var()-Whitelist fuehrt "ups.timer.shutdown" und "ups.timer.start"')
    else:
        fail(f"handle_list_var()-Whitelist: ups.timer.shutdown={has_timer_shutdown}, "
             f"ups.timer.start={has_timer_start}")
else:
    fail("NutServerComponent::handle_list_var() nicht gefunden")

# ---- Pruefung (5): get_ups_var() behandelt ups.timer.shutdown und ruft get_shutdown_return_werte() ----
body5_raw = func_body(raw, r'std::string\s+NutServerComponent::get_ups_var\s*\([^)]*\)\s*\{')
if body5_raw is not None:
    has_timer_var = '"ups.timer.shutdown"' in body5_raw
    has_werte_call = 'get_shutdown_return_werte()' in body5_raw
    if has_timer_var and has_werte_call:
        ok('get_ups_var() behandelt "ups.timer.shutdown" und ruft get_shutdown_return_werte()')
    else:
        fail(f"get_ups_var(): ups.timer.shutdown behandelt={has_timer_var}, "
             f"get_shutdown_return_werte() aufgerufen={has_werte_call}")
else:
    fail("NutServerComponent::get_ups_var() nicht gefunden")

# ---- Pruefung (6): die gesamte Datei ruft ausserhalb von Kommentaren nirgends set_shutdown_delay(/set_start_delay( ----
has_set_shutdown = 'set_shutdown_delay(' in text_noc
has_set_start = 'set_start_delay(' in text_noc
if not has_set_shutdown and not has_set_start:
    ok("nut_server.cpp ruft ausserhalb von Kommentaren kein set_shutdown_delay(/set_start_delay( auf "
       "(kein NUT-Client-Schreibpfad, T-06-31)")
else:
    fail(f"nut_server.cpp ruft set_shutdown_delay(={has_set_shutdown} oder set_start_delay(={has_set_start} auf")

print()
if failures:
    print(f"{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("Alle Pruefungen bestanden.")
PY
