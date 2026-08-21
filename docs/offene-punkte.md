# Offene Punkte — HID-Deckungsabgleich

**Stand:** 2026-08-21, Commit `417f857`

Diese Datei listet, was am Deckungsabgleich noch offen ist. Der ausführliche Plan mit den
Arbeitsschritten je Task steht in
[`docs/superpowers/plans/2026-08-21-hid-deckungsabgleich.md`](superpowers/plans/2026-08-21-hid-deckungsabgleich.md),
die Anforderungen in der zugehörigen Spec, der Ist-Zustand der Variablen in
[`docs/nut-variablen-abgleich.md`](nut-variablen-abgleich.md).

## Wo wir stehen

Das Gerät bietet laut Report-Deskriptor **94 Usages** an. Davon kommen **29** im NUT-Server
oder als ESPHome-Entity an. Die übrigen 65 sind nicht mehr unbekannt, sondern in
`tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` einzeln begründet — 55 als `offen`,
33 als bewusst `ausgelassen`.

Der Abgleich läuft ohne Gerät:

```bash
./tests/hid_coverage_test.sh
```

Er ist derzeit **rot mit fünf Befunden**. Das ist der Sollzustand: die fünf Befunde *sind*
die Arbeitsliste.

## Die fünf offenen Befunde des Prüfers

| Befund | Zuständiger Task |
|---|---|
| Report `0x0D` wird nicht über eine Konstante gelesen | Task 6 |
| `sensor:output_voltage_nominal` nicht in der YAML instanziiert | Task 8 |
| `number:start` nicht in der YAML instanziiert | Task 8 |
| `text_sensor:battery_status` nicht in der YAML instanziiert | Task 8 |
| Report `0x22` nur Schreibpfad, wird nie zurückgelesen | Task 8b |

## Offene Tasks

### Task 6 — `input.frequency` heißt falsch
Der Wert kommt aus Report `0x0D`, den der Deskriptor als `UPS.Flow.ConfigFrequency` führt:
die **Nennfrequenz**, nicht die gemessene Eingangsfrequenz. NUT nennt das
`output.frequency.nominal`. Dieselbe Fehlerklasse wie Commit `5c2cbe8`, wo „Output Frequency"
fälschlich „Input Frequency" hieß — jener Fix war unvollständig.

### Task 7 — Karteileichen in der NUT-Whitelist
Sieben Einträge stehen in `nut_server.cpp:475`, erscheinen aber nie in der Ausgabe:
`battery.voltage`, `battery.voltage.nominal`, `input.voltage.nominal`, `battery.runtime.low`,
`battery.mfr.date`, `input.sensitivity`, `ups.power.nominal`. Je Eintrag entscheiden: lesen
oder mit Begründung entfernen. **Vorsicht:** Die Whitelist gilt für alle Protokolle, nicht nur
für Eaton.

### Task 8 — Fehlende Entities in der Geräte-YAML
`sensor.py` kennt 22 Typen, `eaton-ellipse-eco.yaml` instanziiert 12. Drei davon liefert das
Gerät nachweislich und sie fehlen (siehe Befundtabelle oben).

### Task 8a — Längenprüfungen gegen den Deskriptor
Zwei `parse_*_report`-Funktionen prüfen weniger Bytes, als sie danach lesen:

- Report `0x01` prüft auf 3 Byte, liest `data[3]` — **Lesezugriff hinter dem Puffer**.
  Der Deskriptor sagt 4 Byte.
- Report `0x06` prüft auf 5 statt 6 Byte — das oberste Laufzeitbyte fehlt.

Dieselbe Fehlerklasse wie die vier Defekte aus `8dabc47`, diesmal vor dem Schaden gefunden.

### Task 8b — Report `0x22` zurücklesen
`RemainingCapacityLimitSetting` ist heute reiner Schreibpfad. Gelesen wird die Schwelle aus
Report `0x08`. Solange beide denselben Wert führen, fällt eine Abweichung nicht auf.

### Task 9 — Abschluss
Doku fortschreiben, Schlussstand am Gerät erheben, Upstream-Kandidaten notieren.

### Task 10 — `binary_sensor:on_battery` kann nie `true` werden
Geprüft an `ups_hid.cpp:352-356`.

### Task 11 — `binary_sensor:charging` hat keinen Zweig
`binary_sensor.py:37` deklariert den Typ, `constants_ups.h:210` kennt das Enum, aber
`update_sensors()` behandelt ihn nicht. Dieselbe Fehlerklasse wie seinerzeit
`battery_charge_low`.

### Task 12 — Tote Begründung für die ausgelassenen Timer
`EatonProtocol::read_missing_dynamic_values()` wird nirgends aufgerufen. Damit ist die
Begründung, mit der `nut-variablen-abgleich.md` das Auslassen von `ups.timer.*` rechtfertigt,
toter Code — die Begründung selbst gehört überprüft.

## Erledigt

- **Task 1** — Deskriptor erhoben, aber **auf anderem Weg**: `tools/collect-hid-rdesc.sh` am
  Linux-Rechner über debugfs, 909 Byte. Die Erhebung über `GET_DESCRIPTOR(0x22)` vom ESP32
  aus bleibt **ungelöst** — siehe Warnung unten.
- **Task 2** — Deskriptor-Parser (`tools/parse-hid-rdesc.py`), inklusive Instanzindizes in
  NUT-Schreibweise (`Outlet.[2].OutletID`).
- **Task 3** — Deckungsprüfer (`tests/hid_coverage.py`), 16 Selbsttestfälle.
- **Task 4** — Deckungstabelle, 114 Zeilen.
- **Task 5** — **entfällt.** Der Deskriptor deklariert keine `ConfigActivePower`; die eigene
  Vorbedingung des Tasks ist nie erfüllt. Der auskommentierte Lesezweig hätte nie funktioniert.

## Warnung: Task 1 nicht blind wiederholen

Drei Anläufe, zwei Geräteabstürze. Der zweite Absturz ist **nicht** aufgeklärt. Ursache des
ersten: `get_report_descriptor()` gab bei Zeitüberschreitung einen noch laufenden USB-Transfer
frei, `assert()` in `hcd_urb_dequeue()` (`hcd_dwc.c:2661`). Vor einem vierten Versuch ist die
Architekturfrage zu klären — der Abruf hängt in `detect_protocol()` während `setup()`.

Einzelheiten in [`ARBEITSSTAND.md`](../ARBEITSSTAND.md), Abschnitt „HID-Deckungsabgleich".
Der Wegwerf-Zweig `spike/hid-report-descriptor` in `esphome-components` bleibt zum Nachlesen
liegen.

## Zurückgestellt, ohne Task

- **`tools/nut-vars.py`** hat den Host fest verdrahtet (`192.168.4.187`) und meldet Fehler als
  Traceback. Tragbar für ein handgeführtes Werkzeug, aber es ist ab Task 7 das
  Abnahmeinstrument.
- **Upstream-Befund 5:** `get_string_descriptor()` (`transport_esp32.cpp:300`) hat denselben
  Eigentumsfehler wie der behobene `get_report_descriptor()` — er löst nur nie aus, weil
  String-Deskriptoren klein sind und sofort beantwortet werden.
- **Vollständige Parser-Verifikation:** Falls die USV ohnehin einmal an einem Linux-Rechner
  hängt, wäre `sudo usbhid-ups -DDDDD -a <name>` wertvoll. Es gibt NUTs eigenen geparsten
  HID-Pfadbaum aus; damit ließen sich alle 94 Usage-Pfade gegen einen erprobten Parser halten
  statt nur stichprobenartig. Kein Grund, dafür allein umzustecken.
