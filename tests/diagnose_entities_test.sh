#!/usr/bin/env bash
# Klassifizierung aller Diagnose-Entities gegen eaton-ellipse-eco.yaml (Phase 1,
# Plan 03, Aufgabe 2). Prueft acht Aussagen ueber entity_category, state_class
# und device_class -- ohne Docker, ohne Geraet, in unter einer Sekunde.
#
# Hintergrund: Ohne state_class laeuft die HA-Langzeitstatistik nicht -- das ist
# die Stelle, an der der ganze Beobachtbarkeitsstrang steht oder faellt (DIAG-06).
# Eine entfernte oder umbenannte Bestandsentity risse eine Luecke in die
# HA-Historie, die sich nachtraeglich nicht schliessen liesse (D-12).
#
# Optionaler erster Parameter: Pfad zur zu pruefenden YAML-Datei (absolut oder
# relativ zum Aufrufverzeichnis). Default: eaton-ellipse-eco.yaml im Projektwurzel.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
YAML_PATH="${1:-${ROOT}/eaton-ellipse-eco.yaml}"

if [[ ! -f "$YAML_PATH" ]]; then
  echo "FAIL - YAML-Datei fehlt: ${YAML_PATH}" >&2
  exit 1
fi

python3 - "$YAML_PATH" <<'PY'
import sys
import yaml

yaml_path = sys.argv[1]
failures = 0


def ok(msg):
    print(f"ok   - {msg}")


def fail(msg):
    global failures
    print(f"FAIL - {msg}")
    failures += 1


# !secret ist in diesem Projekt ein Platzhalter-Tag fuer Zugangsdaten -- fuer die
# reine Struktur-/Klassifizierungspruefung genuegt ein fester Ersatzwert, es wird
# nichts Echtes gebraucht.
def secret_constructor(loader, node):
    return "SECRET_PLACEHOLDER"


yaml.SafeLoader.add_constructor("!secret", secret_constructor)

with open(yaml_path, "r", encoding="utf-8") as fh:
    config = yaml.safe_load(fh)

# Diagnose-Entities dieser Phase: Bestand (aus 01-01/vor Phase 1) + neu (01-02/01-03).
DIAG_ENTITIES = {
    # Bestand
    "Sekunden seit letztem Lesezyklus",
    "USB Devices",
    "Freier interner Heap",
    "USB Recovery Cycles",
    "USB Recovery Reboots",
    "USB State",
    "Letzte Erholung",
    "USB Recovery Given Up",
    # Neu (01-02)
    "Erholungsfehler Stufe 1",
    "Erholungsfehler Stufe 2",
    "Erholungsfehler Stufe 4",
    "Letzter Erholungsgrund",
    # Neu (01-03)
    "Letzter erfolgreicher Lesezyklus",
    "Reset Reason",
    "Heap Free",
    "Heap Max Block",
    "Heap Min Free",
    "Heap Fragmentation",
    "Loop Time",
}

# Alle Entities einsammeln, ueber sensor:/binary_sensor:/text_sensor: hinweg.
# platform: debug hat keinen eigenen "name:"/"type:" auf oberster Ebene -- jeder
# Unterschluessel (reset_reason, free, block, ...) ist selbst ein Eintrag mit
# eigenem name:/entity_category:/state_class:/device_class:.
entities_by_name = {}
debug_subentries = []  # (block, subkey, dict) -- fuer Pruefung 3

DEBUG_SUBKEYS = {"reset_reason", "free", "block", "min_free", "fragmentation", "loop_time"}

for block in ("sensor", "binary_sensor", "text_sensor"):
    for item in config.get(block, []) or []:
        if not isinstance(item, dict):
            continue
        platform = item.get("platform")
        if platform == "debug":
            for subkey, subval in item.items():
                if subkey == "platform" or subkey not in DEBUG_SUBKEYS:
                    continue
                if not isinstance(subval, dict):
                    continue
                debug_subentries.append((block, subkey, subval))
                name = subval.get("name")
                if name:
                    entities_by_name[name] = {
                        "block": block,
                        "platform": "debug",
                        "type": subkey,
                        "entity_category": subval.get("entity_category"),
                        "state_class": subval.get("state_class"),
                        "device_class": subval.get("device_class"),
                    }
        else:
            name = item.get("name")
            if name:
                entities_by_name[name] = {
                    "block": block,
                    "platform": platform,
                    "type": item.get("type"),
                    "entity_category": item.get("entity_category"),
                    "state_class": item.get("state_class"),
                    "device_class": item.get("device_class"),
                }

# Pruefung 1: jede Entity aus DIAG_ENTITIES traegt entity_category: diagnostic.
missing_or_wrong = []
for name in sorted(DIAG_ENTITIES):
    rec = entities_by_name.get(name)
    if rec is None:
        missing_or_wrong.append(f"'{name}' nicht in der YAML gefunden")
    elif rec["entity_category"] != "diagnostic":
        missing_or_wrong.append(
            f"'{name}' hat entity_category={rec['entity_category']!r} statt 'diagnostic'"
        )
if missing_or_wrong:
    for m in missing_or_wrong:
        fail(f"Pruefung 1 (entity_category): {m}")
else:
    ok("Pruefung 1: alle Diagnose-Entities tragen entity_category: diagnostic")

# Pruefung 2: jede numerische Diagnose-Entity traegt state_class in der YAML oder
# stammt aus der ups_hid-Plattform (deren Typtabelle sie setzt). device_class:
# timestamp-Entities sind kein Messwert im Sinne der Langzeitstatistik und deshalb
# ausgenommen (siehe Pruefung 5).
violations = []
for name in sorted(DIAG_ENTITIES):
    rec = entities_by_name.get(name)
    if rec is None or rec["block"] != "sensor":
        continue  # nur numerische sensor:-Entities, text_sensor gehoert zu Pruefung 4
    if rec.get("device_class") == "timestamp":
        continue  # Pruefung 5 deckt diese Entity gesondert ab
    if rec.get("state_class"):
        continue
    if rec["platform"] == "ups_hid":
        continue  # Typtabelle in sensor.py setzt state_class programmatisch
    violations.append(f"'{name}' (platform={rec['platform']}) hat weder state_class noch platform: ups_hid")
if violations:
    for v in violations:
        fail(f"Pruefung 2 (state_class): {v}")
else:
    ok("Pruefung 2: alle numerischen Diagnose-Entities tragen state_class oder stammen aus ups_hid")

# Pruefung 3: jede platform: debug-Entity traegt entity_category: diagnostic in
# jedem ihrer Unterschluessel.
if not debug_subentries:
    fail("Pruefung 3 (debug entity_category): keine platform: debug-Eintraege gefunden")
else:
    violations = [
        f"{block}/{subkey} hat entity_category={subval.get('entity_category')!r} statt 'diagnostic'"
        for block, subkey, subval in debug_subentries
        if subval.get("entity_category") != "diagnostic"
    ]
    if violations:
        for v in violations:
            fail(f"Pruefung 3 (debug entity_category): {v}")
    else:
        ok("Pruefung 3: jede platform: debug-Entity traegt entity_category: diagnostic")

# Pruefung 4: kein text_sensor-Eintrag traegt ein anderes device_class als
# timestamp oder date.
violations = []
for item in config.get("text_sensor", []) or []:
    if not isinstance(item, dict):
        continue
    if item.get("platform") == "debug":
        for subkey, subval in item.items():
            if subkey == "platform" or not isinstance(subval, dict):
                continue
            dc = subval.get("device_class")
            if dc not in (None, "timestamp", "date"):
                violations.append(f"platform: debug/{subkey} hat device_class={dc!r}")
    else:
        dc = item.get("device_class")
        if dc not in (None, "timestamp", "date"):
            violations.append(f"'{item.get('name')}' hat device_class={dc!r}")
if violations:
    for v in violations:
        fail(f"Pruefung 4 (text_sensor device_class): {v}")
else:
    ok("Pruefung 4: kein text_sensor traegt ein device_class ausser timestamp/date")

# Pruefung 5: "Letzter erfolgreicher Lesezyklus" traegt device_class: timestamp
# und kein state_class.
rec = entities_by_name.get("Letzter erfolgreicher Lesezyklus")
if rec is None:
    fail("Pruefung 5: 'Letzter erfolgreicher Lesezyklus' nicht gefunden")
elif rec.get("device_class") != "timestamp":
    fail(f"Pruefung 5: device_class={rec.get('device_class')!r} statt 'timestamp'")
elif rec.get("state_class"):
    fail(f"Pruefung 5: traegt zusaetzlich state_class={rec.get('state_class')!r}")
else:
    ok("Pruefung 5: 'Letzter erfolgreicher Lesezyklus' traegt device_class: timestamp, kein state_class")

# Pruefung 6: seconds_since_last_read ist weiterhin genau einmal vorhanden (D-12).
count = sum(
    1
    for item in config.get("sensor", []) or []
    if isinstance(item, dict) and item.get("type") == "seconds_since_last_read"
)
if count == 1:
    ok("Pruefung 6: seconds_since_last_read genau einmal vorhanden (D-12)")
else:
    fail(f"Pruefung 6: seconds_since_last_read {count}x vorhanden statt 1x")

# Pruefung 7: recovery_errors_stage1/2/4 je genau einmal, recovery_errors_stage3
# kommt nicht vor.
types = [
    item.get("type")
    for item in config.get("sensor", []) or []
    if isinstance(item, dict)
]
violations = []
for stage in (1, 2, 4):
    n = types.count(f"recovery_errors_stage{stage}")
    if n != 1:
        violations.append(f"recovery_errors_stage{stage} {n}x vorhanden statt 1x")
if types.count("recovery_errors_stage3") != 0:
    violations.append("recovery_errors_stage3 ist vorhanden, obwohl Stufe 3 nicht gebaut wird")
if violations:
    for v in violations:
        fail(f"Pruefung 7 (recovery_errors_stage): {v}")
else:
    ok("Pruefung 7: recovery_errors_stage1/2/4 je einmal, stage3 fehlt")

# Pruefung 8: last_recovery_reason genau einmal vorhanden, kein device_class.
matches = [
    item
    for item in config.get("text_sensor", []) or []
    if isinstance(item, dict) and item.get("type") == "last_recovery_reason"
]
if len(matches) != 1:
    fail(f"Pruefung 8: last_recovery_reason {len(matches)}x vorhanden statt 1x")
elif matches[0].get("device_class") is not None:
    fail(f"Pruefung 8: last_recovery_reason hat device_class={matches[0].get('device_class')!r}")
else:
    ok("Pruefung 8: last_recovery_reason genau einmal, kein device_class")

if failures:
    print(f"\n{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("\nAlle Pruefungen bestanden.")
PY
