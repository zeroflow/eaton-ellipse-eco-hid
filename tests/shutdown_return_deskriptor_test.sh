#!/usr/bin/env bash
# Deskriptor-Beleg fuer die shutdown.return-Usages (Report 0x09/0x0A/0x06/0x01/0x08/0x0E).
#
# Warum: Erfolgskriterium 1 der Phase 6 (siehe ROADMAP.md) verlangt, dass Report-IDs,
# Bitbreiten, Einheiten und Skalierung der Delay-, Laufzeit- und Statusbit-Usages aus dem
# echten HID-Report-Deskriptor der Eaton Ellipse ECO belegt sind -- nicht nur im Code
# hartcodiert. Dieser Test prueft geraetefrei gegen die eingecheckte Deskriptor-Fixture
# (tests/fixtures/eaton-ellipse-eco.rdesc.hex) und haelt die Werte zusaetzlich gegen die
# Report-ID-Konstanten und Bitmasken im Kind-Repo (esphome-components/) dagegen. Siehe
# 06-BRIEF.md Teil 1 Punkt 2 (Deskriptor-Untersuchung vor jeder Implementierung).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="${ROOT}/tools/parse-hid-rdesc.py"
FIXTURE="${ROOT}/tests/fixtures/eaton-ellipse-eco.rdesc.hex"
PROTO_H="${ROOT}/esphome-components/components/ups_hid/protocol_eaton.h"
PROTO_CPP="${ROOT}/esphome-components/components/ups_hid/protocol_eaton.cpp"

if [[ ! -f "$TOOL" ]]; then
  echo "FAIL - Werkzeug fehlt: ${TOOL}"
  exit 1
fi
if [[ ! -f "$FIXTURE" ]]; then
  echo "FAIL - Fixture fehlt: ${FIXTURE}"
  exit 1
fi
if [[ ! -f "$PROTO_H" ]]; then
  echo "FAIL - Kind-Repo-Header fehlt: ${PROTO_H}"
  exit 1
fi
if [[ ! -f "$PROTO_CPP" ]]; then
  echo "FAIL - Kind-Repo-Quelle fehlt: ${PROTO_CPP}"
  exit 1
fi

python3 - "$TOOL" "$FIXTURE" "$PROTO_H" "$PROTO_CPP" <<'PY'
import importlib.util
import re
import sys

tool_path, fixture_path, proto_h_path, proto_cpp_path = sys.argv[1:5]

# Werkzeug per importlib laden -- der Dateiname "parse-hid-rdesc.py" enthaelt
# Bindestriche und ist deshalb kein gueltiger Modulname fuer einen normalen Import.
spec = importlib.util.spec_from_file_location("rdesc", tool_path)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

failures = 0


def ok(msg):
    print(f"ok   - {msg}")


def fail(msg):
    global failures
    print(f"FAIL - {msg}")
    failures += 1


usages = mod.parse(mod.read_hex(fixture_path))


def find(path, report_type):
    return [u for u in usages if u.path == path and u.report_type == report_type]


def check_usage(label, path, report_type, report_id, bit_size, bit_offset,
                 logical_min, logical_max, unit, unit_exponent):
    matches = find(path, report_type)
    if not matches:
        fail(f"{label}: keine Usage mit path={path!r} report_type={report_type!r} im Deskriptor gefunden")
        return
    u = matches[0]
    want = dict(report_id=report_id, bit_size=bit_size, bit_offset=bit_offset,
                logical_min=logical_min, logical_max=logical_max, unit=unit,
                unit_exponent=unit_exponent)
    got = dict(report_id=u.report_id, bit_size=u.bit_size, bit_offset=u.bit_offset,
               logical_min=u.logical_min, logical_max=u.logical_max, unit=u.unit,
               unit_exponent=u.unit_exponent)
    mismatches = {k: (got[k], v) for k, v in want.items() if got[k] != v}
    if mismatches:
        details = ", ".join(f"{k}={g!r} statt {w!r}" for k, (g, w) in mismatches.items())
        fail(f"{label}: {path} ({report_type}) weicht ab: {details}")
    else:
        ok(f"{label}: {path} ({report_type}) report_id=0x{u.report_id:02X} "
           f"bit_size={u.bit_size} bit_offset={u.bit_offset} "
           f"logmin={u.logical_min} logmax={u.logical_max} "
           f"unit={u.unit} exp={u.unit_exponent}")


# 1. DelayBeforeShutdown (Report 0x09, feature): 32 Bit, Offset 0, -1..2147483647,
#    Unit 4097 (SI Linear, Zeit), Exponent 0 -- Rohwerte sind unskalierte Sekunden.
check_usage("Pruefung 1", "UPS.PowerSummary.DelayBeforeShutdown", "feature",
            report_id=0x09, bit_size=32, bit_offset=0,
            logical_min=-1, logical_max=2147483647, unit=4097, unit_exponent=0)

# 2. DelayBeforeStartup (Report 0x0A, feature): identisch zu 1, andere Report-ID.
check_usage("Pruefung 2", "UPS.PowerSummary.DelayBeforeStartup", "feature",
            report_id=0x0A, bit_size=32, bit_offset=0,
            logical_min=-1, logical_max=2147483647, unit=4097, unit_exponent=0)

# 3. RunTimeToEmpty (Report 0x06, feature): 32 Bit ab Bit-Offset 8 (Byte 1, nach dem
#    RemainingCapacity-Byte), Sekunden (Unit 4097, Exponent 0).
check_usage("Pruefung 3", "UPS.PowerSummary.RunTimeToEmpty", "feature",
            report_id=0x06, bit_size=32, bit_offset=8,
            logical_min=0, logical_max=2147483647, unit=4097, unit_exponent=0)

# 4. Statusbits in Report 0x01 (feature), je unter UPS.PowerSummary.PresentStatus.:
#    ACPresent/BelowRemainingCapacityLimit/Charging/Discharging auf den Offsets
#    0/1/2/4 (je 1 Bit), ShutdownImminent 8 Bit ab Offset 16.
check_usage("Pruefung 4a", "UPS.PowerSummary.PresentStatus.ACPresent", "feature",
            report_id=0x01, bit_size=1, bit_offset=0,
            logical_min=0, logical_max=1, unit=0, unit_exponent=0)
check_usage("Pruefung 4b", "UPS.PowerSummary.PresentStatus.BelowRemainingCapacityLimit", "feature",
            report_id=0x01, bit_size=1, bit_offset=1,
            logical_min=0, logical_max=1, unit=0, unit_exponent=0)
check_usage("Pruefung 4c", "UPS.PowerSummary.PresentStatus.Charging", "feature",
            report_id=0x01, bit_size=1, bit_offset=2,
            logical_min=0, logical_max=1, unit=0, unit_exponent=0)
check_usage("Pruefung 4d", "UPS.PowerSummary.PresentStatus.Discharging", "feature",
            report_id=0x01, bit_size=1, bit_offset=4,
            logical_min=0, logical_max=1, unit=0, unit_exponent=0)
check_usage("Pruefung 4e", "UPS.PowerSummary.PresentStatus.ShutdownImminent", "feature",
            report_id=0x01, bit_size=8, bit_offset=16,
            logical_min=0, logical_max=255, unit=0, unit_exponent=0)

# 5. RemainingCapacityLimit (Report 0x08, feature).
matches5 = find("UPS.PowerSummary.RemainingCapacityLimit", "feature")
if matches5 and matches5[0].report_id == 0x08:
    ok(f"Pruefung 5: UPS.PowerSummary.RemainingCapacityLimit (feature) report_id=0x{matches5[0].report_id:02X}")
elif matches5:
    fail(f"Pruefung 5: UPS.PowerSummary.RemainingCapacityLimit report_id=0x{matches5[0].report_id:02X} statt 0x08")
else:
    fail("Pruefung 5: keine Usage UPS.PowerSummary.RemainingCapacityLimit (feature) gefunden")

# 6. Output.Voltage (Report 0x0E, feature).
matches6 = find("UPS.PowerConverter.Output.Voltage", "feature")
if matches6 and matches6[0].report_id == 0x0E:
    ok(f"Pruefung 6: UPS.PowerConverter.Output.Voltage (feature) report_id=0x{matches6[0].report_id:02X}")
elif matches6:
    fail(f"Pruefung 6: UPS.PowerConverter.Output.Voltage report_id=0x{matches6[0].report_id:02X} statt 0x0E")
else:
    fail("Pruefung 6: keine Usage UPS.PowerConverter.Output.Voltage (feature) gefunden")

# 7. Kein DelayBeforeReboot, kein AutomaticRestart im gesamten Deskriptor.
reboot_hits = [u.path for u in usages if "DelayBeforeReboot" in u.path]
restart_hits = [u.path for u in usages if "AutomaticRestart" in u.path]
if not reboot_hits and not restart_hits:
    ok("Pruefung 7: kein Pfad enthaelt DelayBeforeReboot oder AutomaticRestart")
else:
    fail(f"Pruefung 7: unerwartete Pfade gefunden -- DelayBeforeReboot={reboot_hits} AutomaticRestart={restart_hits}")

# 8. F-11: keine Outlet-eigenen Shutdown-/Startup-Delays unter UPS.OutletSystem.
outlet_delay_hits = [
    u.path for u in usages
    if u.path.startswith("UPS.OutletSystem.")
    and ("DelayBeforeShutdown" in u.path or "DelayBeforeStartup" in u.path)
]
if not outlet_delay_hits:
    ok("Pruefung 8: kein Pfad unter UPS.OutletSystem. traegt DelayBeforeShutdown/DelayBeforeStartup")
else:
    fail(f"Pruefung 8: Outlet-eigene Delay-Usages gefunden: {outlet_delay_hits}")

# 9. Abgleich gegen protocol_eaton.h: *_REPORT_ID-Konstanten vs. gemessene report_id.
h_text = open(proto_h_path, encoding="utf-8", errors="replace").read()
const_pattern = re.compile(r'static\s+const\s+uint8_t\s+(\w+)\s*=\s*(0x[0-9a-fA-F]+)\s*;')
report_id_constants = {name: int(value, 16) for name, value in const_pattern.findall(h_text)}

expected_constants = {
    "DELAY_SHUTDOWN_REPORT_ID": 0x09,
    "DELAY_START_REPORT_ID": 0x0A,
    "BATTERY_RUNTIME_REPORT_ID": 0x06,
    "PRESENT_STATUS_REPORT_ID": 0x01,
    "OUTPUT_VOLTAGE_REPORT_ID": 0x0E,
}
for const_name, expected_value in expected_constants.items():
    if const_name not in report_id_constants:
        fail(f"Pruefung 9: Konstante {const_name} fehlt in protocol_eaton.h")
        continue
    actual_value = report_id_constants[const_name]
    if actual_value != expected_value:
        fail(f"Pruefung 9: {const_name}=0x{actual_value:02X} in protocol_eaton.h weicht vom "
             f"Deskriptor-Beleg 0x{expected_value:02X} ab")
    else:
        ok(f"Pruefung 9: {const_name}=0x{actual_value:02X} stimmt mit dem Deskriptor-Beleg ueberein")

# 10. Abgleich gegen protocol_eaton.cpp: EATON_PRESENT_*-Bitmasken vs. Bit-Offset aus 4.
cpp_text = open(proto_cpp_path, encoding="utf-8", errors="replace").read()
mask_pattern = re.compile(r'static\s+const\s+uint8_t\s+(EATON_PRESENT_\w+)\s*=\s*(0x[0-9a-fA-F]+)\s*;')
present_masks = {name: int(value, 16) for name, value in mask_pattern.findall(cpp_text)}

expected_masks = {
    "EATON_PRESENT_AC_PRESENT": 0,
    "EATON_PRESENT_BELOW_REMAINING_CAPACITY": 1,
    "EATON_PRESENT_CHARGING": 2,
    "EATON_PRESENT_DISCHARGING": 4,
}
for mask_name, bit_offset in expected_masks.items():
    if mask_name not in present_masks:
        fail(f"Pruefung 10: Bitmaske {mask_name} fehlt in protocol_eaton.cpp")
        continue
    actual_value = present_masks[mask_name]
    expected_value = 1 << bit_offset
    if actual_value != expected_value:
        fail(f"Pruefung 10: {mask_name}=0x{actual_value:02X} in protocol_eaton.cpp weicht von "
             f"1<<{bit_offset}=0x{expected_value:02X} (Deskriptor-Bit-Offset aus Pruefung 4) ab")
    else:
        ok(f"Pruefung 10: {mask_name}=0x{actual_value:02X} == 1<<{bit_offset} (Deskriptor-Bit-Offset)")

print()
if failures:
    print(f"{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("Alle Pruefungen bestanden.")
PY
