# NUT-Variablenabgleich (Task 7)

Vergleich der `upsc`-Ausgabe des ESP32 gegen den bestehenden NUT-Server, der dieselbe
Eaton Ellipse ECO 1200 per `usbhid-ups` (Treiber `MGE HID 1.46`) ausliest.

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

`battery.charge` · `battery.charge.low` · `battery.runtime` · `device.mfr` · `device.model` ·
`device.serial` · `device.type` · `input.transfer.high` · `input.transfer.low` ·
`output.voltage` · `ups.delay.shutdown` · `ups.delay.start` · `ups.firmware` · `ups.mfr` ·
`ups.model` · `ups.productid` · `ups.serial` · `ups.status` · `ups.vendorid`

## Abgedeckt, Wert weicht ab

| Variable | Referenz | ESP32 | Grund |
|---|---|---|---|
| `ups.load` | 6 | 7 | Momentanwert, keine Abweichung der Sache nach |
| `output.voltage.nominal` | 230 | 230.0 | Formatierung: `format_nut_value()` gibt Fließkommawerte mit einer Nachkommastelle aus |
| `battery.type` | PbAc | PbAcid | `ups_hid` normalisiert die Chemiebezeichnung bewusst auf die NUT-Kennung (`constants_ups.h:110`); `usbhid-ups` reicht den USB-Deskriptor roh durch |
| `ups.beeper.status` | disabled | enabled | Kein Zuordnungsfehler. Der Rohwert von Report `0x1f` ist `0x02`, und die Zuordnung 1=disabled / 2=enabled / 3=muted entspricht der NUT-Konvention. Die Referenzaufnahme ist älter als der aktuelle Gerätezustand |

## Zusätzlich, nicht in der Referenz

| Variable | ESP32 | Anmerkung |
|---|---|---|
| `input.voltage` | 230.0 | `usbhid-ups` exportiert für dieses Modell keine Eingangsspannung |
| `input.frequency` | 50.0 | dito |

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

Die PowerShare-Ausgänge der Ellipse ECO haben in `data_power.h` / `data_config.h` keine
Entsprechung — es gibt kein Outlet-Konzept. Eine Abbildung bräuchte eine neue Struktur im
Datenmodell plus die zugehörigen HID-Reports.

`ups.realpower` (Momentanwirkleistung) ist ebenfalls nicht vorgesehen; `data_power.h:24`
kennt nur `realpower_nominal`. `ups.power.nominal` hätte mit `apparent_power_nominal` ein
Feld, das aber vom Eaton-Protokoll nicht befüllt wird — der zuständige Lesezweig
(`REALPOWER_NOMINAL_REPORT_ID`) ist in `protocol_eaton.cpp` auskommentiert.

`output.frequency.nominal` fehlt im Datenmodell; `power.frequency` ist ausdrücklich die
*Eingangs*frequenz (`data_power.h:16`).

### Bewusst nicht exportiert (3)

| Variable | Grund |
|---|---|
| `driver.name` | Beschreibt den NUT-Treiber, nicht die USV. `usbhid-ups` hier zu melden wäre falsch, und ein eigener Name hilft keinem Client |
| `ups.timer.shutdown` | `ups_hid` hält das Feld, füllt es aber nicht aus einem Report: `protocol_eaton.cpp` leitet es als `-delay_shutdown` ab, liefert also −20 statt der NUT-Konvention −1 für „kein Countdown aktiv". Ein abgeleiteter Wert, der der Referenz widerspricht, ist schlechter als keiner |
| `ups.timer.start` | dito, −30 statt −1 |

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
