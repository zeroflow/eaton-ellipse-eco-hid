#!/usr/bin/env bash
# Prueft tools/parse-hid-rdesc.py gegen einen von Hand konstruierten
# HID-Report-Deskriptor mit bekanntem Inhalt.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="${ROOT}/tools/parse-hid-rdesc.py"

if [[ ! -f "$TOOL" ]]; then
  echo "FAIL - Werkzeug fehlt: ${TOOL}"
  exit 1
fi

python3 - "$TOOL" <<'PY'
import importlib.util, pathlib, sys, tempfile

spec = importlib.util.spec_from_file_location("rdesc", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

failures = 0
def check(name, got, want):
    global failures
    if got == want:
        print(f"ok   - {name}")
    else:
        print(f"FAIL - {name}: {got!r} statt {want!r}")
        failures += 1

SYNTH = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x06,              #   Report ID (6)
    0x05, 0x85,              #   Usage Page (Battery System)
    0x09, 0x66,              #   Usage (RemainingCapacity)
    0x75, 0x08,              #   Report Size (8)
    0x95, 0x01,              #   Report Count (1)
    0x15, 0x00,              #   Logical Minimum (0)
    0x26, 0xFF, 0x00,        #   Logical Maximum (255)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0x09, 0x68,              #   Usage (RunTimeToEmpty)
    0x75, 0x20,              #   Report Size (32)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0xC0,                    # End Collection
])

usages = mod.parse(SYNTH)
check("zwei Usages erkannt", len(usages), 2)

if len(usages) == 2:
    a, b = usages
    check("a.report_id", a.report_id, 6)
    check("a.report_type", a.report_type, "feature")
    check("a.path", a.path, "UPS.RemainingCapacity")
    check("a.bit_size", a.bit_size, 8)
    check("a.bit_offset", a.bit_offset, 0)
    check("a.logical_max", a.logical_max, 255)
    check("b.path", b.path, "UPS.RunTimeToEmpty")
    check("b.bit_size", b.bit_size, 32)
    check("b.bit_offset", b.bit_offset, 8)

# Verschachtelte Collections: der aeusserste Name muss im Pfad bleiben.
# UPS (Application) -> PowerSummary (Logical) -> RemainingCapacity
NESTED = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x09, 0x24,              #   Usage (PowerSummary)
    0xA1, 0x02,              #   Collection (Logical)
    0x85, 0x06,              #     Report ID (6)
    0x05, 0x85,              #     Usage Page (Battery System)
    0x09, 0x66,              #     Usage (RemainingCapacity)
    0x75, 0x08,              #     Report Size (8)
    0x95, 0x01,              #     Report Count (1)
    0xB1, 0x02,              #     Feature (Data,Var,Abs)
    0xC0,                    #   End Collection
    0xC0,                    # End Collection
])

nested = mod.parse(NESTED)
check("verschachtelt: eine Usage", len(nested), 1)
if nested:
    check("verschachtelt: voller Pfad", nested[0].path, "UPS.PowerSummary.RemainingCapacity")
    check("verschachtelt: report_id", nested[0].report_id, 6)

# Unbekannte Usage faellt auf Hexdarstellung zurueck, statt zu raten.
check("unbekannte Usage", mod.usage_name(0x84, 0x7E), "0x84:0x7E")
check("bekannte Usage", mod.usage_name(0x84, 0x35), "PercentLoad")

# Hexdatei einlesen: Kommentare und Offsets werden ignoriert.
with tempfile.NamedTemporaryFile("w", suffix=".hex", delete=False) as fh:
    fh.write("# Kommentar\n\n0000: 05 84 09 04\n0004: A1 01 C0\n")
    tmp = fh.name
check("read_hex", mod.read_hex(tmp), bytes([0x05, 0x84, 0x09, 0x04, 0xA1, 0x01, 0xC0]))
pathlib.Path(tmp).unlink()

if failures:
    print(f"\n{failures} Fehler.")
    sys.exit(1)
print("\nok   - Parser verhaelt sich wie erwartet")
PY
