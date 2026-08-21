#!/usr/bin/env python3
"""Prueft die HID-Deckungstabelle gegen den Quellcode.

Laeuft ohne Geraet, ohne Netz und ohne ESPHome. Geprueft wird in beide
Richtungen: hat jede Tabellenzeile ihr Ziel im Code, und hat jeder
Whitelist-Eintrag bzw. jede Entity ihre Zeile in der Tabelle.

Spec: docs/superpowers/specs/2026-08-21-hid-deckungsabgleich-design.md
"""
import argparse
import pathlib
import re
import sys
from collections import Counter, namedtuple

Row = namedtuple(
    "Row",
    "lineno hid_usage report_id ups_hid_field nut_var esphome_entity status begruendung",
)

STATUS_VALUES = {"exportiert", "offen", "ausgelassen"}
EMPTY = "-"
COLUMNS = 7
REPORT_ID_RE = re.compile(r"^0x[0-9a-fA-F]+$")
# Gehoert zu tools/parse-hid-rdesc.py: das Skelett schreibt exakt diesen Text
# als Platzhalter-Begruendung (Zeile "noch nicht zugeordnet" bei der
# TSV-Ausgabe). Bleibt er stehen, wurde die Zeile nie von Hand zugeordnet --
# genau der stille Ausfallmodus, gegen den dieser Pruefer geschrieben wurde.
SKELETON_PLACEHOLDER = "noch nicht zugeordnet"

PLATFORM_TABLES = {
    "sensor": ("sensor.py", "SENSOR_TYPES"),
    "binary_sensor": ("binary_sensor.py", "BINARY_SENSOR_TYPES"),
    "text_sensor": ("text_sensor.py", "TEXT_SENSOR_TYPES"),
    "number": ("number.py", "NUMBER_TYPES"),
}


def strip_block_comments(text):
    """Blockkommentare durch Leerzeichen ersetzen, Zeilenumbrueche erhalten.

    Anders als beim Test der statischen Initialisierung bleiben String-Literale
    stehen -- die Whitelist besteht ja gerade aus ihnen.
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


def load_table(path):
    """Liest die TSV-Tabelle. Formfehler werden als Verstoss zurueckgegeben."""
    rows, problems = [], []
    for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != COLUMNS:
            problems.append(f"Zeile {lineno}: {len(fields)} Spalten statt {COLUMNS}")
            continue
        if any(f == "" for f in fields):
            problems.append(f"Zeile {lineno}: leere Zelle -- '{EMPTY}' verwenden")
            continue
        rows.append(Row(lineno, *fields))
    return rows, problems


def _read(root, *parts):
    path = root.joinpath(*parts)
    if not path.exists():
        return None
    return path.read_text(encoding="utf-8", errors="replace")


def nut_whitelist(root):
    text = _read(root, "esphome-components", "components", "nut_server", "nut_server.cpp")
    if text is None:
        return None
    text = strip_block_comments(text)
    m = re.search(r"std::vector<std::string>\s+variables\s*=\s*\{(.*?)\}", text, re.S)
    if not m:
        return set()
    return set(re.findall(r'"([^"]+)"', m.group(1)))


def nut_handled(root):
    text = _read(root, "esphome-components", "components", "nut_server", "nut_server.cpp")
    if text is None:
        return None
    text = strip_block_comments(text)
    return set(re.findall(r'var_name\s*==\s*"([^"]+)"', text))


def platform_types(root, platform):
    filename, symbol = PLATFORM_TABLES[platform]
    text = _read(root, "esphome-components", "components", "ups_hid", filename)
    if text is None:
        return None
    m = re.search(re.escape(symbol) + r"\s*=\s*[\{\[](.*?)^[\}\]]", text, re.S | re.M)
    if not m:
        return set()
    # Genau vier Leerzeichen Einrueckung: die Schluessel der obersten Ebene.
    # Mit r"^\s*" wuerden die verschachtelten Schluessel der Typ-Dicts
    # ("device_class", "unit", "max_value", ...) als Typen mitgezaehlt.
    return set(re.findall(r'^    "(\w+)"', m.group(1), re.M))


def yaml_entities(root):
    """Instanziierte ups_hid-Entities aus der Geraete-YAML.

    Zeilenbasiert statt per YAML-Parser: die Datei enthaelt !secret-Tags, an
    denen ein Standardparser scheitert, und PyYAML ist keine Voraussetzung
    dieses Repos. Faellt das Muster aus, meldet check() eine leere Extraktion.
    """
    text = _read(root, "eaton-ellipse-eco.yaml")
    if text is None:
        return None
    found, platform, in_item, is_ups_hid = set(), None, False, False
    for line in text.splitlines():
        if re.match(r"^[a-z_]+:\s*$", line):
            platform = line.split(":", 1)[0]
            in_item = False
            continue
        if platform not in PLATFORM_TABLES:
            continue
        if re.match(r"^\s+-\s", line):
            in_item = True
            is_ups_hid = "platform: ups_hid" in line
            continue
        if in_item and "platform: ups_hid" in line:
            is_ups_hid = True
        m = re.match(r"^\s+type:\s*(\w+)\s*$", line)
        if m and in_item and is_ups_hid:
            found.add(f"{platform}:{m.group(1)}")
    return found


def eaton_report_ids(root):
    """Report-IDs, die protocol_eaton.cpp tatsaechlich liest (ohne Kommentare)."""
    cpp = _read(root, "esphome-components", "components", "ups_hid", "protocol_eaton.cpp")
    hdr = _read(root, "esphome-components", "components", "ups_hid", "protocol_eaton.h")
    if cpp is None or hdr is None:
        return None
    constants = {
        name: int(val, 16)
        for name, val in re.findall(
            r"static\s+const\s+uint8_t\s+(\w+)\s*=\s*(0x[0-9a-fA-F]+)\s*;", hdr)
    }
    used = re.findall(r"read_hid_report\(\s*(\w+)", strip_block_comments(cpp))
    return {constants[name] for name in used if name in constants}


def check(root, table_path):
    root = pathlib.Path(root)
    problems = []
    rows, form_problems = load_table(pathlib.Path(table_path))
    problems += form_problems

    bad_report_id_lines = set()
    for r in rows:
        if r.status not in STATUS_VALUES:
            problems.append(f"Zeile {r.lineno}: unbekannter status '{r.status}'")
        if r.status != "exportiert" and r.begruendung == EMPTY:
            problems.append(f"Zeile {r.lineno}: status '{r.status}' ohne begruendung")
        if r.begruendung == SKELETON_PLACEHOLDER:
            problems.append(
                f"Zeile {r.lineno}: Platzhalter-Begruendung aus dem Skelett -- "
                f"Zeile wurde nie zugeordnet")
        if r.status == "exportiert" and r.nut_var == EMPTY and r.esphome_entity == EMPTY:
            problems.append(
                f"Zeile {r.lineno}: status 'exportiert', aber keine Ausgabeflaeche")
        if r.report_id != EMPTY and not REPORT_ID_RE.match(r.report_id):
            problems.append(
                f"Zeile {r.lineno}: report_id '{r.report_id}' ist weder '{EMPTY}' noch "
                f"0x gefolgt von Hexziffern")
            bad_report_id_lines.add(r.lineno)

    for column, getter in (("nut_var", lambda r: r.nut_var),
                           ("esphome_entity", lambda r: r.esphome_entity)):
        counts = Counter(getter(r) for r in rows if getter(r) != EMPTY)
        for value, count in counts.items():
            if count > 1:
                problems.append(f"{column} '{value}' steht mehrfach in der Tabelle ({count}x)")

    sources = {
        "NUT-Whitelist": nut_whitelist(root),
        "get_ups_var": nut_handled(root),
        "YAML-Entities": yaml_entities(root),
        "Eaton-Report-IDs": eaton_report_ids(root),
    }
    for platform in PLATFORM_TABLES:
        sources[f"{platform}-Typen"] = platform_types(root, platform)

    # Selbstschutz: ein verrottetes Muster darf nicht still durchlaufen.
    for name, value in sources.items():
        if value is None:
            problems.append(f"Quelle '{name}': Datei fehlt")
        elif not value:
            problems.append(f"Quelle '{name}': keine Eintraege gefunden -- Muster pruefen")
    if any(v is None or not v for v in sources.values()):
        return problems

    whitelist = sources["NUT-Whitelist"]
    handled = sources["get_ups_var"]
    entities = sources["YAML-Entities"]
    report_ids = sources["Eaton-Report-IDs"]

    for r in rows:
        # Die Whitelist- und get_ups_var-Pflicht gilt nur bei status
        # "exportiert". Bei "offen"/"ausgelassen" dokumentiert nut_var, welcher
        # NUT-Variable die Usage entspraeche -- ohne zu verlangen, dass sie
        # tatsaechlich exportiert wird. Sonst erzeugen bewusst nie exportierte
        # Variablen (z.B. ups.timer.shutdown, die zwoelf outlet.*) dauerhafte
        # Falschmeldungen, und die Zuordnung Usage -> NUT-Variable landet in
        # Prosa statt in der Spalte. Wer diese Bedingung entfernt, um die
        # Pruefung zu "verschaerfen", baut genau diesen Ausfallmodus wieder
        # ein. Die Rueckrichtung -- jeder Whitelist-Eintrag braucht eine
        # Zeile -- bleibt unten unveraendert in Kraft.
        if r.nut_var != EMPTY and r.status == "exportiert":
            if r.nut_var not in whitelist:
                problems.append(
                    f"Zeile {r.lineno}: nut_var '{r.nut_var}' fehlt in der Whitelist "
                    f"in nut_server.cpp")
            if r.nut_var not in handled:
                problems.append(
                    f"Zeile {r.lineno}: nut_var '{r.nut_var}' wird in get_ups_var() "
                    f"nicht behandelt")
        if r.esphome_entity != EMPTY:
            platform, _, entity_type = r.esphome_entity.partition(":")
            if platform not in PLATFORM_TABLES:
                problems.append(
                    f"Zeile {r.lineno}: unbekannte Plattform '{platform}'")
            elif entity_type not in sources[f"{platform}-Typen"]:
                problems.append(
                    f"Zeile {r.lineno}: Typ '{entity_type}' fehlt in "
                    f"{PLATFORM_TABLES[platform][0]}")
            elif r.esphome_entity not in entities:
                problems.append(
                    f"Zeile {r.lineno}: '{r.esphome_entity}' ist in "
                    f"eaton-ellipse-eco.yaml nicht instanziiert")
        if (r.status == "exportiert" and r.report_id != EMPTY
                and r.lineno not in bad_report_id_lines):
            if int(r.report_id, 16) not in report_ids:
                problems.append(
                    f"Zeile {r.lineno}: Report {r.report_id} wird in "
                    f"protocol_eaton.cpp nicht gelesen")

    table_vars = {r.nut_var for r in rows}
    for var in sorted(whitelist - table_vars):
        problems.append(
            f"Whitelist-Eintrag '{var}' hat keine Zeile in der Deckungstabelle")

    table_entities = {r.esphome_entity for r in rows}
    for entity in sorted(entities - table_entities):
        problems.append(
            f"Entity '{entity}' aus eaton-ellipse-eco.yaml hat keine Zeile in "
            f"der Deckungstabelle")

    return problems


def main():
    here = pathlib.Path(__file__).resolve().parent
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--root", default=str(here.parent))
    ap.add_argument("--table",
                    default=str(here / "fixtures" / "hid-coverage-eaton-ellipse-eco.tsv"))
    args = ap.parse_args()

    problems = check(args.root, args.table)
    for p in problems:
        print(f"FAIL - {p}")
    if problems:
        print(f"\n{len(problems)} Verstoss/Verstoesse gefunden.")
        return 1
    print("ok   - Deckungstabelle und Quellcode stimmen ueberein")
    return 0


if __name__ == "__main__":
    sys.exit(main())
