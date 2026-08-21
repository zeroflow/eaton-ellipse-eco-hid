#!/usr/bin/env bash
# Prueft den Deckungspruefer selbst: jeder synthetische Baum enthaelt genau
# einen bekannten Verstoss, und der Pruefer muss genau den melden.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECKER="${ROOT}/tests/hid_coverage.py"

if [[ ! -f "$CHECKER" ]]; then
  echo "FAIL - Pruefer fehlt: ${CHECKER}"
  exit 1
fi

python3 - "$CHECKER" <<'PY'
import importlib.util, pathlib, sys, tempfile

spec = importlib.util.spec_from_file_location("cov", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

failures = 0
def check(name, ok, detail=""):
    global failures
    if ok:
        print(f"ok   - {name}")
    else:
        print(f"FAIL - {name}{': ' + detail if detail else ''}")
        failures += 1

HEADER = "# hid_usage\treport_id\tups_hid_field\tnut_var\tesphome_entity\tstatus\tbegruendung\n"

NUT_CPP = '''
void NutServerComponent::handle_list_var(NutClient &client, const std::string &args) {
  std::vector<std::string> variables = {
    "battery.charge", "input.voltage"
  };
}
std::string NutServerComponent::get_ups_var(const std::string &var_name) {
  if (var_name == "battery.charge") return "100";
  if (var_name == "input.voltage") return "230.0";
  return "";
}
'''

SENSOR_PY = '''
SENSOR_TYPES = {
    "battery_level": {},
    "input_voltage": {},
    "output_voltage": {},
}
'''
# "output_voltage" steht bewusst NICHT in YAML weiter unten: nur so laesst sich
# der Zweig "Typ existiert, ist aber nicht instanziiert" ueberhaupt ausloesen.

EATON_CPP = '''
bool EatonProtocol::read_data(UpsData &data) {
  HidReport a;
  if (read_hid_report(BATTERY_RUNTIME_REPORT_ID, a)) { }
  /* auskommentiert, zaehlt nicht:
  if (read_hid_report(REALPOWER_NOMINAL_REPORT_ID, b)) { }
  */
  return true;
}
'''

EATON_H = '''
  static const uint8_t BATTERY_RUNTIME_REPORT_ID = 0x06;
  static const uint8_t REALPOWER_NOMINAL_REPORT_ID = 0x18;
'''

YAML = '''sensor:
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: battery_level
    name: "Battery Charge"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: input_voltage
    name: "Input Voltage"
'''

def build(tmp, table_body, yaml=YAML, nut=NUT_CPP, sensor=SENSOR_PY,
          eaton_cpp=EATON_CPP, eaton_h=EATON_H):
    root = pathlib.Path(tmp)
    ups = root / "esphome-components" / "components" / "ups_hid"
    nut_dir = root / "esphome-components" / "components" / "nut_server"
    ups.mkdir(parents=True); nut_dir.mkdir(parents=True)
    (nut_dir / "nut_server.cpp").write_text(nut)
    (ups / "sensor.py").write_text(sensor)
    (ups / "binary_sensor.py").write_text("BINARY_SENSOR_TYPES = {\n    \"online\": {},\n}\n")
    (ups / "text_sensor.py").write_text("TEXT_SENSOR_TYPES = [\n    \"model\",\n]\n")
    (ups / "number.py").write_text("NUMBER_TYPES = {\n    \"shutdown\": {},\n}\n")
    (ups / "protocol_eaton.cpp").write_text(eaton_cpp)
    (ups / "protocol_eaton.h").write_text(eaton_h)
    (root / "eaton-ellipse-eco.yaml").write_text(yaml)
    table = root / "table.tsv"
    table.write_text(HEADER + table_body)
    return root, table

GOOD = (
    "UPS.PowerSummary.RemainingCapacity\t0x06\tbattery.level\tbattery.charge\tsensor:battery_level\texportiert\t-\n"
    "UPS.Input.Voltage\t0x06\tpower.input_voltage\tinput.voltage\tsensor:input_voltage\texportiert\t-\n"
)

cases = [
    ("saubere Tabelle meldet nichts", GOOD, None),
    ("unbekannter status",
     GOOD + "UPS.X\t0x06\t-\t-\t-\tvielleicht\tirgendwas\n", "status"),
    ("fehlende Begruendung",
     GOOD + "UPS.X\t0x06\t-\t-\t-\toffen\t-\n", "begruendung"),
    ("falsche Spaltenzahl",
     GOOD + "UPS.X\t0x06\t-\t-\toffen\tzu wenig Spalten\n", "Spalten"),
    ("nut_var nicht in der Whitelist",
     GOOD + "UPS.X\t0x06\t-\tups.erfunden\t-\texportiert\t-\n", "ups.erfunden"),
    # Ruling zu Task 4 (Nacharbeit): die Whitelist-/get_ups_var-Pflicht fuer
    # nut_var gilt nur noch bei status "exportiert" (siehe Kommentar in
    # hid_coverage.py:check()). Zwei Faelle, die genau diese Bedingung an
    # derselben Variable in beide Richtungen pruefen.
    ("nut_var bei 'ausgelassen' ohne Whitelist-Eintrag meldet nichts",
     GOOD + "UPS.Z\t0x06\t-\tups.erfunden.z\t-\tausgelassen\tnur dokumentiert, nie exportiert\n", None),
    ("nut_var bei 'exportiert' ohne Whitelist-Eintrag meldet weiterhin",
     GOOD + "UPS.Z\t0x06\t-\tups.erfunden.z\t-\texportiert\t-\n", "ups.erfunden.z"),
    # Zwei getrennte Faelle. Vorher stand hier einer mit einem Typ, den die
    # synthetische sensor.py gar nicht kennt: dann greift die frueherer elif-Stufe
    # "Typ fehlt in sensor.py", deren Meldung denselben Namen enthaelt -- der Fall
    # war gruen, ohne den Zweig zu pruefen, den sein Name versprach. Die Erwartung
    # ist jetzt an die Meldung gebunden, nicht an einen Typnamen.
    ("esphome_entity-Typ fehlt in sensor.py",
     GOOD + "UPS.X\t0x06\t-\t-\tsensor:battery_voltage\texportiert\t-\n", "fehlt in sensor.py"),
    ("esphome_entity nicht in der YAML instanziiert",
     GOOD + "UPS.X\t0x06\t-\t-\tsensor:output_voltage\texportiert\t-\n", "nicht instanziiert"),
    ("report_id wird nicht gelesen",
     GOOD + "UPS.X\t0x18\t-\t-\t-\texportiert\t-\n", "0x18"),
    ("exportiert ohne Ausgabeflaeche",
     GOOD + "UPS.X\t0x06\t-\t-\t-\texportiert\t-\n", "Ausgabeflaeche"),
    ("doppelte nut_var",
     GOOD + "UPS.Y\t0x06\t-\tbattery.charge\t-\texportiert\t-\n", "mehrfach"),
    # Ruling M: Spec schrieb frueher den Geviertstrich als Fuellzeichen vor,
    # der Pruefer erwartet ASCII '-'. Ein unlesbarer report_id-Wert darf nicht
    # in int(..., 16) krachen, sondern muss ein sauberes FAIL erzeugen.
    ("unlesbare report_id erzeugt FAIL statt Absturz",
     GOOD + "UPS.X\t—\t-\t-\t-\toffen\tunlesbare report_id\n", "report_id"),
    # Ruling N: das Skelett aus tools/parse-hid-rdesc.py schreibt den
    # Platzhalter "noch nicht zugeordnet" als Begruendung. Bleibt er stehen,
    # war die Zeile nie von Hand angefasst -- muss also durchfallen.
    ("platzhalter-begruendung aus dem skelett wird abgelehnt",
     GOOD + "UPS.X\t0x06\t-\t-\t-\toffen\tnoch nicht zugeordnet\n", "nie zugeordnet"),
]

for name, body, expect in cases:
    with tempfile.TemporaryDirectory() as tmp:
        root, table = build(tmp, body)
        problems = mod.check(root, table)
        if expect is None:
            check(name, not problems, "; ".join(problems))
        else:
            check(name, any(expect in p for p in problems),
                  f"erwartet '{expect}' in {problems}")

# Rueckrichtung: Whitelist-Eintrag ohne Zeile in der Tabelle
with tempfile.TemporaryDirectory() as tmp:
    body = ("UPS.PowerSummary.RemainingCapacity\t0x06\tbattery.level\tbattery.charge\t"
            "sensor:battery_level\texportiert\t-\n")
    root, table = build(tmp, body)
    problems = mod.check(root, table)
    check("Whitelist-Eintrag ohne Tabellenzeile",
          any("input.voltage" in p for p in problems), str(problems))

# Selbstschutz: verrottetes Muster darf nicht still durchlaufen
with tempfile.TemporaryDirectory() as tmp:
    root, table = build(tmp, GOOD, nut="void nichts() {}\n")
    problems = mod.check(root, table)
    check("leere Extraktion schlaegt fehl",
          any("keine" in p.lower() for p in problems), str(problems))

if failures:
    print(f"\n{failures} Fehler.")
    sys.exit(1)
print("\nok   - Pruefer meldet genau die eingebauten Verstoesse")
PY
