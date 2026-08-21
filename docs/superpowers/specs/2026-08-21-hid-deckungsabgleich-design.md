# Spec: HID-Deckungsabgleich — alles Verfügbare messen und im NUT-Server bereitstellen

**Datum:** 2026-08-21
**Status:** Angenommen, teilweise ausgeführt. R1/R2 (Erhebung des Report-Deskriptors) sind nach
drei gescheiterten Anläufen offen; die Rückfallentscheidung liegt beim Menschen (siehe
`ARBEITSSTAND.md`).

## Ausgangslage

`docs/nut-variablen-abgleich.md` hat den Stand von 11 auf 25 NUT-Variablen gehoben, gemessen gegen
die 41 Variablen des bestehenden `usbhid-ups`-Servers. Dieser Abgleich beantwortet aber nur die
Frage „liefern wir, was eine andere Implementierung liefert" — nicht die Frage „liefern wir, was
das Gerät hergibt". Die beiden Fragen fallen nachweislich auseinander: `input.voltage` und
`input.frequency` exportiert der ESP32, die Referenz nicht.

Die Zuordnung vom Gerät bis zum Client existiert heute nur implizit, verteilt über vier Stellen:

| Schicht | Ort |
|---|---|
| Welche HID-Reports gelesen werden | `protocol_eaton.cpp:93-205` (21 Report-IDs, handgepflegt) |
| Welches Feld den Wert hält | `ups_hid/data_*.h` |
| Welche NUT-Variable entsteht | `nut_server.cpp:475` (Whitelist, 33 Einträge) + `:764` (`get_ups_var`) |
| Welche ESPHome-Entity entsteht | `sensor.py:30` u. a. + `eaton-ellipse-eco.yaml` |

Ein Wert fällt still durch, sobald eine dieser Stellen ihn nicht kennt. Das ist bereits dreimal
passiert: `battery_charge_low` war in `sensor.py` registriert, hatte aber keinen Zweig in
`update_sensors()`; `device.usb_vendor_id`/`usb_product_id` wurden nie befüllt; die
`number`-Aktualisierungsschleife in `ups_hid.cpp` war leer. Alle drei fielen erst bei einem
manuellen Abgleich auf.

Als Grundwahrheit dafür, was das Gerät anbietet, dient der **HID-Report-Deskriptor**. Der Transport
holt heute String-, Device- und Config-Deskriptoren (`transport_esp32.cpp:300,548,753`), aber nie
den Klassen-Deskriptor `0x22`.

## Entscheidungen

| Frage | Entscheidung |
|---|---|
| Messlatte für „alles Verfügbare" | HID-Report-Deskriptor, offline geparst |
| Herkunft des Deskriptors | Wegwerf-Build am ESP32 (USV bleibt gesteckt) |
| Dauerhafte Absicherung | Deskriptor als Fixture im Repo + Test ohne Gerät |
| Auswertungstiefe des Tests | Geparste Usage-Liste als geprüftes Artefakt, kein HID-Parser im Testpfad |
| Ausgabeflächen | NUT-Server **und** ESPHome-Entities, gemeinsam geprüft |
| Umfang der Lückenschließung | Alles ohne neue Datenmodell-Struktur |

## Architektur

Zentrales Artefakt ist eine eingecheckte Tabelle, die alle vier Schichten je Zeile zusammenführt.

**Granularität: eine Zeile je Usage**, nicht je Report — `PresentStatus` (`0x07`) trägt ein Dutzend
Statusbits in einem einzigen Report.

**Format:** TSV mit `#`-Kommentarkopf unter `tests/fixtures/`. TSV, weil es sich mit der
Python-Standardbibliothek parsen lässt; YAML bräuchte PyYAML, das dieses Repo nicht voraussetzt.
Preis: Begründungen sind einzeilig. Die ausführliche Fassung bleibt in
`docs/nut-variablen-abgleich.md`.

Jede Zelle ist entweder ein Wert oder `-` (unbelegt) — **nie leer**, damit ein fehlendes Feld nicht
wie ein leerer Wert aussieht.

| Spalte | Inhalt | Beispiel |
|---|---|---|
| `hid_usage` | Usage-Pfad in der Schreibweise von `mge-hid.c`, oder `-` | `UPS.PowerSummary.RemainingCapacity` |
| `report_id` | Report-ID als Hex, oder `-` | `0x06` |
| `ups_hid_field` | Feld im Datenmodell, oder `-` | `battery.level` |
| `nut_var` | NUT-Variablenname, oder `-` | `battery.charge` |
| `esphome_entity` | `<plattform>:<type>`, oder `-` | `sensor:battery_level` |
| `status` | `exportiert` \| `offen` \| `ausgelassen` | `exportiert` |
| `begruendung` | Pflicht bei `offen`/`ausgelassen`, sonst `-` | `Outlet-Konzept fehlt im Datenmodell` |

Drei Eigenschaften der Tabelle:

- **Unbelegte Zellen tragen `-` und sind aussagekräftig.** Eine Usage ohne `nut_var` ist eine Lücke,
  kein Fehler — sie muss `status: offen` mit Begründung tragen. Aus „18 Variablen fehlen" wird eine
  Liste mit je einem Satz Begründung.
- **Die Prüfung läuft in beide Richtungen.** Nicht nur „hat jede Usage ein Ziel", sondern auch „hat
  jeder Whitelist-Eintrag eine Quelle". `battery.voltage`, `input.voltage.nominal` und
  `ups.power.nominal` stehen heute in der Whitelist, erscheinen aber nie in der `upsc`-Ausgabe.
- **Zeilen ohne HID-Usage existieren.** `device.type` ist die Konstante `"ups"`, `ups.status` wird
  aus PresentStatus-Bits zusammengesetzt. Sie tragen `hid_usage: -` und eine Herkunftsangabe in
  `begruendung`.

## Anforderungen

### R1 — Report-Deskriptor vom Gerät erhoben
Ein Zweig `spike/hid-report-descriptor` in `esphome-components` ergänzt den Transport um eine
Kontrollübertragung `bmRequestType=0x81, bRequest=GET_DESCRIPTOR, wValue=0x2200,
wIndex=<bInterfaceNumber>`. Die Länge stammt aus dem HID-Klassen-Deskriptor (`bDescriptorType
0x21`), der im Config-Deskriptor direkt hinter dem Interface-Deskriptor liegt; letzteren parst
`transport_esp32.cpp:559` bereits. Die Übertragung nutzt dieselbe Control-Pipe wie
`get_string_descriptor` (`:300`).

Ausgabe als Hexdump zu 16 Byte je Zeile mit Offset, einmalig nach erfolgreicher Protokollerkennung
— **nicht** in `dump_config()`, das läuft, bevor das USB-Gerät sicher angemeldet ist.

Nach dem OTA ist die Rollback-Gegenprüfung aus `ARBEITSSTAND.md` zwingend: `build_time_str` aus dem
Compile-Lauf gegen das Boot-Banner. Ohne sie ist ein stiller Rollback von „Gerät liefert keinen
Deskriptor" nicht zu unterscheiden.

Der Zweig wird nach der Erhebung nicht in den Arbeitszweig übernommen. Er bleibt als Zweig
bestehen, damit die Funktion für einen späteren Upstream-PR wiederbelebbar ist.

### R2 — Deskriptor als Fixture im Repo
Die Rohbytes liegen als `tests/fixtures/eaton-ellipse-eco.rdesc.hex` im Repo. Der Kopfkommentar
nennt Herkunft, Firmware-Zeitstempel und Erhebungsdatum.

### R3 — Auswertungswerkzeug
`tools/parse-hid-rdesc.py`, nur Standardbibliothek: Item-Parser über den Deskriptor plus die
Usage-Tabellen der Power Device Page (`0x84`) und der Battery System Page (`0x85`). Ergebnis ist
die Usage-Liste mit Report-ID, Größe, Einheit und Exponent.

Das Werkzeug läuft einmalig, nicht im Testpfad. Der Abgleich seiner Ausgabe gegen die vier
Quellstellen erfolgt von Hand; Ergebnis ist die TSV-Tabelle aus dem Abschnitt Architektur.

### R4 — Abweichungen zwischen deklarierter und angenommener Reportgröße gemeldet
Der Deskriptor deklariert Reportgrößen. Die Auswertung stellt sie den Annahmen in
`protocol_eaton.cpp` gegenüber und listet jede Abweichung auf. Genau diese Fehlerklasse waren die
vier Defekte aus `8dabc47` (Report `0x10` mit 7 statt 8 Byte, `0x0e` mit 8 statt 16 Bit,
`RunTimeToEmpty` als 32 statt 16 Bit).

### R5 — Regressionstest ohne Gerät
`tests/hid_coverage_test.sh` als Hülle um `tests/hid_coverage.py` (Python 3, Standardbibliothek),
im Stil von `tests/static_init_no_logging_test.sh`. Fünf Prüfungen:

1. **Formal** — jede Zeile vollständig, `status` aus dem erlaubten Wertebereich, `begruendung`
   nichtleer bei `offen`/`ausgelassen`.
2. **Vorwärts NUT** — jede nichtleere `nut_var` steht in der Whitelist in `nut_server.cpp:475`
   *und* wird in `get_ups_var` (`:764`) behandelt. Beides, weil ein Whitelist-Eintrag ohne Zweig
   still leer bleibt.
3. **Vorwärts Entity** — jeder nichtleere `esphome_entity`-Typ existiert in der jeweiligen
   Plattformdatei (`sensor.py`, `binary_sensor.py`, `text_sensor.py`, `number.py`)
   *und* ist in `eaton-ellipse-eco.yaml` instanziiert. **`button.py` ist bewusst ausgenommen**
   (Präzisierung aus dem Implementierungsplan, `plan:67`): Buttons schreiben, statt zu messen,
   und sind in NUT Instant Commands (`INSTCMD`), keine Variablen — sie gehören nicht in eine
   Tabelle, die Messwerte verfolgt.
4. **Vorwärts Protokoll** — bei `status: exportiert` und nichtleerer `report_id` wird diese
   Report-ID in `protocol_eaton.cpp` gelesen.
5. **Rückwärts** — jeder Whitelist-Eintrag in `nut_server.cpp` und jede `ups_hid`-Entity in
   `eaton-ellipse-eco.yaml` hat genau eine Zeile in der Tabelle.

Die Prüfungen 2–5 lesen Quelltext per Muster. Deren typischer Ausfallmodus ist ein verrottetes
Muster, das den Test leer durchlaufen lässt. Deshalb bricht **jede Extraktion, die null Treffer
liefert, mit einer eigenen Fehlermeldung ab**, statt still zu bestehen.

Der Test läuft ohne Gerät, ohne Netz und ohne ESPHome-Installation.

### R6 — Lücken ohne neue Datenmodell-Struktur geschlossen
Jede vom Abgleich gefundene Lücke, die ohne neue Struktur im Datenmodell zu schließen ist, wird
geschlossen. Nach heutigem Stand absehbar — die tatsächliche Liste steht erst mit dem Deskriptor
fest:

- der auskommentierte Lesezweig `REALPOWER_NOMINAL_REPORT_ID` in `protocol_eaton.cpp`, falls der
  Deskriptor die Usage deklariert (`ups.realpower.nominal`)
- `output.frequency.nominal` — ein zusätzliches `float` in `PowerData`, keine neue Struktur
- die drei Whitelist-Karteileichen `battery.voltage`, `input.voltage.nominal`, `ups.power.nominal`
  — je nach Befund lesen oder mit Begründung als `offen`/`ausgelassen` markieren
- Sensortypen, die `sensor.py` kennt und das Gerät liefert, die aber in `eaton-ellipse-eco.yaml`
  nie instanziiert wurden

### R7 — Fortschreibung der Dokumentation
`docs/nut-variablen-abgleich.md` wird um den Deskriptor-Abgleich ergänzt: neue Variablenzahl,
Herkunft der Grundwahrheit, und je offener Punkt die ausführliche Begründung, deren Kurzfassung in
der TSV-Spalte `begruendung` steht.

## Nicht im Umfang

- **`outlet.*`** (12 Variablen der PowerShare-Ausgänge) — braucht ein Outlet-Konzept im
  Datenmodell. Bleibt mit Begründung als `offen` in der Tabelle.
- **`ups.realpower`** als Momentanwirkleistung — `data_power.h:24` kennt nur `realpower_nominal`.
  Ebenfalls `offen`.
- **`ups.timer.shutdown` / `ups.timer.start`** — bleiben wie bisher bewusst `ausgelassen`: das
  Eaton-Protokoll leitet sie als `-delay_*` ab und liefert −20/−30, wo NUT −1 für „kein Countdown
  aktiv" vorsieht.
- **`driver.name`** — beschreibt den NUT-Treiber, nicht die USV. Bleibt `ausgelassen`.
- **Dauerhafte Deskriptor-Dump-Funktion in `ups_hid`** und ein Upstream-PR dafür — eigenständige
  Aufgabe, siehe R1.
- **Laufzeitwarnung auf dem Gerät** bei unbekannten Usages — setzt einen HID-Parser auf dem ESP32
  voraus.
- **Der langsame erste Lesezyklus** (`ups_hid took a long time for an operation (1207 ms)`) —
  offene Beobachtung aus Task 6, ohne Bezug zu diesem Abgleich.
- **Generierung der ESPHome-Entity-Liste** aus der Tabelle — die YAML bleibt handgepflegt, damit
  einzelne Entities bewusst weggelassen werden können.

## Annahmen und Risiken

| Punkt | Umgang |
|---|---|
| Zahl der billigen Lücken ist erst nach der Erhebung bekannt; die vier unter R6 sind abgeleitet, nicht gemessen | Die Tabelle ist das Ergebnis, R6 die Regel darauf — keine feste Zielzahl |
| Das Gerät könnte auf `GET_DESCRIPTOR(0x22)` nicht antworten | Dann liefert die Erhebung einen Fehlschlag statt Daten; Rückfall wäre, die USV kurz an einen Linux-Host zu stecken und den Deskriptor dort per `/sys/kernel/debug/hid/*/rdesc` zu lesen; das ist eine neue Entscheidung, weil es das Umstecken voraussetzt |
| Musterbasierte Quelltextprüfung ist gegen Umbauten in `nut_server.cpp` / `sensor.py` empfindlich | Null-Treffer-Abbruch aus R5; der Test scheitert dann laut statt still |
| Der Deskriptor beschreibt, was das Gerät *deklariert* — nicht zwingend, was es korrekt beantwortet | R4 macht Abweichungen sichtbar; Werte werden weiterhin am Gerät gegengeprüft |
