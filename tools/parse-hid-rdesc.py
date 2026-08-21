#!/usr/bin/env python3
"""Parst einen HID-Report-Deskriptor zu einer Usage-Liste.

Grundwahrheit fuer den Deckungsabgleich (siehe
docs/superpowers/specs/2026-08-21-hid-deckungsabgleich-design.md).

Laeuft einmalig von Hand, nicht im Testpfad -- das geprueft eingecheckte
Ergebnis ist tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv.

    python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex
    python3 tools/parse-hid-rdesc.py <hexdatei> --format tsv
"""
import argparse
from collections import Counter, namedtuple

Usage = namedtuple(
    "Usage",
    "report_id report_type path bit_size bit_offset logical_min logical_max unit unit_exponent",
)

# HID Power Device Page (0x84) und Battery System Page (0x85), HID PDC 1.0.
# Bewusst nur die gesicherten Eintraege -- unbekannte Usages erscheinen als
# "0xPP:0xUU" statt geraten zu werden. Taucht so ein Eintrag im Deskriptor der
# Ellipse ECO auf, wird sein Name aus der Spezifikation hier nachgetragen.
POWER_DEVICE_PAGE = {
    0x01: "iName", 0x02: "PresentStatus", 0x03: "ChangedStatus", 0x04: "UPS",
    0x05: "PowerSupply",
    0x10: "BatterySystem", 0x11: "BatterySystemID", 0x12: "Battery", 0x13: "BatteryID",
    0x14: "Charger", 0x15: "ChargerID", 0x16: "PowerConverter", 0x17: "PowerConverterID",
    0x18: "OutletSystem", 0x19: "OutletSystemID", 0x1A: "Input", 0x1B: "InputID",
    0x1C: "Output", 0x1D: "OutputID", 0x1E: "Flow", 0x1F: "FlowID",
    0x20: "Outlet", 0x21: "OutletID", 0x22: "Gang", 0x23: "GangID",
    0x24: "PowerSummary", 0x25: "PowerSummaryID",
    0x30: "Voltage", 0x31: "Current", 0x32: "Frequency", 0x33: "ApparentPower",
    0x34: "ActivePower", 0x35: "PercentLoad", 0x36: "Temperature", 0x37: "Humidity",
    0x38: "BadCount",
    0x40: "ConfigVoltage", 0x41: "ConfigCurrent", 0x42: "ConfigFrequency",
    0x43: "ConfigApparentPower", 0x44: "ConfigActivePower", 0x45: "ConfigPercentLoad",
    0x46: "ConfigTemperature", 0x47: "ConfigHumidity",
    0x50: "SwitchOnControl", 0x51: "SwitchOffControl", 0x52: "ToggleControl",
    0x53: "LowVoltageTransfer", 0x54: "HighVoltageTransfer", 0x55: "DelayBeforeReboot",
    0x56: "DelayBeforeStartup", 0x57: "DelayBeforeShutdown", 0x58: "Test",
    0x59: "ModuleReset", 0x5A: "AudibleAlarmControl",
    0x60: "Present", 0x61: "Good", 0x62: "InternalFailure", 0x63: "VoltageOutOfRange",
    0x64: "FrequencyOutOfRange", 0x65: "Overload", 0x66: "OverCharged",
    0x67: "OverTemperature", 0x68: "ShutdownRequested", 0x69: "ShutdownImminent",
    0x6B: "SwitchOnOff", 0x6C: "Switchable", 0x6D: "Used", 0x6E: "Boost", 0x6F: "Buck",
    0x70: "Initialized", 0x71: "Tested", 0x72: "AwaitingPower", 0x73: "CommunicationLost",
    0xFD: "iManufacturer", 0xFE: "iProduct", 0xFF: "iSerialNumber",
}

BATTERY_SYSTEM_PAGE = {
    0x29: "RemainingCapacityLimit", 0x2A: "RemainingTimeLimit", 0x2C: "CapacityMode",
    0x40: "TerminateCharge", 0x41: "TerminateDischarge",
    0x42: "BelowRemainingCapacityLimit", 0x43: "RemainingTimeLimitExpired",
    0x44: "Charging", 0x45: "Discharging", 0x46: "FullyCharged", 0x47: "FullyDischarged",
    0x48: "ConditioningFlag", 0x4B: "NeedReplacement",
    0x61: "AtRateTimeToEmpty", 0x63: "Maxerror", 0x64: "RelativeStateOfCharge",
    0x65: "AbsoluteStateOfCharge", 0x66: "RemainingCapacity",
    0x67: "FullChargeCapacity", 0x68: "RunTimeToEmpty", 0x6B: "CycleCount",
    0x83: "DesignCapacity", 0x85: "ManufacturerDate", 0x86: "SerialNumber",
    0x87: "iManufacturerName", 0x88: "iDeviceName", 0x89: "iDeviceChemistry",
    0x8B: "Rechargeable", 0x8C: "WarningCapacityLimit",
    0x8D: "CapacityGranularity1", 0x8E: "CapacityGranularity2", 0x8F: "iOEMInformation",
    0xC0: "InhibitCharge", 0xC1: "EnablePolling", 0xC2: "ResetToZero",
    # Beleg: esphome-components/components/ups_hid/protocol_eaton.cpp:416 --
    # aus einem echten NUT-Debuglog uebernommener Pfad
    # "UPS.PowerSummary.PresentStatus.ACPresent, ReportID: 0x01, Offset: 0,
    # Size: 1". Der Parser hier findet exakt dieselbe Stelle.
    0xD0: "ACPresent",
}

# Eaton/MGE-eigene Usage-Page (der Deskriptor setzt sie per "06 FF FF").
# Namen aus NUTs eigener Zuordnungstabelle mge_usage_lkp (mge-hid.c), damit die
# Pfade sich mit der usbhid-ups-Referenz vergleichen lassen. Nicht geraten.
EATON_VENDOR_PAGE = {
    0x14: "Inverter",
    0x16: "Rectifier",
    0x1C: "HistorySystem",
    0x1E: "Event",
    0x1F: "EventID",
    0x4A: "ShortCircuit",
    0x4D: "RemainingCapacityLimitSetting",
    0x74: "VoltageTooHigh",
    0x75: "VoltageTooLow",
    0x76: "DCBusUnbalanced",
    0x85: "ECOControl",
    0x95: "Country",
    0x98: "Code",
    0xF0: "iModel",
    0xF1: "iVersion",
}

PAGES = {0x84: POWER_DEVICE_PAGE, 0x85: BATTERY_SYSTEM_PAGE, 0xFFFF: EATON_VENDOR_PAGE}

MAIN_TYPES = {0x80: "input", 0x90: "output", 0xB0: "feature"}


def usage_name(page, usage):
    """Name der Usage, oder '0xPP:0xUU' wenn sie nicht in den Tabellen steht."""
    return PAGES.get(page, {}).get(usage) or f"0x{page:02X}:0x{usage:02X}"


def read_hex(path):
    """Liest die Fixture: '#'-Kommentare und der 'offset:'-Praefix entfallen."""
    out = bytearray()
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.split("#", 1)[0].strip()
            if not line:
                continue
            if ":" in line:
                line = line.split(":", 1)[1]
            out += bytes(int(tok, 16) for tok in line.split())
    return bytes(out)


def _signed(value, nbytes):
    bits = nbytes * 8
    return value - (1 << bits) if value & (1 << (bits - 1)) else value


def _collect_collection_events(data):
    """Erste Abtastung: sammelt (Elternknoten, Name) je geoeffneter Collection,
    in Auftrittsreihenfolge -- der Index in dieser Liste ist der Knoten-ID
    dieser Collection.

    Gebraucht, um Instanzindizes zu vergeben (NUT-Schreibweise
    "Outlet.[2]", siehe mge-hid.c): ob ein Name unter EINEM BESTIMMTEN
    Elternknoten mehrfach vorkommt, weiss man erst, wenn der ganze
    Deskriptor gesehen ist -- ein einzelner Durchlauf kann das beim ersten
    Auftreten noch nicht wissen.

    Der Elternknoten wird ueber eine Knoten-ID identifiziert (die wievielte
    Collection insgesamt geoeffnet wurde), nicht ueber den Namen des
    Elternpfads. Das ist absichtlich strenger als "gleicher Name auf
    gleicher Tiefe": drei "Outlet"-Collections unter EINER "OutletSystem"
    sind echte Geschwister und werden [1]/[2]/[3]. Eine "PresentStatus"-
    Collection, die in jedem der drei Outlets je einmal vorkommt, ist dagegen
    NICHT wiederholt -- sie hat in jedem Outlet einen eigenen, nur einmal
    besetzten Elternknoten. Ueber den Namen "Outlet" als Elternschluessel
    (statt ueber die Knoten-ID) wuerden diese drei unabhaengigen
    PresentStatus-Collections faelschlich als eine dreifach wiederholte
    Gruppe gezaehlt und bekaemen einen sinnlosen Index.
    """
    events = []            # (parent_node_id, name) je Collection, Index = Knoten-ID
    page = 0
    pending = []
    stack = []              # Knoten-IDs der offenen Collections
    i = 0
    n = len(data)
    while i < n:
        prefix = data[i]
        if prefix == 0xFE:
            size = data[i + 1] if i + 1 < n else 0
            i += 3 + size
            continue
        size = prefix & 0x03
        size = 4 if size == 3 else size
        tag = prefix & 0xFC
        raw = data[i + 1 : i + 1 + size]
        value = int.from_bytes(raw, "little") if raw else 0
        i += 1 + size

        if tag == 0x04:                      # Usage Page (global)
            page = value
        elif tag == 0x08:                    # Usage (local)
            if size == 4:
                pending.append((value >> 16, value & 0xFFFF))
            else:
                pending.append((page, value))
        elif tag == 0xA0:                    # Collection
            name = usage_name(*pending[-1]) if pending else f"Collection{value:02X}"
            parent = stack[-1] if stack else None
            events.append((parent, name))
            stack.append(len(events) - 1)
            pending.clear()
        elif tag == 0xC0:                    # End Collection
            if stack:
                stack.pop()
            pending.clear()
    return events


def parse(data):
    """Laeuft die Items ab und gibt eine Usage je deklariertem Feld zurueck."""
    usages = []
    page = 0
    report_id = 0
    report_size = 0
    report_count = 0
    logical_min = 0
    logical_max = 0
    unit = 0
    unit_exponent = 0
    pending = []          # Usages, die auf das naechste Main-Item warten
    collection = []       # Anzeigenamen der offenen Collections, ggf. mit
                           # "[n]"-Instanzindex fuer wiederholte Namen
    collection_ids = []   # Knoten-IDs derselben offenen Collections, parallel
                           # zu collection -- der Elternschluessel fuer den
                           # Index-Zaehler (siehe _collect_collection_events)
    collection_counts = Counter(_collect_collection_events(data))
    collection_seen = Counter()
    next_node_id = 0
    bit_offset = {}       # (report_id, report_type) -> naechster freier Bitoffset

    i = 0
    n = len(data)
    while i < n:
        prefix = data[i]
        if prefix == 0xFE:  # Long item -- kommt bei USVs nicht vor, wird uebersprungen
            size = data[i + 1] if i + 1 < n else 0
            i += 3 + size
            continue
        size = prefix & 0x03
        size = 4 if size == 3 else size
        tag = prefix & 0xFC
        raw = data[i + 1 : i + 1 + size]
        value = int.from_bytes(raw, "little") if raw else 0
        i += 1 + size

        if tag == 0x04:                      # Usage Page (global)
            page = value
        elif tag == 0x14:                    # Logical Minimum
            logical_min = _signed(value, size) if size else 0
        elif tag == 0x24:                    # Logical Maximum
            logical_max = _signed(value, size) if size else 0
        elif tag == 0x54:                    # Unit Exponent
            unit_exponent = _signed(value, size) if size else 0
        elif tag == 0x64:                    # Unit
            unit = value
        elif tag == 0x74:                    # Report Size
            report_size = value
        elif tag == 0x84:                    # Report ID
            report_id = value
        elif tag == 0x94:                    # Report Count
            report_count = value
        elif tag == 0x08:                    # Usage (local)
            # Bei 4 Byte steckt die Page im oberen Halbwort.
            if size == 4:
                pending.append((value >> 16, value & 0xFFFF))
            else:
                pending.append((page, value))
        elif tag == 0xA0:                    # Collection
            name = usage_name(*pending[-1]) if pending else f"Collection{value:02X}"
            # Instanzindex nur, wenn derselbe Name unter demselben Elternknoten
            # mehrfach vorkommt (Beleg fuer die Schreibweise: mge-hid.c,
            # "UPS.OutletSystem.Outlet.[2].OutletID" fuer den zweiten von drei
            # gleichnamigen Outlet-Collections unter EINER OutletSystem). Sonst
            # bleibt der Pfad unveraendert, damit bestehende Zuordnungen nicht
            # brechen. Knoten-ID statt Elternname als Schluessel: siehe
            # Docstring von _collect_collection_events fuer den Unterschied.
            parent_id = collection_ids[-1] if collection_ids else None
            key = (parent_id, name)
            collection_seen[key] += 1
            display_name = (f"{name}.[{collection_seen[key]}]"
                             if collection_counts[key] > 1 else name)
            node_id = next_node_id
            next_node_id += 1
            collection.append(display_name)
            collection_ids.append(node_id)
            pending.clear()
        elif tag == 0xC0:                    # End Collection
            if collection:
                collection.pop()
            if collection_ids:
                collection_ids.pop()
            pending.clear()
        elif tag in MAIN_TYPES:              # Input / Output / Feature
            report_type = MAIN_TYPES[tag]
            key = (report_id, report_type)
            offset = bit_offset.get(key, 0)
            count = report_count or len(pending)
            for slot in range(count):
                # Das Constant-Bit (Bit 0) filtert NICHT: USV-Hersteller
                # markieren lesbare Felder in HID-PDC-Deskriptoren routine-
                # maessig als Constant, und Linux-HID/usbhid-ups werten sie
                # trotzdem aus. Beleg im echten Deskriptor der Ellipse ECO,
                # Offset 0x362: "09 66" (Usage RemainingCapacity, Battery
                # System Page) gefolgt von "81 83" (Input, Constant) --
                # genau dieser Wert kommt live als battery.charge an. Nur
                # das Fehlen einer Usage kennzeichnet echtes Padding.
                if not pending:
                    offset += report_size
                    continue
                pg, us = pending[min(slot, len(pending) - 1)]
                # Voller Pfad einschliesslich der aeussersten Collection. HID-PDC-
                # Deskriptoren verschachteln PowerSummary/Battery/Input/Output
                # innerhalb der UPS-Application-Collection; ein verkuerzter Pfad
                # wuerde die Zuordnung zur NUT-Variablen systematisch verfehlen.
                path = ".".join(collection + [usage_name(pg, us)])
                usages.append(Usage(
                    report_id=report_id, report_type=report_type, path=path,
                    bit_size=report_size, bit_offset=offset,
                    logical_min=logical_min, logical_max=logical_max,
                    unit=unit, unit_exponent=unit_exponent))
                offset += report_size
            bit_offset[key] = offset
            pending.clear()

    return usages


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("hexfile")
    ap.add_argument("--format", choices=("report", "tsv"), default="report")
    args = ap.parse_args()

    usages = parse(read_hex(args.hexfile))

    if args.format == "tsv":
        print("# hid_usage\treport_id\tups_hid_field\tnut_var\tesphome_entity\tstatus\tbegruendung")
        for u in usages:
            # Gehoert zu tests/hid_coverage.py (SKELETON_PLACEHOLDER): der
            # Pruefer lehnt genau diesen Platzhaltertext als Begruendung ab,
            # damit eine nie zugeordnete Skelettzeile nicht fuer immer gruen
            # bleibt.
            print(f"{u.path}\t0x{u.report_id:02X}\t-\t-\t-\toffen\tnoch nicht zugeordnet")
        return

    print(f"{len(usages)} Usages\n")
    print(f"{'Report':<8}{'Typ':<9}{'Bits':<6}{'Off':<5}{'LogMax':<9}Usage")
    for u in usages:
        print(f"0x{u.report_id:02X}    {u.report_type:<9}{u.bit_size:<6}"
              f"{u.bit_offset:<5}{u.logical_max:<9}{u.path}")


if __name__ == "__main__":
    main()
