#!/usr/bin/env bash
# Geraeteferner Regressionstest fuer die 0x22-Gegenprobe (Phase 2, Plan 01,
# Aufgabe 3). Prueft sieben Aussagen gegen den Quelltext -- ohne Docker, ohne
# Geraet, ohne Netz, in unter einer Sekunde.
#
# Hintergrund: Report 0x22 (RemainingCapacityLimitSetting) wird seit Plan 02-01
# spekulativ zusaetzlich zu Report 0x08 gelesen (HID-01). Vier Auflagen aus
# 02-CONTEXT.md haengen an diesem Zweig und sind hier festgenagelt:
#   D-04 -- der Zweig ist additiv und Teil des Ruecknahmepakets: faellt er in
#           Plan 02-05 wieder heraus, faellt dieses Skript mit heraus.
#   D-05 -- battery.charge_low bleibt Report 0x08 vorbehalten; die Gegenprobe
#           schreibt ausschliesslich battery.charge_low_setting.
#   D-06 -- set_remaining_capacity_limit() bleibt unveraendert auf Report 0x22.
#   D-07 -- der Lesezweig steht als letzter Report des Zyklus, hinter den
#           budgetkritischen Pflichtreports 0x01/0x06/0x08 und hinter
#           read_frequency_data().
# Dazu die Laengenpruefung aus T-02-01 (ASVS V5): report.data.size() wird vor
# jedem Zugriff auf report.data[ geprueft.
#
# Exitcodes: 0 alle sieben Pruefungen gruen, 1 mindestens eine Pruefung rot,
# 2 Aufruffehler bzw. fehlende Datei (Komponentenquellen oder YAML nicht
# gefunden).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/ups_hid"
YAML_PATH="${ROOT}/eaton-ellipse-eco.yaml"

if [[ ! -d "$SRC" ]]; then
  echo "FAIL - Komponentenquellen fehlen: ${SRC}" >&2
  exit 2
fi
if [[ ! -f "$YAML_PATH" ]]; then
  echo "FAIL - YAML-Datei fehlt: ${YAML_PATH}" >&2
  exit 2
fi

python3 - "$SRC" "$YAML_PATH" <<'PY'
import re
import sys
import pathlib

src = pathlib.Path(sys.argv[1])
yaml_path = pathlib.Path(sys.argv[2])
failures = 0


def ok(msg):
    print(f"ok   - {msg}")


def fail(msg):
    global failures
    print(f"FAIL - {msg}")
    failures += 1


def strip_noise(text):
    """Kommentare durch Leerzeichen ersetzen, Zeilenumbrueche erhalten.

    Dieselbe Idee wie in tests/recovery_entkopplung_test.sh: String-Literale
    bleiben stehen (die Logzeilen bestehen ja gerade aus ihnen), nur
    Kommentare koennten sonst einen Aufruf faelschlich vortaeuschen oder
    verstecken.
    """
    out, i, n = [], 0, len(text)
    while i < n:
        if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append("".join(c if c == "\n" else " " for c in text[i:j]))
            i = j
        elif text[i] == "/" and i + 1 < n and text[i + 1] == "/":
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


cpp_path = src / "protocol_eaton.cpp"
cpp_raw = cpp_path.read_text(encoding="utf-8")
cpp = strip_noise(cpp_raw)

# Pruefung 1+2: read_data() ruft read_hid_report(CAPACITY_LIMIT_SETTING_REPORT_ID,
# ...) genau einmal auf, und dieser Aufruf steht hinter read_frequency_data()
# sowie hinter den Aufrufen mit PRESENT_STATUS_REPORT_ID, BATTERY_RUNTIME_REPORT_ID
# und BATTERY_CAPACITY_REPORT_ID (D-07).
m = re.search(r"bool EatonProtocol::read_data\(UpsData &data\) \{", cpp)
if not m:
    fail("Pruefung 1/2: EatonProtocol::read_data() nicht gefunden")
else:
    # Ende der Funktion ueber die erste Zeile "^}" nach dem Funktionskopf finden.
    end = cpp.index("\n}\n", m.end())
    body = cpp[m.end():end]

    calls = re.findall(r"read_hid_report\(\s*CAPACITY_LIMIT_SETTING_REPORT_ID", body)
    if len(calls) != 1:
        fail(f"Pruefung 1: read_hid_report(CAPACITY_LIMIT_SETTING_REPORT_ID, ...) "
             f"{len(calls)}x in read_data() statt 1x")
    else:
        ok("Pruefung 1: read_data() ruft read_hid_report(CAPACITY_LIMIT_SETTING_REPORT_ID, ...) genau einmal auf")

    try:
        pos_capacity_limit = body.index("CAPACITY_LIMIT_SETTING_REPORT_ID")
        pos_frequency = body.index("read_frequency_data")
        pos_present_status = body.index("PRESENT_STATUS_REPORT_ID")
        pos_battery_runtime = body.index("BATTERY_RUNTIME_REPORT_ID")
        pos_battery_capacity = body.index("BATTERY_CAPACITY_REPORT_ID")
    except ValueError as exc:
        fail(f"Pruefung 2 (D-07): Bezugsstelle fehlt in read_data() -- {exc}")
    else:
        if (pos_capacity_limit > pos_frequency
                and pos_capacity_limit > pos_present_status
                and pos_capacity_limit > pos_battery_runtime
                and pos_capacity_limit > pos_battery_capacity):
            ok("Pruefung 2: 0x22-Lesezweig steht hinter read_frequency_data() und den "
               "Pflichtreports 0x01/0x06/0x08 (D-07)")
        else:
            fail("Pruefung 2 (D-07): 0x22-Lesezweig steht NICHT hinter allen vier Bezugsstellen")

# Pruefung 3: parse_capacity_limit_setting_report() existiert, prueft
# report.data.size() vor dem ersten Zugriff auf report.data[ und weist
# data.battery.charge_low_setting zu.
m = re.search(
    r"void EatonProtocol::parse_capacity_limit_setting_report\([^)]*\)\s*\{", cpp)
if not m:
    fail("Pruefung 3: EatonProtocol::parse_capacity_limit_setting_report() nicht gefunden")
else:
    end = cpp.index("\n}\n", m.end())
    fn_body = cpp[m.end():end]
    size_check_pos = fn_body.find("report.data.size()")
    first_access_pos = fn_body.find("report.data[")
    if size_check_pos == -1:
        fail("Pruefung 3 (T-02-01): kein report.data.size()-Guard in parse_capacity_limit_setting_report()")
    elif first_access_pos == -1:
        fail("Pruefung 3: kein Zugriff auf report.data[ in parse_capacity_limit_setting_report() gefunden")
    elif size_check_pos > first_access_pos:
        fail("Pruefung 3 (T-02-01): report.data.size() steht NICHT vor dem ersten report.data[-Zugriff")
    elif "data.battery.charge_low_setting" not in fn_body:
        fail("Pruefung 3: keine Zuweisung an data.battery.charge_low_setting gefunden")
    else:
        ok("Pruefung 3: parse_capacity_limit_setting_report() prueft die Laenge vor jedem "
           "Bytezugriff und weist charge_low_setting zu (T-02-01)")

    # Pruefung 4: keine Zuweisung an data.battery.charge_low (D-05).
    if "data.battery.charge_low =" in fn_body or "data.battery.charge_low=" in fn_body:
        fail("Pruefung 4 (D-05): parse_capacity_limit_setting_report() weist data.battery.charge_low zu")
    else:
        ok("Pruefung 4: parse_capacity_limit_setting_report() laesst data.battery.charge_low unangetastet (D-05)")

# Pruefung 5: set_remaining_capacity_limit() schreibt weiterhin mit
# CAPACITY_LIMIT_SETTING_REPORT_ID und hid_set_report (D-06).
m = re.search(
    r"bool EatonProtocol::set_remaining_capacity_limit\([^)]*\)\s*\{", cpp)
if not m:
    fail("Pruefung 5 (D-06): EatonProtocol::set_remaining_capacity_limit() nicht gefunden")
else:
    end = cpp.index("\n}\n", m.end())
    fn_body = cpp[m.end():end]
    if "hid_set_report" in fn_body and "CAPACITY_LIMIT_SETTING_REPORT_ID" in fn_body:
        ok("Pruefung 5: set_remaining_capacity_limit() schreibt weiterhin mit "
           "hid_set_report und CAPACITY_LIMIT_SETTING_REPORT_ID (D-06)")
    else:
        fail("Pruefung 5 (D-06): set_remaining_capacity_limit() ruft nicht mehr beide "
             "erwarteten Symbole auf")

# Pruefung 6: SENSOR_TYPES kennt beide neuen Typen, und die Schluessel jedes der
# beiden Typ-Woerterbuecher sind eine Teilmenge von _TYPE_DEFAULT_KEYS.
sensor_py = (src / "sensor.py").read_text(encoding="utf-8")
default_keys_match = re.search(r"_TYPE_DEFAULT_KEYS\s*=\s*\{(.*?)^\}", sensor_py, re.S | re.M)
if not default_keys_match:
    fail("Pruefung 6: _TYPE_DEFAULT_KEYS nicht in sensor.py gefunden")
else:
    default_keys = set(re.findall(r'"(\w+)":\s*\(', default_keys_match.group(1)))
    missing_types = []
    bad_keys = []
    for type_name in ("battery_charge_low_setting", "battery_charge_low_delta"):
        m = re.search(r'"' + type_name + r'":\s*\{(.*?)\},', sensor_py, re.S)
        if not m:
            missing_types.append(type_name)
            continue
        type_keys = set(re.findall(r'"(\w+)":', m.group(1)))
        extra = type_keys - default_keys
        if extra:
            bad_keys.append(f"{type_name} hat Schluessel ausserhalb _TYPE_DEFAULT_KEYS: {sorted(extra)}")
    if missing_types:
        fail(f"Pruefung 6: SENSOR_TYPES fehlt {missing_types}")
    elif bad_keys:
        for b in bad_keys:
            fail(f"Pruefung 6: {b}")
    else:
        ok("Pruefung 6: SENSOR_TYPES kennt battery_charge_low_setting und "
           "battery_charge_low_delta, beide Schluesselmengen sind eine Teilmenge "
           "von _TYPE_DEFAULT_KEYS")

# Pruefung 7: eaton-ellipse-eco.yaml instanziiert beide Typen als platform: ups_hid,
# beide tragen entity_category: diagnostic. Laedt die YAML mit demselben
# !secret-Ersatzkonstruktor wie tests/diagnose_entities_test.sh.
try:
    import yaml

    def secret_constructor(loader, node):
        return "SECRET_PLACEHOLDER"

    yaml.SafeLoader.add_constructor("!secret", secret_constructor)
    with open(yaml_path, "r", encoding="utf-8") as fh:
        config = yaml.safe_load(fh)

    violations = []
    for type_name in ("battery_charge_low_setting", "battery_charge_low_delta"):
        matches = [
            item
            for item in config.get("sensor", []) or []
            if isinstance(item, dict) and item.get("type") == type_name
        ]
        if len(matches) != 1:
            violations.append(f"{type_name}: {len(matches)}x als sensor: vorhanden statt 1x")
            continue
        item = matches[0]
        if item.get("platform") != "ups_hid":
            violations.append(f"{type_name}: platform={item.get('platform')!r} statt 'ups_hid'")
        if item.get("entity_category") != "diagnostic":
            violations.append(f"{type_name}: entity_category={item.get('entity_category')!r} statt 'diagnostic'")
    if violations:
        for v in violations:
            fail(f"Pruefung 7: {v}")
    else:
        ok("Pruefung 7: eaton-ellipse-eco.yaml instanziiert beide neuen Typen als "
           "platform: ups_hid mit entity_category: diagnostic")
except Exception as exc:  # pragma: no cover - Aufruffehler, kein Pruefungsergebnis
    print(f"FAIL - Pruefung 7: YAML konnte nicht geladen/geprueft werden: {exc}", file=sys.stderr)
    sys.exit(2)

if failures:
    print(f"\n{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("\nAlle sieben Pruefungen bestanden.")
PY
