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

# Constant-Feld MIT Usage wird trotzdem ausgegeben. Hersteller markieren
# lesbare Felder in HID-PDC-Deskriptoren routinemaessig als Constant (Beleg:
# Offset 0x362 im echten Deskriptor der Ellipse ECO, "09 66" gefolgt von
# "81 83" -- genau das kommt live als battery.charge an). Das Constant-Bit
# allein darf ein Feld also nicht aus der Ausgabe werfen.
CONST_WITH_USAGE = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x07,              #   Report ID (7)
    0x05, 0x85,              #   Usage Page (Battery System)
    0x09, 0x66,              #   Usage (RemainingCapacity)
    0x75, 0x08,              #   Report Size (8)
    0x95, 0x01,              #   Report Count (1)
    0x15, 0x00,              #   Logical Minimum (0)
    0x26, 0xFF, 0x00,        #   Logical Maximum (255)
    0xB1, 0x83,              #   Feature (Constant,Variable,Volatile)
    0xC0,                    # End Collection
])

const_with_usage = mod.parse(CONST_WITH_USAGE)
check("constant mit usage: eine Usage", len(const_with_usage), 1)
if const_with_usage:
    c = const_with_usage[0]
    check("constant mit usage: path", c.path, "UPS.RemainingCapacity")
    check("constant mit usage: report_id", c.report_id, 7)
    check("constant mit usage: report_type", c.report_type, "feature")
    check("constant mit usage: bit_size", c.bit_size, 8)
    check("constant mit usage: bit_offset", c.bit_offset, 0)

# Padding OHNE Usage wird uebersprungen -- und zwar so, dass der Bitoffset
# des naechsten Feldes das uebersprungene Padding trotzdem mitzaehlt. Ein
# Feld ohne vorangehendes Usage-Item (hier das zweite Feature, 8 Bit) ist
# echtes Padding: erstes Feld 8 Bit (Offset 0), Padding 8 Bit, drittes Feld
# beginnt deshalb bei Offset 16 statt 8.
PADDING = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x08,              #   Report ID (8)
    0x05, 0x85,              #   Usage Page (Battery System)
    0x09, 0x66,              #   Usage (RemainingCapacity)
    0x75, 0x08,              #   Report Size (8)
    0x95, 0x01,              #   Report Count (1)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0x75, 0x08,              #   Report Size (8)      -- Padding, kein Usage davor
    0x95, 0x01,              #   Report Count (1)
    0xB1, 0x01,              #   Feature (Constant)
    0x09, 0x68,              #   Usage (RunTimeToEmpty)
    0x75, 0x10,              #   Report Size (16)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0xC0,                    # End Collection
])

padding = mod.parse(PADDING)
check("padding: zwei Usages", len(padding), 2)
if len(padding) == 2:
    p, q = padding
    check("padding: p.path", p.path, "UPS.RemainingCapacity")
    check("padding: p.bit_offset", p.bit_offset, 0)
    check("padding: q.path", q.path, "UPS.RunTimeToEmpty")
    check("padding: q.bit_size", q.bit_size, 16)
    check("padding: q.bit_offset (Padding mitgezaehlt)", q.bit_offset, 16)

# Zwei gleichnamige Collections auf derselben Ebene, je eine Usage darin --
# muessen einen Instanzindex bekommen (NUT-Schreibweise, siehe mge-hid.c:
# "UPS.OutletSystem.Outlet.[2].OutletID"). Herleitung von Hand, nicht aus der
# Ausgabe des Werkzeugs abgeschrieben: zwei "Outlet"-Collections (Power Device
# Page 0x20) direkt unter "UPS", jede mit einer "OutletID"-Usage (0x21) und
# Report-ID 6 -- erwartet werden die Pfade "UPS.Outlet.[1].OutletID" und
# "UPS.Outlet.[2].OutletID".
REPEATED_SIBLINGS = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x06,              #   Report ID (6)
    0x09, 0x20,              #   Usage (Outlet)               -- erste Instanz
    0xA1, 0x00,              #   Collection (Physical)
    0x09, 0x21,              #     Usage (OutletID)
    0x75, 0x08,              #     Report Size (8)
    0x95, 0x01,              #     Report Count (1)
    0xB1, 0x02,              #     Feature (Data,Var,Abs)
    0xC0,                    #   End Collection
    0x09, 0x20,              #   Usage (Outlet)               -- zweite Instanz
    0xA1, 0x00,              #   Collection (Physical)
    0x09, 0x21,              #     Usage (OutletID)
    0x75, 0x08,              #     Report Size (8)
    0x95, 0x01,              #     Report Count (1)
    0xB1, 0x02,              #     Feature (Data,Var,Abs)
    0xC0,                    #   End Collection
    0xC0,                    # End Collection
])

repeated = mod.parse(REPEATED_SIBLINGS)
check("wiederholte collections: zwei Usages", len(repeated), 2)
if len(repeated) == 2:
    r1, r2 = repeated
    check("wiederholte collections: erste instanz", r1.path, "UPS.Outlet.[1].OutletID")
    check("wiederholte collections: zweite instanz", r2.path, "UPS.Outlet.[2].OutletID")

# Nicht wiederholte, aber verschachtelte Collections bleiben ohne Index --
# dieselbe NESTED-Struktur wie oben, nur zur Klarheit hier erneut als
# Gegenprobe: "PowerSummary" kommt nur einmal vor.
check("nicht wiederholt: kein index im pfad", nested[0].path, "UPS.PowerSummary.RemainingCapacity")

# Unbekannte Usage faellt auf Hexdarstellung zurueck, statt zu raten.
check("unbekannte Usage", mod.usage_name(0x84, 0x7E), "0x84:0x7E")
check("bekannte Usage", mod.usage_name(0x84, 0x35), "PercentLoad")

# Eaton/MGE-Vendor-Page (0xFFFF) und der nachgetragene Battery-System-Eintrag.
check("vendor page: ECOControl", mod.usage_name(0xFFFF, 0x85), "ECOControl")
check("battery system: ACPresent", mod.usage_name(0x85, 0xD0), "ACPresent")
# Unbelegte Vendor-Usage bleibt Hexdarstellung -- der Rueckfall gilt auch fuer
# die neue Tabelle, sonst koennte spaeter jemand unbemerkt einen Namen raten.
check("vendor page: unbekannt", mod.usage_name(0xFFFF, 0x03), "0xFFFF:0x03")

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
