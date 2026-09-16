# NUT-Variablenabgleich (Task 7)

Vergleich der `upsc`-Ausgabe des ESP32 gegen den bestehenden NUT-Server, der dieselbe
Eaton Ellipse ECO 1200 per `usbhid-ups` (Treiber `MGE HID 1.46`) ausliest.

**Fortgeschrieben:** 2026-08-26, Plan 02-05 (`02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe`,
Commit-Basis `1ed5868`) — D-08-Korrektur zu `battery.charge.low` (siehe unten). Die
Zusammenfassungstabelle, die Rohausgabe und alle anderen Zeilen bleiben die datierte Aufnahme vom
2026-08-21 und wurden nicht neu erhoben.

| | Anzahl |
|---|---|
| Referenz (bestehender NUT-Server) | 41 |
| ESP32 nach diesem Abgleich | 25 |
| davon aus der Referenz abgedeckt | 23 |
| aus der Referenz offen | 18 |
| zusätzlich, nicht in der Referenz | 2 |

Vor diesem Abgleich lieferte der ESP32 11 Variablen. Aufgenommen wurden alle, für die
`ups_hid` bereits Daten hält — das ist die Vorgabe aus R5 der Spec.

Erhebung: `LIST VAR eaton` gegen `192.168.4.187:3493`, Firmware `build_time_str
2026-08-21 12:24:05 +0000`. Rohausgabe unten.

---

## Abgedeckt, Wert identisch

`battery.charge` · `battery.runtime` · `device.mfr` · `device.model` ·
`device.serial` · `device.type` · `input.transfer.high` · `input.transfer.low` ·
`output.voltage` · `ups.delay.shutdown` · `ups.delay.start` · `ups.firmware` · `ups.mfr` ·
`ups.model` · `ups.productid` · `ups.serial` · `ups.status` · `ups.vendorid`

> **Nachtrag Phase 6 (2026-09-16, Plan 06-03, P-11/D-10):** `ups.delay.shutdown`/
> `ups.delay.start` tragen seither eine andere Semantik als hier erhoben (2026-08-21)
> beschrieben. Statt eines von der USV zurückgelesenen (und damals per NUT-Vorgabe
> ersetzten) Werts sind es jetzt die ESP-lokalen Sollwerte, die `shutdown_return`
> schreiben würde (`ups.delay.shutdown "60"` mit dem D-01-Default) — deckt sich mit der
> NUT-Treibersemantik in `mge-hid.c` (`HU_FLAG_ABSENT`). Der tatsächliche Countdown-
> Readback steht jetzt unter `ups.timer.shutdown`/`ups.timer.start` (`"-1"` = kein
> Countdown), siehe die beiden Nachträge weiter unten. Zusätzlich trägt `ups.status` das
> Präfix `FSD`, solange der Countdown läuft (D-10) — in dieser Rohausgabe vom 2026-08-21
> noch nicht der Fall, weil `shutdown.return` damals gar nicht existierte.

## Abgedeckt, Wert weicht ab

> **Korrektur (D-08, Plan 02-05):** Der Eintrag zur Battery-Ladeschwelle stand bis 2026-08-26 oben
> unter „Wert identisch", weil beide Seiten denselben Zahlenwert melden. Das war falsch abgelegt —
> es sind zwei verschiedene Reports, keine identische Quelle. Die Zeile steht jetzt hier, siehe die
> letzte Tabellenzeile.

| Variable | Referenz | ESP32 | Grund |
|---|---|---|---|
| `ups.load` | 6 | 7 | Momentanwert, keine Abweichung der Sache nach |
| `output.voltage.nominal` | 230 | 230.0 | Formatierung: `format_nut_value()` gibt Fließkommawerte mit einer Nachkommastelle aus |
| `battery.type` | PbAc | PbAcid | `ups_hid` normalisiert die Chemiebezeichnung bewusst auf die NUT-Kennung (`constants_ups.h:110`); `usbhid-ups` reicht den USB-Deskriptor roh durch |
| `ups.beeper.status` | disabled | enabled | Kein Zuordnungsfehler. Der Rohwert von Report `0x1f` ist `0x02`, und die Zuordnung 1=disabled / 2=enabled / 3=muted entspricht der NUT-Konvention. Die Referenzaufnahme ist älter als der aktuelle Gerätezustand |
| `battery.charge.low` | 20 (Report `0x22`) | 20 (Report `0x08`) | Vergleich zweier verschiedener Reports, kein Zufall (D-08, umgezogen aus „Wert identisch"): die Referenz (`usbhid-ups`) liest `0x22`, dieses Projekt liest `0x08` — beide melden denselben Wert. Das ist die stärkste vorhandene Gegenprobe zur Registerfrage aus D-05 (`02-CONTEXT.md`), **aber eine Gegenprobe, kein Beweis gemeinsamer Herkunft**: es sind zwei unabhängige Register, die heute übereinstimmen und morgen auseinanderlaufen könnten. Bestätigt am Gerät (Plan 02-04, 2026-08-26): Report `0x22` antwortet, `sensor:battery_charge_low_setting` = 20 %, `sensor:battery_charge_low_delta` = 0 % über 75 aufeinanderfolgende Lesezyklen, siehe `docs/hid-robustheit/geraetedurchgang-befund.md#hid-01-verdikt-zu-report-0x22` |

## Zusätzlich, nicht in der Referenz

| Variable | ESP32 | Anmerkung |
|---|---|---|
| `input.voltage` | 230.0 | `usbhid-ups` exportiert für dieses Modell keine Eingangsspannung. Nachtrag: auch das ist kein Messwert — bei gesetztem `ACPresent`-Bit setzt `parse_present_status_report()` die konfigurierte `fallback_nominal_voltage` (`protocol_eaton.cpp:441`), keine gemessene Spannung |
| `input.frequency` | 50.0 | dito. Nachtrag: laut Deskriptor ist das kein Messwert, sondern `UPS.Flow.ConfigFrequency` — die Nennfrequenz, die `usbhid-ups` als `output.frequency.nominal` führt |

---

## Offen: 18 Variablen aus der Referenz

### Ohne Entsprechung im Datenmodell von `ups_hid` (15)

```
outlet.desc      outlet.id        outlet.power     outlet.switchable
outlet.1.desc    outlet.1.id      outlet.1.status  outlet.1.switchable
outlet.2.desc    outlet.2.id      outlet.2.status  outlet.2.switchable
output.frequency.nominal          ups.power.nominal
ups.realpower
```

> **Nachtrag aus dem Deskriptor-Abgleich.** Die Begründungen in diesem Abschnitt sind zum
> Teil widerlegt, seit der Report-Deskriptor des Geräts vorliegt. Der Abschnitt bleibt als
> Aufnahme des damaligen Stands stehen; maßgeblich ist [Deskriptor-Abgleich](#deskriptor-abgleich)
> weiter unten.

Die PowerShare-Ausgänge der Ellipse ECO haben in `data_power.h` / `data_config.h` keine
Entsprechung — es gibt kein Outlet-Konzept. ~~Eine Abbildung bräuchte eine neue Struktur im
Datenmodell plus die zugehörigen HID-Reports.~~ Die Reports sind da: der Deskriptor
deklariert 21 Outlet-Usages in den Reports `0x02`, `0x0B`, `0x0C`, `0x0F`, `0x11`, `0x16`
und `0x19`, darunter `OutletID`, `FlowID`, `ConfigApparentPower`, `PresentStatus.Present` /
`.Switchable` / `.SwitchOnOff` und `ECOControl`. Es fehlt allein die Struktur in `ups_hid`.

`ups.realpower` (Momentanwirkleistung) ist nicht vorgesehen; `data_power.h:24` kennt nur
`realpower_nominal`. `ups.power.nominal` hätte mit `apparent_power_nominal` ein Feld, das
aber vom Eaton-Protokoll nicht befüllt wird — ~~der zuständige Lesezweig
(`REALPOWER_NOMINAL_REPORT_ID`) ist in `protocol_eaton.cpp` auskommentiert.~~ der
auskommentierte Lesezweig liest `ConfigActivePower`, und die deklariert der Deskriptor gar
nicht. Die Scheinleistung steht in `UPS.Flow.ConfigApparentPower`, Report `0x0D`, Byte 1–2 —
einem Report, den `read_frequency_data()` bereits liest, ohne diese Bytes auszuwerten.

`output.frequency.nominal` fehlt im Datenmodell; `power.frequency` ist ausdrücklich die
*Eingangs*frequenz (`data_power.h:16`). Der Deskriptor zeigt allerdings, dass der Wert, den
der ESP32 heute als `input.frequency` meldet, genau diese Nennfrequenz ist: `UPS.Flow.ConfigFrequency`
aus Byte 3 desselben Reports `0x0D`.

### Bewusst nicht exportiert (3)

| Variable | Grund |
|---|---|
| `driver.name` | Beschreibt den NUT-Treiber, nicht die USV. `usbhid-ups` hier zu melden wäre falsch, und ein eigener Name hilft keinem Client |
| `ups.timer.shutdown` | `ups_hid` hält das Feld, füllt es aber nicht aus einem Report: `protocol_eaton.cpp` leitet es als `-delay_shutdown` ab, liefert also −20 statt der NUT-Konvention −1 für „kein Countdown aktiv". Ein abgeleiteter Wert, der der Referenz widerspricht, ist schlechter als keiner |
| `ups.timer.start` | dito, −30 statt −1 |

> **Nachtrag Phase 6 (2026-09-16, Plan 06-03, D-03/P-11):** Der Ausschluss oben beschreibt
> den Stand vor Phase 6. `protocol_eaton.cpp` liefert seit Plan 06-02 den echten
> Rohwert-Readback von Report `0x09`/`0x0A` statt der abgeleiteten `-delay_shutdown`-Attrappe
> (`-1` = kein Countdown, sonst Restsekunden — dieselbe NUT-Konvention, die hier als Referenz
> galt). `ups.timer.shutdown`/`ups.timer.start` sind seit Plan 06-03 exportiert, Beispiel
> `ups.timer.shutdown "-1"` (kein Countdown) bzw. `"45"` (45 s verbleibend, siehe D-03 in
> `06-CONTEXT.md`).

---

## Was dieser Abgleich am Code geändert hat

**`nut_server`** — Whitelist und `get_ups_var()` um die Variablen erweitert, für die
`ups_hid` bereits Daten hält: `device.type`, `device.mfr`, `device.model`, `device.serial`,
`ups.vendorid`, `ups.productid`, `battery.charge.low`, `battery.runtime.low`,
`battery.type`, `battery.mfr.date`, `input.sensitivity`, `ups.beeper.status`,
`ups.delay.shutdown`, `ups.delay.start`. Variablen ohne Wert werden weiterhin nicht
gelistet, deshalb erscheinen `battery.runtime.low`, `battery.mfr.date` und
`input.sensitivity` bei diesem Gerät nicht.

**`ups_hid`** — `device.usb_vendor_id` / `usb_product_id` wurden nie befüllt, obwohl das
Transport-Objekt die Werte kennt. `read_ups_data()` setzt sie jetzt nach jedem
`ups_data_.reset()`. Damit funktionieren `ups.vendorid` und `ups.productid`.

**`protocol_eaton`** — vier Korrekturen, alle am Gerät verifiziert:

1. `set_remaining_capacity_limit(30)` aus `read_data()` entfernt (war als `FIXME` markiert).
2. Report `0x10` wird auch 7-bittig gelesen. Die Ellipse ECO lässt `iReferenceNumber` weg,
   wodurch Seriennummer und Version um eine Position rutschen. Der Parser verlangte 8 Bytes
   und verwarf sonst alles — daher `ups.mfr "Unknown"`. Rohbytes `[10:05:01:03:02:04:06]`,
   Deskriptoren `PbAc` / `EATON` / `1200` / `Ellipse ECO` / `000000000` / `02`.
3. Report `0x0e` wird auch 8-bittig gelesen. Die Ellipse ECO antwortet mit `[0E:E6]`,
   `0xE6` = 230 V; der Parser erwartete 16 Bit little-endian und stieg vorher aus.
4. `RunTimeToEmpty` wird als volle 32 Bit gelesen statt als drei Bytes in einem `uint16_t`
   (Abschneiden oberhalb von 18 h). Die daraus abgeleitete `battery.runtime.low` ist
   entfallen: sie las die oberen Bytes der Laufzeit selbst und ergab immer 0.

---

## Abschaltschwelle: zurückgesetzt und jetzt bedienbar

Der entfernte Schreibzugriff hatte die Schwelle der USV von 20 % auf 30 % gezogen. Statt eines
einmaligen Schreibvorgangs bekam `ups_hid` ein reguläres Bedienelement:

```yaml
number:
  - platform: ups_hid
    type: battery_charge_low
    name: "Battery Charge Low Threshold"
```

Damit wurde der Wert auf 20 % zurückgesetzt. `battery.charge.low` deckt sich seither wieder mit
der Referenz.

Die `number`-Plattform kannte bisher nur `delay_type:` mit den drei Delay-Werten. Der Schlüssel
heißt jetzt `type:`; `delay_type:` bleibt für bestehende Konfigurationen gültig. Einheit,
Geräteklasse und Wertebereich kommen typabhängig aus einem Validator statt aus Schema-Defaults —
ein Schema-Default würde den Schlüssel immer vorhanden machen, sodass der typspezifische Wert nie
zum Zug käme. Dieselbe Falle steckte in `sensor_schema()` und ist dort bereits behoben.

Zwei Nebenbefunde dabei:

- `ups_hid.cpp` aktualisierte registrierte `number`-Entities gar nicht — die Schleife war leer.
  Die Entities zeigten nur, was zuletzt geschrieben wurde, nie den Gerätewert.
- Der Sensortyp `battery_charge_low` stand in `sensor.py`, hatte aber keinen Zweig in
  `update_sensors()`. Der Sensor blieb dauerhaft auf `NA`.

---

## Deskriptor-Abgleich

Bis hierher war der Abgleich eine Gegenüberstellung zweier Ausgaben: was `usbhid-ups`
meldet und was der ESP32 meldet. Was das Gerät *hergibt*, stand in keiner der beiden
Listen. Seit Task 1 liegt der Report-Deskriptor der Ellipse ECO eingecheckt vor —
909 Byte, mit `tools/collect-hid-rdesc.sh` am Linux-Rechner erhoben, abgelegt als
`tests/fixtures/eaton-ellipse-eco.rdesc.hex`. `tools/parse-hid-rdesc.py` löst ihn zu
**94 Usages** auf, alle mit Namen.

Daraus entsteht `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`: eine Zeile je
deklarierter Usage, verfolgt bis in den NUT-Server und die ESPHome-Entities.
`tests/hid_coverage_test.sh` prüft sie gegen den Quellcode — in beide Richtungen, also
auch, ob jeder Whitelist-Eintrag und jede in `eaton-ellipse-eco.yaml` instanziierte
Entity ihre Zeile hat.

| | Anzahl |
|---|---|
| Usages im Deskriptor | 94 |
| Zeilen der Deckungstabelle | 117 |
| davon `exportiert` | 29 |
| davon `offen` | 55 |
| davon `ausgelassen` | 33 |

Die 23 Zeilen über die 94 Usages hinaus sind zweierlei: Werte ohne Usage (`hid_usage`
`-`) — die Konstante `device.type`, die USB-IDs aus dem Device-Deskriptor, der
Protokollname, die sieben Whitelist-Einträge, für die der Deskriptor nichts deklariert,
und `outlet.desc`/`outlet.1.desc`/`outlet.2.desc` (`mge-hid.c` liest dafür keinen Wert,
sondern liefert per `HU_FLAG_ABSENT` einen festen Text, sobald der zugehörige Pfad
existiert) — und zusätzliche Ausgabeflächen derselben Usage, etwa `device.mfr` neben
`ups.mfr` aus `iManufacturer`.

### Reportgrößen: Deskriptor gegen `protocol_eaton.cpp`

Der Deskriptor nennt für jedes Feld Report-ID, Bitbreite und Bitoffset. Gegen die
Längenprüfungen und Byte-Indizes der `parse_*_report`-Funktionen gehalten, ergibt das
sechs Abweichungen. Die ersten beiden betreffen laufenden Code, die übrigen den
Kommentarblock in `protocol_eaton.h:68-147`, aus dem die Byte-Indizes stammen — er ist
aus dem NUT-Debuglog eines *anderen* Eaton-Modells übernommen.

| Report | Deskriptor | Code | Befund |
|---|---|---|---|
| `0x01` | 4 Byte (ID + ACPresent…NeedReplacement als 8 Bits, Overload, ShutdownImminent) | `parse_present_status_report()` prüft `size() < 3`, liest aber `data[3]` | **Lesezugriff hinter dem Puffer**, sobald das Gerät genau 3 Byte liefert. Die Prüfung muss `< 4` heißen |
| `0x06` | 6 Byte (RemainingCapacity 8 Bit, RunTimeToEmpty 32 Bit) | `parse_battery_runtime_report()` prüft `size() < 5` | Bei genau 5 Byte fehlt das oberste Laufzeitbyte, der Wert wird still abgeschnitten. Die Prüfung sollte 6 verlangen |
| `0x03` | 6 Byte mit fünf Statusbytes | Parser prüft `size() < 3` und wertet zwei aus | `Inverter.InternalFailure`, `Output.ShortCircuit` und `Rectifier.DCBusUnbalanced` bleiben ungelesen; der Kommentar kennt sie nicht |
| `0x07` | 2 Byte, `PercentLoad` an Offset 0 | liest `data[1]` | Der Code trifft den Deskriptor, sein eigener Kommentar nicht: der nennt sieben Felder und `PercentLoad` an Offset 40 |
| `0x0C` | 6 Byte (Switchable, CapacityGranularity1, CapacityMode, DesignCapacity, FullChargeCapacity) | wird nicht gelesen; `parse_battery_static_capacity_report()` ist deklariert, aber nirgends definiert | Der Kommentar nennt 7 Byte mit einem zusätzlichen `ConverterType` an Offset 8 — ab dort sind alle Offsets um ein Byte zu groß |
| `0x02` | 5 Byte, je Ausgang `Present` und `SwitchOnOff` | wird nicht gelesen | Der Kommentar nennt 2 Byte mit `SwitchOnOff` an Offset 0 und 8 |

Zwei weitere Beobachtungen zum selben Kommentarblock: Er führt Reports und Felder auf,
die die Ellipse ECO nicht deklariert (`0xfd` `UPS.System.USB.Mode`, `iReferenceNumber`,
`ConverterType`, `OverallAlarm.Code`, `PowerSummary.Mode`/`.Status`), und er verschweigt
fünf Reports, die sie deklariert: `0x0B`, `0x0D`, `0x0F`, `0x11`, `0x16`.

Die Prüfungen der übrigen gelesenen Reports decken sich mit dem Deskriptor: `0x08`,
`0x09`, `0x0A`, `0x0D`, `0x0E`, `0x10`, `0x12`, `0x13`, `0x14`, `0x1F`. Bei `0x0E` und
`0x10` ist das das Ergebnis der beiden Korrekturen aus dem Abschnitt oben.

### Befundliste

**Was `tests/hid_coverage_test.sh` meldet** — fünf Meldungen, alle auf fehlenden Code
zeigend, nach Aufwand geordnet:

1. `Report 0x0D wird in protocol_eaton.cpp nicht gelesen` — er *wird* gelesen, aber in
   `read_frequency_data()` über das Zahlenliteral `0x0d` statt über eine benannte
   Konstante. Eine Konstante im Block `protocol_eaton.h:52-66` behebt es.
2. `'sensor:output_voltage_nominal' ist in eaton-ellipse-eco.yaml nicht instanziiert` —
   der Wert steht seit Report `0x12` bereit und geht als `output.voltage.nominal` an NUT,
   nur die Entity fehlt.
3. `'text_sensor:battery_status' ist in eaton-ellipse-eco.yaml nicht instanziiert` —
   `battery.status` wird aus Report `0x01` gesetzt.
4. `'number:start' ist in eaton-ellipse-eco.yaml nicht instanziiert` — `NUMBER_TYPES`
   kennt den Typ, die YAML instanziiert nur `shutdown`.
5. `Report 0x22 wird in protocol_eaton.cpp nicht gelesen` — `RemainingCapacityLimitSetting`
   ist reiner Schreibpfad. `number:battery_charge_low` zeigt deshalb den Wert aus Report
   `0x08`, nicht den der Schreibstelle.

**Was als `offen` in der Tabelle steht** — 55 Zeilen, gruppiert:

| Gruppe | Zeilen | Reports | Warum offen |
|---|---|---|---|
| Outlets | 17 | `0x02`, `0x0B`, `0x0C`, `0x0F`, `0x11`, `0x16`, `0x19` | Report-IDs vorhanden, Outlet-Struktur im Datenmodell fehlt. Laut Spec nicht im Umfang. Neun der 17 Zeilen tragen inzwischen die zugehörige `outlet.*`-Variable aus `mge-hid.c` in Spalte `nut_var` (Auflösung des Collection-Index `[N]` durch `tools/parse-hid-rdesc.py`), ohne dass das am Status etwas ändert |
| Ereignisspeicher | 10 | `0x17`, `0x18` | `UpsData` hat keine Ereignisliste |
| `PresentStatus`-Bits | 10 | `0x01` | Vier Bits werden gelesen und in kein Feld übernommen, vier landen nur als Textsuffix in `battery.status`/`power.status`, `binary_sensor` `charging` und `on_battery` haben keinen funktionierenden Zweig in `update_sensors()` |
| Fluss- und Gerätekennungen | 5 | `0x0B` | `ups_hid` kennt keine Flow-Struktur; NUT hat dafür keine Variable |
| Statusbytes des Ladegeräts und Wandlers | 5 | `0x03` | Report wird gelesen, nur zwei von fünf Bytes ausgewertet, und auch die nur ins Log |
| Kapazitätsfelder der PowerSummary | 4 | `0x0C` | Report wird nicht gelesen |
| `ups.power.nominal` | 1 | `0x0D` | Report wird für die Frequenz gelesen, Byte 1–2 bleiben unausgewertet |
| `number:start` | 1 | `0x0A` | Entity fehlt in der YAML |
| `Country` | 1 | `0x15` | Kein Feld in `UpsData`, keine NUT-Variable |
| Summer der Batterie | 1 | `0x20` | Zweiter Summer-Report neben `0x1F`; wird nicht gelesen |

**Was als `ausgelassen` in der Tabelle steht** — 33 Zeilen: 21 Doppeldeklarationen
(dieselbe Usage einmal als Feature-, einmal als Input-Report; `read_hid_report()` nimmt
den Input-Report nur als Rückfallebene), sieben Whitelist-Einträge, die der Deskriptor
nicht deklariert (`battery.voltage`, `battery.voltage.nominal`, `battery.runtime.low`,
`battery.mfr.date`, `input.voltage.nominal`, `input.sensitivity`,
`ups.realpower.nominal`), `ups.timer.shutdown` und `ups.timer.start`, sowie
`outlet.desc`/`outlet.1.desc`/`outlet.2.desc` — `mge-hid.c` liest dafür keinen Wert aus
dem Gerät, sondern liefert per `HU_FLAG_ABSENT` einen festen Text, sobald der
zugehörige `OutletID`-Pfad existiert.

Zu den Timern ein Nachtrag zum Abschnitt „Bewusst nicht exportiert" weiter oben: der
Ausschluss folgt aus dem falschen Wert, nicht (nur) aus der toten Aufrufkette. Die
Ableitung `-delay_shutdown` steht in `read_missing_dynamic_values()`, und diese Funktion
ruft das Eaton-Protokoll nirgends auf — der Code ist tot. Das allein wäre aber kein
hinreichender Ausschlussgrund: selbst mit funktionierendem Aufruf lieferte dieselbe
Ableitung bei den hier konfigurierten Verzögerungen -20 bzw. -30 statt der
NUT-Konvention -1 für „kein Countdown aktiv" (siehe oben). Dasselbe gilt für
`read_timer_data()`, das vollständig auskommentiert ist.

> **Nachtrag Phase 6 (2026-09-16, Plan 06-03, D-03):** `ups.timer.shutdown`/`ups.timer.start`
> zählen seither nicht mehr zu den 33 `ausgelassen`-Zeilen oben — die Deckungstabelle
> (`tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`) führt sie als `exportiert`. Grund
> war der falsche abgeleitete Wert (−20/−30 statt −1), nicht die Usage selbst; mit dem
> echten Rohwert-Readback aus Plan 06-02 ist der Ausschlussgrund entfallen.

Nicht in der Tabelle, aber beim Lesen der Quellen aufgefallen: `binary_sensor` `on_battery`
kann nie `true` werden. Der Zweig in `update_sensors()` greift nur bei gültiger
Eingangsspannung und setzt dort `false`; fehlt die Spannung, greift kein Zweig und der
Anfangswert `false` bleibt stehen. `charging` hat überhaupt keinen Zweig. `ups.status`
ist davon nicht betroffen — der NUT-Server bildet `OB` und `CHRG` über eigene Prädikate.

---

## Rohausgabe

```
BEGIN LIST VAR eaton
VAR eaton device.type "ups"
VAR eaton device.mfr "EATON"
VAR eaton device.model "Ellipse ECO 1200"
VAR eaton device.serial "000000000"
VAR eaton ups.mfr "EATON"
VAR eaton ups.model "Ellipse ECO 1200"
VAR eaton ups.status "OL"
VAR eaton ups.serial "000000000"
VAR eaton ups.firmware "02"
VAR eaton ups.vendorid "0463"
VAR eaton ups.productid "ffff"
VAR eaton battery.charge "100"
VAR eaton battery.charge.low "20"
VAR eaton battery.runtime "3000"
VAR eaton battery.type "PbAcid"
VAR eaton input.voltage "230.0"
VAR eaton input.frequency "50.0"
VAR eaton input.transfer.low "184.0"
VAR eaton input.transfer.high "264.0"
VAR eaton output.voltage "230.0"
VAR eaton output.voltage.nominal "230.0"
VAR eaton ups.load "6"
VAR eaton ups.beeper.status "enabled"
VAR eaton ups.delay.shutdown "20"
VAR eaton ups.delay.start "30"
END LIST VAR eaton
```

> **Nachtrag Phase 6 (2026-09-16, Plan 06-03):** diese Rohausgabe ist die datierte Aufnahme
> vom 2026-08-21, unverändert stehen gelassen. Seit Plan 06-02/06-03 wären `ups.delay.shutdown`/
> `ups.delay.start` die ESP-lokalen Sollwerte (`"60"`/`"30"` mit den D-01-Defaults, nicht mehr
> der damalige USV-Readback), und zusätzlich erschienen `ups.timer.shutdown "-1"` sowie
> `ups.timer.start "-1"` (kein Countdown) in derselben Liste.
