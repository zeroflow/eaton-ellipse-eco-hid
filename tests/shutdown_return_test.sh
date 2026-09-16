#!/usr/bin/env bash
# Statischer Regressionstest fuer shutdown.return / Cancel / die ESP-lokalen
# Delay-Numbers (Phase 6, Plan 06-02). Prueft Pruefungen (a)-(o) gegen den
# Quelltext -- ohne Docker, ohne Geraet, in unter einer Sekunde. Geruest wie
# tests/recovery_entkopplung_test.sh.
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
data_config_h = src / 'data_config.h'
protocol_eaton_h = src / 'protocol_eaton.h'
control_number_cpp = src / 'control_number.cpp'
number_py = src / 'number.py'
eaton_yaml_path = root / 'eaton-ellipse-eco.yaml'

required_now = [shutdown_return_h, ups_hid_cpp, button_py, control_button_cpp,
                data_config_h, protocol_eaton_h, control_number_cpp, number_py,
                eaton_yaml_path]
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
data_config_h_raw = read(data_config_h)
protocol_eaton_h_raw = read(protocol_eaton_h)
control_number_cpp_raw = read(control_number_cpp)
number_py_raw = read(number_py)
eaton_yaml_raw = read(eaton_yaml_path)

shutdown_return_h_text = strip_noise(shutdown_return_h_raw)
ups_hid_cpp_text = strip_noise(ups_hid_cpp_raw)
control_button_cpp_text = strip_noise(control_button_cpp_raw)
data_config_h_text = strip_noise(data_config_h_raw)
control_number_cpp_text = strip_noise(control_number_cpp_raw)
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

# ---- Pruefung (g): alte Eaton-Vorgabekonstanten vollstaendig entfernt ----
alle_texte = ''
for glob_path in sorted(src.glob('*.h')) + sorted(src.glob('*.cpp')):
    alle_texte += strip_noise(read(glob_path))
protocol_eaton_cpp_path = src / 'protocol_eaton.cpp'
protocol_eaton_cpp_text = strip_noise(read(protocol_eaton_cpp_path)) if protocol_eaton_cpp_path.exists() else ''
if 'EATON_SHUTDOWN_DELAY_SEC' not in alle_texte and 'EATON_STARTUP_DELAY_SEC' not in alle_texte:
    beide_setzen_valid = ('delay_shutdown_valid = true' in protocol_eaton_cpp_text and
                           'delay_start_valid = true' in protocol_eaton_cpp_text)
    if beide_setzen_valid:
        ok("EATON_SHUTDOWN_DELAY_SEC/EATON_STARTUP_DELAY_SEC kommen kommentarbereinigt in keiner "
           ".h/.cpp von components/ups_hid/ mehr vor, beide Parser setzen delay_shutdown_valid/"
           "delay_start_valid = true")
    else:
        fail("protocol_eaton.cpp: parse_delay_shutdown_report()/parse_delay_start_report() setzen "
             "nicht beide delay_*_valid = true")
else:
    fail("EATON_SHUTDOWN_DELAY_SEC oder EATON_STARTUP_DELAY_SEC kommen noch vor")

# ---- Pruefung (h): shutdown_return() enthaelt Sperren vor set_start_delay( ----
if body_b is not None:
    idx_start_call = body_b.find('set_start_delay(')
    required_h = ('ups_data_fresh()', 'delay_shutdown_valid', 'shutdown_return_supported()')
    if idx_start_call != -1 and all(
            (body_b.find(name) != -1 and body_b.find(name) < idx_start_call) for name in required_h):
        ok("UpsHidComponent::shutdown_return() prueft ups_data_fresh(), delay_shutdown_valid und "
           "shutdown_return_supported() vor set_start_delay(")
    else:
        fail("UpsHidComponent::shutdown_return() prueft nicht alle Sperren (ups_data_fresh/"
             "delay_shutdown_valid/shutdown_return_supported) vor set_start_delay(")
else:
    fail("UpsHidComponent::shutdown_return() nicht gefunden -- Pruefung (h) nicht auswertbar")

# ---- Pruefung (i): shutdown_return_cancel() Reihenfolge und Sperre ----
body_i = func_body(ups_hid_cpp_text,
                    r'bool\s+UpsHidComponent::shutdown_return_cancel\s*\([^)]*\)\s*\{')
if body_i is not None:
    pos_shutdown_cancel = body_i.find('set_shutdown_delay(shutdown_return_vorgaben::KEIN_COUNTDOWN)')
    pos_start_cancel = body_i.find('set_start_delay(shutdown_return_vorgaben::KEIN_COUNTDOWN)')
    has_output_check = 'output_voltage_valid()' in body_i
    if (pos_shutdown_cancel != -1 and pos_start_cancel != -1
            and pos_shutdown_cancel < pos_start_cancel and has_output_check):
        ok("UpsHidComponent::shutdown_return_cancel(): 0x09 vor 0x0A auf KEIN_COUNTDOWN, prueft "
           "output_voltage_valid() (P-07)")
    else:
        fail("UpsHidComponent::shutdown_return_cancel(): Reihenfolge/Pruefung nicht wie gefordert")
else:
    fail("UpsHidComponent::shutdown_return_cancel() nicht gefunden in ups_hid.cpp")

# ---- Pruefung (j): button.py POWER_ACTIONS fuehrt "cancel" ----
power_actions_block = re.search(r'POWER_ACTIONS\s*=\s*\{(.*?)\}', button_py_raw, re.S)
if power_actions_block and '"cancel"' in power_actions_block.group(1):
    ok('button.py fuehrt "cancel" in POWER_ACTIONS')
else:
    fail('button.py fuehrt "cancel" nicht in POWER_ACTIONS')

# ---- Pruefung (k): YAML-Eintrag power_action: cancel mit entity_category: config ----
has_cancel_entry = re.search(
    r'power_action:\s*cancel.*?entity_category:\s*config', eaton_yaml_noc, re.S) is not None
if has_cancel_entry:
    ok("eaton-ellipse-eco.yaml hat einen Button-Eintrag power_action: cancel mit "
       "entity_category: config")
else:
    fail("eaton-ellipse-eco.yaml: kein Button-Eintrag power_action: cancel mit "
         "entity_category: config gefunden")

# ---- Pruefung (l): klassifiziere_sensor() ohne UPS_DELAY_SHUTDOWN/START in IDENTITAET ----
m_klass = re.search(r'klassifiziere_sensor\s*\([^)]*\)\s*\{', ups_hid_cpp_text)
if m_klass:
    body_klass = ups_hid_cpp_text[m_klass.end() - 1:block_end(ups_hid_cpp_text, m_klass.end() - 1) + 1]
    if 'UPS_DELAY_SHUTDOWN' not in body_klass and 'UPS_DELAY_START' not in body_klass:
        ok("klassifiziere_sensor(): UPS_DELAY_SHUTDOWN/UPS_DELAY_START nicht mehr in Gruppe "
           "IDENTITAET (kommen im ganzen Funktionsrumpf nicht mehr vor)")
    else:
        fail("klassifiziere_sensor(): UPS_DELAY_SHUTDOWN/UPS_DELAY_START noch im Funktionsrumpf "
             "vorhanden")
else:
    fail("klassifiziere_sensor() nicht gefunden in ups_hid.cpp")

# ---- Pruefung (m): control_number.cpp ohne set_*_delay(, aber mit NVS-Sollwerten ----
forbidden_calls = ('set_shutdown_delay(', 'set_start_delay(', 'set_reboot_delay(')
found_forbidden = [c for c in forbidden_calls if c in control_number_cpp_text]
has_pref = 'make_entity_preference<float>' in control_number_cpp_text
has_setpoint = 'set_shutdown_delay_setpoint' in control_number_cpp_text
if not found_forbidden and has_pref and has_setpoint:
    ok("control_number.cpp ruft kein set_shutdown_delay/set_start_delay/set_reboot_delay mehr "
       "auf, nutzt make_entity_preference<float> und set_shutdown_delay_setpoint")
else:
    fail(f"control_number.cpp: verbotene Aufrufe={found_forbidden}, "
         f"make_entity_preference<float> vorhanden={has_pref}, "
         f"set_shutdown_delay_setpoint vorhanden={has_setpoint}")

# ---- Pruefung (n): update_sensors() ohne update_value(ups_data_.config.delay_ ----
body_n = func_body(ups_hid_cpp_text, r'void\s+UpsHidComponent::update_sensors\s*\(\s*\)\s*\{')
if body_n is not None and 'update_value(ups_data_.config.delay_' not in body_n:
    ok("UpsHidComponent::update_sensors() enthaelt kein update_value(ups_data_.config.delay_ mehr")
else:
    fail("UpsHidComponent::update_sensors() enthaelt noch update_value(ups_data_.config.delay_, "
         "oder die Methode wurde nicht gefunden")

# ---- Pruefung (o): number.py CONF_RESTORE_VALUE und initial_value: 60 ----
has_restore_value = 'CONF_RESTORE_VALUE' in number_py_raw
has_initial_60 = re.search(r'"initial_value"\s*:\s*60\b', number_py_raw) is not None
if has_restore_value and has_initial_60:
    ok('number.py enthaelt CONF_RESTORE_VALUE und "initial_value": 60')
else:
    fail('number.py: CONF_RESTORE_VALUE oder "initial_value": 60 fehlt')

# ---- Dateien fuer (p)-(r): shutdown_return-Automatik (06-03, Aufgabe 1) ----
init_py = src / '__init__.py'
eaton_yaml_raw2 = eaton_yaml_raw  # bereits oben gelesen
if not init_py.exists():
    fail(f"Datei fehlt: {init_py}")
    print(f"\n{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
init_py_raw = read(init_py)

# ---- Pruefung (p): evaluate_shutdown_return_trigger_() nach read_ups_data() in update() ----
body_p = func_body(ups_hid_cpp_text, r'void\s+UpsHidComponent::update\s*\(\s*\)\s*\{')
if body_p is not None:
    pos_read = body_p.find('read_ups_data()')
    pos_eval = body_p.find('evaluate_shutdown_return_trigger_()')
    if pos_read != -1 and pos_eval != -1 and pos_read < pos_eval:
        ok("UpsHidComponent::update(): evaluate_shutdown_return_trigger_() steht nach read_ups_data()")
    else:
        fail("UpsHidComponent::update(): evaluate_shutdown_return_trigger_() fehlt oder steht nicht nach "
             "read_ups_data()")
else:
    fail("UpsHidComponent::update() nicht gefunden in ups_hid.cpp")

# ---- Pruefung (q): evaluate_shutdown_return_trigger_() nutzt defer()/LoopBudget/melde_ergebnis, kein NVS ----
# Raw-Text (nicht kommentar-/literalbereinigt): defer("shutdown_return" ist ein
# String-Literal und wuerde von strip_noise() unkenntlich gemacht.
body_q = func_body(ups_hid_cpp_raw, r'void\s+UpsHidComponent::evaluate_shutdown_return_trigger_\s*\(\s*\)\s*\{')
if body_q is not None:
    has_defer = 'defer("shutdown_return"' in body_q
    has_budget = 'LoopBudget::Art::EINZELAKTION' in body_q
    has_melde = 'melde_ergebnis' in body_q
    has_pref = 'pref' in body_q
    has_save = 'save(' in body_q
    if has_defer and has_budget and has_melde and not has_pref and not has_save:
        ok('evaluate_shutdown_return_trigger_() enthaelt defer("shutdown_return", '
           'LoopBudget::Art::EINZELAKTION und melde_ergebnis, aber weder "pref" noch "save(" (kein '
           'NVS-Merker, P-08)')
    else:
        fail(f"evaluate_shutdown_return_trigger_(): defer={has_defer}, budget={has_budget}, "
             f"melde_ergebnis={has_melde}, pref={has_pref}, save(={has_save}")
else:
    fail("UpsHidComponent::evaluate_shutdown_return_trigger_() nicht gefunden in ups_hid.cpp")

# ---- Pruefung (r): __init__.py CONF_AUTO_TRIGGER default=False, YAML auto_trigger: true ----
has_conf_auto_trigger = re.search(r'CONF_AUTO_TRIGGER\s*,\s*default\s*=\s*False\s*\)', init_py_raw) is not None
has_yaml_auto_trigger = re.search(r'shutdown_return:\s*\n\s*auto_trigger:\s*true', eaton_yaml_noc) is not None
if has_conf_auto_trigger and has_yaml_auto_trigger:
    ok("__init__.py fuehrt CONF_AUTO_TRIGGER mit default=False, eaton-ellipse-eco.yaml setzt "
       "shutdown_return: auto_trigger: true")
else:
    fail(f"CONF_AUTO_TRIGGER default=False gefunden={has_conf_auto_trigger}, "
         f"YAML auto_trigger: true gefunden={has_yaml_auto_trigger}")

# ---- Dateien fuer (s)-(u): 06-03 Aufgabe 2 (Boot-Schalter, Wiederholung, R8) ----
import subprocess

# ---- Pruefung (s): maybe_start_reboot() zeichengleich mit dem Stand bei Phasenplanung (D-09) ----
try:
    alter_stand = subprocess.run(
        ['git', '-C', str(root / 'esphome-components'), 'show', '4ea3889:components/ups_hid/ups_hid.cpp'],
        capture_output=True, text=True, check=True, timeout=30,
    ).stdout
    body_s_alt = func_body(alter_stand, r'void\s+UpsHidComponent::maybe_start_reboot\s*\(\s*\)\s*\{')
    body_s_neu = func_body(ups_hid_cpp_raw, r'void\s+UpsHidComponent::maybe_start_reboot\s*\(\s*\)\s*\{')
    if body_s_alt is not None and body_s_neu is not None and body_s_alt == body_s_neu:
        ok("UpsHidComponent::maybe_start_reboot() ist zeichengleich mit dem Kind-Repo-Stand bei "
           "Phasenplanung (Commit 4ea3889, D-09)")
    else:
        fail("UpsHidComponent::maybe_start_reboot() weicht vom Kind-Repo-Stand bei Phasenplanung "
             "(Commit 4ea3889) ab, oder eine der beiden Fassungen wurde nicht gefunden")
except Exception as exc:  # pragma: no cover -- Diagnose, kein Testfall
    fail(f"Pruefung (s) nicht auswertbar: git show 4ea3889 fehlgeschlagen ({exc})")

# ---- Pruefung (t): R8-Warnung vor dem ersten Schreibzugriff, *60.0f in shutdown_return.h ----
body_t = func_body(ups_hid_cpp_raw, r'bool\s+UpsHidComponent::shutdown_return\s*\([^)]*\)\s*\{')
if body_t is not None:
    pos_r8 = body_t.find('shutdown_return_r8_warnung(')
    pos_set_start = body_t.find('set_start_delay(werte.wert_0x0a)')
    has_60 = '* 60.0f' in shutdown_return_h_raw
    if pos_r8 != -1 and pos_set_start != -1 and pos_r8 < pos_set_start and has_60:
        ok("UpsHidComponent::shutdown_return(): shutdown_return_r8_warnung( steht vor "
           "set_start_delay(werte.wert_0x0a), * 60.0f kommt in shutdown_return.h vor")
    else:
        fail(f"Pruefung (t): pos_r8={pos_r8}, pos_set_start={pos_set_start}, has_60={has_60}")
else:
    fail("UpsHidComponent::shutdown_return() nicht gefunden -- Pruefung (t) nicht auswertbar")

# ---- Pruefung (u): __init__.py CONF_TRIGGER_ON_BOOT default=True, YAML trigger_on_boot: true ----
has_conf_trigger_on_boot = re.search(
    r'CONF_TRIGGER_ON_BOOT\s*,\s*default\s*=\s*True\s*\)', init_py_raw) is not None
has_yaml_trigger_on_boot = re.search(
    r'shutdown_return:\s*\n(?:.*\n)*?\s*trigger_on_boot:\s*true', eaton_yaml_noc) is not None
if has_conf_trigger_on_boot and has_yaml_trigger_on_boot:
    ok("__init__.py fuehrt CONF_TRIGGER_ON_BOOT mit default=True, eaton-ellipse-eco.yaml setzt "
       "shutdown_return: trigger_on_boot: true")
else:
    fail(f"CONF_TRIGGER_ON_BOOT default=True gefunden={has_conf_trigger_on_boot}, "
         f"YAML trigger_on_boot: true gefunden={has_yaml_trigger_on_boot}")

# ---- Pruefung (v): publish_shutdown_return_state_() vor dem ersten SET_REPORT, aus update() (06-04 Aufgabe 1) ----
body_v_return = func_body(ups_hid_cpp_raw, r'bool\s+UpsHidComponent::shutdown_return\s*\([^)]*\)\s*\{')
body_v_cancel = func_body(ups_hid_cpp_raw, r'bool\s+UpsHidComponent::shutdown_return_cancel\s*\([^)]*\)\s*\{')
body_v_update = func_body(ups_hid_cpp_text, r'void\s+UpsHidComponent::update\s*\(\s*\)\s*\{')
if body_v_return is not None and body_v_cancel is not None and body_v_update is not None:
    pos_publish_return = body_v_return.find('publish_shutdown_return_state_()')
    pos_start_delay = body_v_return.find('set_start_delay(werte.wert_0x0a)')
    pos_publish_cancel = body_v_cancel.find('publish_shutdown_return_state_()')
    pos_shutdown_delay_cancel = body_v_cancel.find('set_shutdown_delay(shutdown_return_vorgaben::KEIN_COUNTDOWN)')
    has_update_call = 'publish_shutdown_return_state_()' in body_v_update
    if (pos_publish_return != -1 and pos_start_delay != -1 and pos_publish_return < pos_start_delay
            and pos_publish_cancel != -1 and pos_shutdown_delay_cancel != -1
            and pos_publish_cancel < pos_shutdown_delay_cancel and has_update_call):
        ok("publish_shutdown_return_state_() steht in shutdown_return() vor set_start_delay(werte.wert_0x0a), "
           "in shutdown_return_cancel() vor set_shutdown_delay(, und update() ruft "
           "publish_shutdown_return_state_()")
    else:
        fail(f"Pruefung (v): pos_publish_return={pos_publish_return}, pos_start_delay={pos_start_delay}, "
             f"pos_publish_cancel={pos_publish_cancel}, pos_shutdown_delay_cancel={pos_shutdown_delay_cancel}, "
             f"has_update_call={has_update_call}")
else:
    fail("Pruefung (v) nicht auswertbar: shutdown_return()/shutdown_return_cancel()/update() nicht gefunden")

has_yaml_shutdown_return_source = 'type: shutdown_return_source' in eaton_yaml_raw
has_yaml_millis_since_shutdown_return = 'millis_since_shutdown_return' in eaton_yaml_raw
if has_yaml_shutdown_return_source and has_yaml_millis_since_shutdown_return:
    ok("eaton-ellipse-eco.yaml enthaelt type: shutdown_return_source und millis_since_shutdown_return")
else:
    fail(f"eaton-ellipse-eco.yaml: type: shutdown_return_source gefunden={has_yaml_shutdown_return_source}, "
         f"millis_since_shutdown_return gefunden={has_yaml_millis_since_shutdown_return}")

# ---- Pruefung (w): update_sensors() OUTPUT_ON/output_voltage_valid() und continue fuer SHUTDOWN_RETURN_WARNING (06-04 Aufgabe 2) ----
body_w = func_body(ups_hid_cpp_text, r'void\s+UpsHidComponent::update_sensors\s*\(\s*\)\s*\{')
if body_w is not None:
    has_output_on = 'OUTPUT_ON' in body_w
    has_output_voltage_valid = 'output_voltage_valid()' in body_w
    m_warnung_zweig = re.search(
        r'type == binary_sensor_type::SHUTDOWN_RETURN_WARNING\)\s*\{([^}]*)\}', body_w)
    has_continue_warnung = m_warnung_zweig is not None and 'continue' in m_warnung_zweig.group(1)
    if has_output_on and has_output_voltage_valid and has_continue_warnung:
        ok("UpsHidComponent::update_sensors(): enthaelt OUTPUT_ON und output_voltage_valid(), "
           "SHUTDOWN_RETURN_WARNING-Zweig enthaelt continue")
    else:
        fail(f"Pruefung (w): has_output_on={has_output_on}, "
             f"has_output_voltage_valid={has_output_voltage_valid}, has_continue_warnung={has_continue_warnung}")
else:
    fail("UpsHidComponent::update_sensors() nicht gefunden -- Pruefung (w) nicht auswertbar")

# ---- Pruefung (x): setze_shutdown_return_ergebnis_("ok steht nach shutdown_return_readback_( (06-04 Aufgabe 2) ----
body_x = func_body(ups_hid_cpp_raw, r'bool\s+UpsHidComponent::shutdown_return\s*\([^)]*\)\s*\{')
if body_x is not None:
    pos_readback_x = body_x.find('shutdown_return_readback_(')
    pos_ok_x = body_x.find('setze_shutdown_return_ergebnis_("ok')
    if pos_readback_x != -1 and pos_ok_x != -1 and pos_readback_x < pos_ok_x:
        ok('UpsHidComponent::shutdown_return(): setze_shutdown_return_ergebnis_("ok steht nach '
           'shutdown_return_readback_(')
    else:
        fail(f"Pruefung (x): pos_readback_x={pos_readback_x}, pos_ok_x={pos_ok_x}")
else:
    fail("UpsHidComponent::shutdown_return() nicht gefunden -- Pruefung (x) nicht auswertbar")

# ---- Pruefung (y): YAML enthaelt die vier neuen Typen aus 06-04 Aufgabe 2 ----
required_types_y = ('type: shutdown_return_runtime', 'type: shutdown_return_warning', 'type: output_on',
                     'type: shutdown_return_result')
missing_y = [t for t in required_types_y if t not in eaton_yaml_raw]
if not missing_y:
    ok("eaton-ellipse-eco.yaml enthaelt type: shutdown_return_runtime, type: shutdown_return_warning, "
       "type: output_on und type: shutdown_return_result")
else:
    fail(f"eaton-ellipse-eco.yaml: fehlende Typen {missing_y}")

# ---- Pruefung (z): number.py registriert UpsControlNumber als Component (Nachtrag Number-Registrierung) ----
# UpsControlNumber erbt von Component (control_number.h), aber to_code() rief frueher nie
# cg.register_component() -- ESPHome hat setup()/dump_config() dadurch nie aufgerufen: kein
# NVS-Restore, kein publish_state(), die HA-Numbers "Shutdown Delay"/"Start Delay" zeigten 0 s
# statt des Sollwerts (06-05-Abweichung, per Fix im Nachtrag geschlossen). Sensitivitaet dieser
# Pruefung wurde gegen eine Vorfix-Kopie in der Scratchpad-Umgebung belegt (kein git checkout/
# restore auf Dateien mit unfertiger Arbeit), nicht Teil dieses Testlaufs.
has_register_component_z = re.search(
    r'await\s+cg\.register_component\(\s*var\s*,\s*config\s*\)', number_py_raw
) is not None
has_component_schema_z = 'cv.COMPONENT_SCHEMA' in number_py_raw
if has_register_component_z and has_component_schema_z:
    ok('number.py registriert UpsControlNumber ueber cg.register_component() und erweitert '
       'CONFIG_SCHEMA um cv.COMPONENT_SCHEMA')
else:
    fail(f"Pruefung (z): register_component={has_register_component_z}, "
         f"COMPONENT_SCHEMA={has_component_schema_z}")

print()
if failures:
    print(f"{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("Alle Pruefungen bestanden.")
PY
